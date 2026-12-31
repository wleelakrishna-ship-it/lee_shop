import { constantTimeEqual } from './razorpay.ts';

export class ApiError extends Error {
  readonly status: number;
  readonly code: string;

  constructor(status: number, code: string, message: string) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
  }
}

export interface RuntimeEnv {
  get(key: string): string | undefined;
}

export interface AuthenticatedUser {
  id: string;
}

export interface AuthContext {
  token: string;
  user: AuthenticatedUser | null;
  serviceRole: boolean;
}

export function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  });
}

function requiredEnv(env: RuntimeEnv, key: string): string {
  const value = (env.get(key) ?? '').trim();
  if (!value) {
    throw new ApiError(503, 'BACKEND_NOT_CONFIGURED', 'Payment service is not configured.');
  }
  return value;
}

export function serviceConfig(env: RuntimeEnv = Deno.env): {
  url: string;
  serviceKey: string;
  anonKey: string;
} {
  return {
    url: requiredEnv(env, 'SUPABASE_URL').replace(/\/+$/, ''),
    serviceKey: requiredEnv(env, 'SUPABASE_SERVICE_ROLE_KEY'),
    anonKey: (env.get('SUPABASE_ANON_KEY') ?? '').trim(),
  };
}

function mapPostgrestError(status: number, payload: unknown): ApiError {
  const obj = (payload ?? {}) as Record<string, unknown>;
  const pgCode = typeof obj.code === 'string' ? obj.code : '';
  const message = typeof obj.message === 'string' ? obj.message.trim() : '';
  switch (pgCode) {
    case 'WH404':
    case 'P0002':
      return new ApiError(404, 'NOT_FOUND', message || 'That record could not be found.');
    case 'WH403':
    case '42501':
      return new ApiError(403, 'FORBIDDEN', message || 'You do not have permission to do that.');
    case 'WH409':
      return new ApiError(409, 'CONFLICT', message || 'This changed. Refresh and try again.');
    case 'WH429':
      return new ApiError(
        429,
        'RATE_LIMITED',
        message || 'Too many requests. Please wait a moment and try again.',
      );
    case 'WH422':
    case '22023':
    case '23514':
      return new ApiError(422, 'VALIDATION_FAILED', message || 'Please check the details and try again.');
    case '23505':
      return new ApiError(409, 'CONFLICT', message || 'This request conflicts with existing data.');
    default:
      if (status === 401) return new ApiError(401, 'UNAUTHENTICATED', 'Sign in again and try once more.');
      if (status === 404) return new ApiError(404, 'NOT_FOUND', message || 'That record could not be found.');
      return new ApiError(500, 'INTERNAL_ERROR', 'Payment service is temporarily unavailable.');
  }
}

export async function serviceRpc<T = unknown>(
  functionName: string,
  params: Record<string, unknown>,
  env: RuntimeEnv = Deno.env,
): Promise<T> {
  const cfg = serviceConfig(env);
  let response: Response;
  try {
    response = await fetch(`${cfg.url}/rest/v1/rpc/${functionName}`, {
      method: 'POST',
      headers: {
        apikey: cfg.serviceKey,
        Authorization: `Bearer ${cfg.serviceKey}`,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify(params ?? {}),
      signal: AbortSignal.timeout(20000),
    });
  } catch (_error) {
    throw new ApiError(503, 'SERVICE_UNAVAILABLE', 'Could not reach the payment service. Try again.');
  }
  const text = await response.text();
  let data: unknown = null;
  if (text) {
    try {
      data = JSON.parse(text);
    } catch (_error) {
      throw new ApiError(502, 'BAD_GATEWAY', 'Payment service returned an unexpected response.');
    }
  }
  if (!response.ok) throw mapPostgrestError(response.status, data);
  return data as T;
}

export async function userRpc<T = unknown>(
  token: string,
  functionName: string,
  params: Record<string, unknown>,
  env: RuntimeEnv = Deno.env,
): Promise<T> {
  const cfg = serviceConfig(env);
  if (!cfg.anonKey) {
    throw new ApiError(503, 'BACKEND_NOT_CONFIGURED', 'Payment service is not configured.');
  }
  let response: Response;
  try {
    response = await fetch(`${cfg.url}/rest/v1/rpc/${functionName}`, {
      method: 'POST',
      headers: {
        apikey: cfg.anonKey,
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify(params ?? {}),
      signal: AbortSignal.timeout(15000),
    });
  } catch (_error) {
    throw new ApiError(503, 'SERVICE_UNAVAILABLE', 'Could not reach the payment service. Try again.');
  }
  const text = await response.text();
  let data: unknown = null;
  if (text) {
    try {
      data = JSON.parse(text);
    } catch (_error) {
      throw new ApiError(502, 'BAD_GATEWAY', 'Payment service returned an unexpected response.');
    }
  }
  if (!response.ok) throw mapPostgrestError(response.status, data);
  return data as T;
}

function bearerToken(req: Request): string {
  const header = req.headers.get('Authorization') ?? req.headers.get('authorization') ?? '';
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match ? match[1].trim() : '';
}

export function isServiceToken(token: string, env: RuntimeEnv = Deno.env): boolean {
  if (!token) return false;
  let serviceKey = '';
  try {
    serviceKey = serviceConfig(env).serviceKey;
  } catch (_error) {
    return false;
  }
  return constantTimeEqual(token, serviceKey);
}

export async function authenticateRequest(
  req: Request,
  options: { allowService?: boolean } = {},
  env: RuntimeEnv = Deno.env,
): Promise<AuthContext> {
  const token = bearerToken(req);
  if (!token) {
    throw new ApiError(401, 'UNAUTHENTICATED', 'Sign in to continue.');
  }
  if (isServiceToken(token, env)) {
    if (!options.allowService) {
      throw new ApiError(403, 'FORBIDDEN', 'This endpoint is for signed-in app users only.');
    }
    return { token, user: null, serviceRole: true };
  }
  const cfg = serviceConfig(env);
  if (!cfg.anonKey) {
    throw new ApiError(503, 'BACKEND_NOT_CONFIGURED', 'Payment service is not configured.');
  }
  let response: Response;
  try {
    response = await fetch(`${cfg.url}/auth/v1/user`, {
      method: 'GET',
      headers: {
        apikey: cfg.anonKey,
        Authorization: `Bearer ${token}`,
        Accept: 'application/json',
      },
      signal: AbortSignal.timeout(10000),
    });
  } catch (_error) {
    throw new ApiError(503, 'SERVICE_UNAVAILABLE', 'Could not verify your session. Try again.');
  }
  if (response.status === 401 || response.status === 403) {
    throw new ApiError(401, 'UNAUTHENTICATED', 'Sign in again and try once more.');
  }
  if (!response.ok) {
    throw new ApiError(503, 'SERVICE_UNAVAILABLE', 'Could not verify your session. Try again.');
  }
  const user = (await response.json()) as { id?: unknown };
  if (typeof user.id !== 'string' || !user.id) {
    throw new ApiError(401, 'UNAUTHENTICATED', 'Sign in again and try once more.');
  }
  return { token, user: { id: user.id }, serviceRole: false };
}

export async function isAdminUser(
  userId: string,
  env: RuntimeEnv = Deno.env,
): Promise<boolean> {
  const cfg = serviceConfig(env);
  try {
    const response = await fetch(
      `${cfg.url}/rest/v1/profiles?id=eq.${encodeURIComponent(userId)}&select=role`,
      {
        method: 'GET',
        headers: {
          apikey: cfg.serviceKey,
          Authorization: `Bearer ${cfg.serviceKey}`,
          Accept: 'application/json',
        },
        signal: AbortSignal.timeout(10000),
      },
    );
    if (!response.ok) return false;
    const rows = (await response.json()) as Array<{ role?: string }>;
    return Array.isArray(rows) && rows.length > 0 && rows[0].role === 'admin';
  } catch (_error) {
    return false;
  }
}

export async function requireAdminOrService(auth: AuthContext, env: RuntimeEnv = Deno.env): Promise<void> {
  if (auth.serviceRole) return;
  if (!auth.user || !(await isAdminUser(auth.user.id, env))) {
    throw new ApiError(403, 'FORBIDDEN', 'Administrator access is required.');
  }
}

export async function requireAdminPermission(
  auth: AuthContext,
  permission: string,
  env: RuntimeEnv = Deno.env,
): Promise<void> {
  await requireAdminOrService(auth, env);
  if (auth.serviceRole) return;
  if (!auth.user) {
    throw new ApiError(403, 'FORBIDDEN', 'Administrator access is required.');
  }
  const allowed = await serviceRpc<boolean>(
    'work_hire_admin_has_permission',
    { p_user_id: auth.user.id, p_permission: permission },
    env,
  );
  if (allowed !== true) {
    throw new ApiError(403, 'FORBIDDEN', 'You do not have permission to do that.');
  }
}

export async function readJsonBody(req: Request): Promise<Record<string, unknown>> {
  let text = '';
  try {
    text = await req.text();
  } catch (_error) {
    throw new ApiError(400, 'INVALID_BODY', 'Request body is not valid JSON.');
  }
  if (!text.trim()) {
    throw new ApiError(400, 'INVALID_BODY', 'Request body is required.');
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch (_error) {
    throw new ApiError(400, 'INVALID_BODY', 'Request body is not valid JSON.');
  }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new ApiError(400, 'INVALID_BODY', 'Request body must be a JSON object.');
  }
  return parsed as Record<string, unknown>;
}

export function requireString(
  body: Record<string, unknown>,
  key: string,
  minLength = 1,
  maxLength = 200,
): string {
  const value = body[key];
  if (typeof value !== 'string') {
    throw new ApiError(422, 'VALIDATION_FAILED', `Missing or invalid ${key}.`);
  }
  const trimmed = value.trim();
  if (trimmed.length < minLength || trimmed.length > maxLength) {
    throw new ApiError(422, 'VALIDATION_FAILED', `Missing or invalid ${key}.`);
  }
  return trimmed;
}

export function normalizeRequestKey(value: unknown, fallbackPrefix: string): string {
  if (value === undefined || value === null) {
    return `${fallbackPrefix}:${crypto.randomUUID()}`.slice(0, 128);
  }
  if (typeof value !== 'string') {
    throw new ApiError(422, 'VALIDATION_FAILED', 'A valid request key is required.');
  }
  const key = value.trim();
  if (key.length < 8 || key.length > 128) {
    throw new ApiError(422, 'VALIDATION_FAILED', 'A valid request key is required.');
  }
  return key;
}

export async function getBookingForUser(
  token: string,
  bookingId: string,
  env: RuntimeEnv = Deno.env,
): Promise<Record<string, unknown>> {
  const booking = await userRpc<Record<string, unknown> | null>(
    token,
    'work_hire_get_booking',
    { p_booking_id: bookingId },
    env,
  );
  if (!booking || typeof booking !== 'object') {
    throw new ApiError(404, 'NOT_FOUND', 'Booking not found.');
  }
  return booking;
}

export function attachPaymentResult(
  booking: Record<string, unknown>,
  result: Record<string, unknown>,
): Record<string, unknown> {
  return { ...booking, payment_result: result };
}

export function errorResponse(error: unknown): Response {
  if (error instanceof ApiError) {
    return jsonResponse(error.status, {
      error: { code: error.code, message: error.message },
    });
  }
  const name = error instanceof Error ? error.name : 'UnknownError';
  if (name === 'ConfigError') {
    return jsonResponse(503, {
      error: {
        code: 'PAYMENTS_DISABLED',
        message: 'Test-mode payments are not configured on the server.',
      },
    });
  }
  if (name === 'ProviderError') {
    return jsonResponse(503, {
      error: {
        code: 'PROVIDER_UNAVAILABLE',
        message: 'The payment provider could not be reached. Check status before retrying.',
      },
    });
  }
  // Never return raw provider/SQL details to the app.
  return jsonResponse(500, {
    error: { code: 'INTERNAL_ERROR', message: 'Something went wrong. Please try again.' },
  });
}
