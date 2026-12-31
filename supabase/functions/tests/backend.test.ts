// Node-runnable self-checks for the shared Edge backend helpers.
// Run with: node --test supabase/functions/tests/backend.test.ts
// Deno itself is not available here: these tests mock global fetch and pass an
// explicit env so no network, Supabase project or secrets are touched.
import assert from 'node:assert/strict';
import test from 'node:test';

import {
  ApiError,
  attachPaymentResult,
  authenticateRequest,
  errorResponse,
  getBookingForUser,
  isServiceToken,
  normalizeRequestKey,
  readJsonBody,
  requireAdminOrService,
  requireAdminPermission,
  requireString,
  serviceConfig,
  serviceRpc,
  userRpc,
} from '../_shared/backend.ts';
import type { AuthContext, RuntimeEnv } from '../_shared/backend.ts';

const SERVICE_KEY = 'service-role-key-for-tests';
const ANON_KEY = 'anon-key-for-tests';
const ENV: RuntimeEnv = {
  get(key: string): string | undefined {
    return (
      {
        SUPABASE_URL: 'https://project.example.test/',
        SUPABASE_SERVICE_ROLE_KEY: SERVICE_KEY,
        SUPABASE_ANON_KEY: ANON_KEY,
      } as Record<string, string>
    )[key];
  },
};

interface FetchCall {
  url: string;
  method: string;
  headers: Headers;
  body: string | undefined;
}

function mockFetch(
  handler: (url: string, init: RequestInit, call: FetchCall) => Response | Promise<Response>,
): { calls: FetchCall[]; restore: () => void } {
  const original = globalThis.fetch;
  const calls: FetchCall[] = [];
  globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url;
    const body = typeof init?.body === 'string' ? init.body : undefined;
    const call: FetchCall = {
      url,
      method: init?.method ?? 'GET',
      headers: new Headers(init?.headers),
      body,
    };
    calls.push(call);
    return handler(url, init ?? {}, call);
  }) as typeof fetch;
  return {
    calls,
    restore: () => {
      globalThis.fetch = original;
    },
  };
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

async function rejectsApi(promise: Promise<unknown>, status: number, code: string, message: string) {
  await assert.rejects(promise, (error: unknown) => {
    assert.equal(error instanceof ApiError, true);
    const apiError = error as ApiError;
    assert.equal(apiError.status, status);
    assert.equal(apiError.code, code);
    assert.equal(apiError.message, message);
    return true;
  });
}

test('serviceConfig trims URL, requires secrets and never invents an anon key', () => {
  assert.deepEqual(serviceConfig(ENV), {
    url: 'https://project.example.test',
    serviceKey: SERVICE_KEY,
    anonKey: ANON_KEY,
  });
  assert.throws(
    () => serviceConfig({ get: () => undefined }),
    (error: unknown) => error instanceof ApiError && error.status === 503 && error.code === 'BACKEND_NOT_CONFIGURED',
  );
  assert.throws(
    () => serviceConfig({ get: (key: string) => (key === 'SUPABASE_URL' ? 'https://x.test' : undefined) }),
    (error: unknown) => error instanceof ApiError && error.status === 503 && error.code === 'BACKEND_NOT_CONFIGURED',
  );
});

test('PostgREST error mapping returns safe codes including WH429 rate limits', async () => {
  const cases: Array<[number, Record<string, unknown>, number, string, string]> = [
    [400, { code: 'WH429', message: 'Too many requests. Slow down.' }, 429, 'RATE_LIMITED', 'Too many requests. Slow down.'],
    [400, { code: 'WH429' }, 429, 'RATE_LIMITED', 'Too many requests. Please wait a moment and try again.'],
    [400, { code: 'WH404', message: 'Booking not found.' }, 404, 'NOT_FOUND', 'Booking not found.'],
    [400, { code: 'P0002' }, 404, 'NOT_FOUND', 'That record could not be found.'],
    [400, { code: 'WH403', message: 'Denied.' }, 403, 'FORBIDDEN', 'Denied.'],
    [400, { code: '42501' }, 403, 'FORBIDDEN', 'You do not have permission to do that.'],
    [400, { code: 'WH409', message: 'Changed.' }, 409, 'CONFLICT', 'Changed.'],
    [400, { code: '23505' }, 409, 'CONFLICT', 'This request conflicts with existing data.'],
    [400, { code: 'WH422', message: 'Check input.' }, 422, 'VALIDATION_FAILED', 'Check input.'],
    [400, { code: '22023' }, 422, 'VALIDATION_FAILED', 'Please check the details and try again.'],
    [400, { code: '23514' }, 422, 'VALIDATION_FAILED', 'Please check the details and try again.'],
    [401, { message: 'JWT expired for user@example.com' }, 401, 'UNAUTHENTICATED', 'Sign in again and try once more.'],
    [404, {}, 404, 'NOT_FOUND', 'That record could not be found.'],
    [
      400,
      { code: 'XX000', message: 'relation "secret_table" does not exist' },
      500,
      'INTERNAL_ERROR',
      'Payment service is temporarily unavailable.',
    ],
  ];

  for (const [httpStatus, payload, expectedStatus, expectedCode, expectedMessage] of cases) {
    const mock = mockFetch(() => json(httpStatus, payload));
    try {
      await rejectsApi(
        serviceRpc('work_hire_test_rpc', { p_x: 1 }, ENV),
        expectedStatus,
        expectedCode,
        expectedMessage,
      );
      assert.equal(mock.calls.length, 1);
      assert.equal(mock.calls[0].url, 'https://project.example.test/rest/v1/rpc/work_hire_test_rpc');
      assert.equal(mock.calls[0].method, 'POST');
      assert.equal(mock.calls[0].headers.get('apikey'), SERVICE_KEY);
      assert.equal(mock.calls[0].headers.get('authorization'), `Bearer ${SERVICE_KEY}`);
      assert.equal(mock.calls[0].body, '{"p_x":1}');
    } finally {
      mock.restore();
    }
  }
});

test('serviceRpc/userRpc parse JSON and reject malformed or unreachable responses', async () => {
  let mock = mockFetch(() => json(200, { ok: true, amount_paise: 100 }));
  try {
    assert.deepEqual(await serviceRpc('rpc_a', {}, ENV), { ok: true, amount_paise: 100 });
  } finally {
    mock.restore();
  }

  mock = mockFetch(() => new Response('not-json', { status: 200 }));
  try {
    await rejectsApi(
      serviceRpc('rpc_a', {}, ENV),
      502,
      'BAD_GATEWAY',
      'Payment service returned an unexpected response.',
    );
  } finally {
    mock.restore();
  }

  mock = mockFetch(() => {
    throw new TypeError(`fetch failed ${SERVICE_KEY}`);
  });
  try {
    await rejectsApi(serviceRpc('rpc_a', {}, ENV), 503, 'SERVICE_UNAVAILABLE', 'Could not reach the payment service. Try again.');
  } finally {
    mock.restore();
  }

  mock = mockFetch(() => json(200, [{ id: 'b1' }]));
  try {
    assert.deepEqual(await userRpc('user-jwt', 'work_hire_get_booking', { p_booking_id: 'b1' }, ENV), [
      { id: 'b1' },
    ]);
    assert.equal(mock.calls[0].headers.get('apikey'), ANON_KEY);
    assert.equal(mock.calls[0].headers.get('authorization'), 'Bearer user-jwt');
  } finally {
    mock.restore();
  }

  await rejectsApi(
    userRpc('user-jwt', 'rpc', {}, { get: (key: string) => (key === 'SUPABASE_URL' ? 'https://x.test' : key === 'SUPABASE_SERVICE_ROLE_KEY' ? 'service' : undefined) }),
    503,
    'BACKEND_NOT_CONFIGURED',
    'Payment service is not configured.',
  );
});

test('requireAdminPermission enforces role and explicit permission server-side', async () => {
  const serviceAuth: AuthContext = { token: SERVICE_KEY, user: null, serviceRole: true };
  let mock = mockFetch(() => json(500, {}));
  try {
    await requireAdminPermission(serviceAuth, 'refund.approve', ENV);
    await requireAdminOrService(serviceAuth, ENV);
    assert.equal(mock.calls.length, 0);
  } finally {
    mock.restore();
  }

  const adminAuth: AuthContext = { token: 'jwt', user: { id: 'admin-1' }, serviceRole: false };

  // Non-admin profile is rejected before any permission lookup.
  mock = mockFetch((url) => {
    if (url.includes('/rest/v1/profiles')) return json(200, [{ role: 'customer' }]);
    throw new Error('permission lookup should not run for a non-admin');
  });
  try {
    await rejectsApi(
      requireAdminPermission(adminAuth, 'refund.request', ENV),
      403,
      'FORBIDDEN',
      'Administrator access is required.',
    );
    assert.equal(mock.calls.length, 1);
    assert.equal(mock.calls[0].url, 'https://project.example.test/rest/v1/profiles?id=eq.admin-1&select=role');
    assert.equal(mock.calls[0].headers.get('apikey'), SERVICE_KEY);
  } finally {
    mock.restore();
  }

  // Admin role without the specific permission is rejected.
  mock = mockFetch((url) => {
    if (url.includes('/rest/v1/profiles')) return json(200, [{ role: 'admin' }]);
    if (url.endsWith('/rest/v1/rpc/work_hire_admin_has_permission')) return json(200, false);
    throw new Error(`unexpected url ${url}`);
  });
  try {
    await rejectsApi(
      requireAdminPermission(adminAuth, 'refund.approve', ENV),
      403,
      'FORBIDDEN',
      'You do not have permission to do that.',
    );
    assert.equal(mock.calls.length, 2);
    assert.deepEqual(JSON.parse(mock.calls[1].body ?? '{}'), {
      p_user_id: 'admin-1',
      p_permission: 'refund.approve',
    });
  } finally {
    mock.restore();
  }

  // Admin role with the specific permission is allowed; the exact permission key is passed through.
  mock = mockFetch((url) => {
    if (url.includes('/rest/v1/profiles')) return json(200, [{ role: 'admin' }]);
    if (url.endsWith('/rest/v1/rpc/work_hire_admin_has_permission')) return json(200, true);
    throw new Error(`unexpected url ${url}`);
  });
  try {
    await requireAdminPermission(adminAuth, 'payment.reconcile', ENV);
    assert.equal(mock.calls.length, 2);
    assert.deepEqual(JSON.parse(mock.calls[1].body ?? '{}'), {
      p_user_id: 'admin-1',
      p_permission: 'payment.reconcile',
    });
  } finally {
    mock.restore();
  }

  // Permission lookup failures are not silently converted to "allowed".
  mock = mockFetch((url) => {
    if (url.includes('/rest/v1/profiles')) return json(200, [{ role: 'admin' }]);
    return json(400, { code: 'WH429', message: 'Too many requests. Slow down.' });
  });
  try {
    await rejectsApi(
      requireAdminPermission(adminAuth, 'refund.request', ENV),
      429,
      'RATE_LIMITED',
      'Too many requests. Slow down.',
    );
  } finally {
    mock.restore();
  }

  // Missing profile / failed profile lookup fails closed.
  mock = mockFetch(() => json(500, { message: 'boom' }));
  try {
    await rejectsApi(
      requireAdminPermission(adminAuth, 'refund.request', ENV),
      403,
      'FORBIDDEN',
      'Administrator access is required.',
    );
  } finally {
    mock.restore();
  }
});

test('service token check and auth context are constant-time and opt-in for service role', async () => {
  assert.equal(isServiceToken(SERVICE_KEY, ENV), true);
  assert.equal(isServiceToken(`${SERVICE_KEY}x`, ENV), false);
  assert.equal(isServiceToken('', ENV), false);
  assert.equal(isServiceToken('anything', { get: () => undefined }), false);

  const serviceReq = new Request('https://edge.example.test/payments', {
    method: 'POST',
    headers: { Authorization: `Bearer ${SERVICE_KEY}` },
  });
  const allowed = await authenticateRequest(serviceReq, { allowService: true }, ENV);
  assert.deepEqual(allowed, { token: SERVICE_KEY, user: null, serviceRole: true });

  await rejectsApi(
    authenticateRequest(serviceReq, {}, ENV),
    403,
    'FORBIDDEN',
    'This endpoint is for signed-in app users only.',
  );
  await rejectsApi(
    authenticateRequest(new Request('https://edge.example.test/payments', { method: 'POST' }), {}, ENV),
    401,
    'UNAUTHENTICATED',
    'Sign in to continue.',
  );

  let mock = mockFetch(() => json(200, { id: 'user-9' }));
  try {
    const auth = await authenticateRequest(
      new Request('https://edge.example.test/payments', {
        method: 'POST',
        headers: { Authorization: 'Bearer user-jwt' },
      }),
      {},
      ENV,
    );
    assert.deepEqual(auth, { token: 'user-jwt', user: { id: 'user-9' }, serviceRole: false });
    assert.equal(mock.calls[0].url, 'https://project.example.test/auth/v1/user');
    assert.equal(mock.calls[0].headers.get('apikey'), ANON_KEY);
  } finally {
    mock.restore();
  }

  mock = mockFetch(() => json(401, {}));
  try {
    await rejectsApi(
      authenticateRequest(
        new Request('https://edge.example.test/payments', {
          method: 'POST',
          headers: { Authorization: 'Bearer expired' },
        }),
        {},
        ENV,
      ),
      401,
      'UNAUTHENTICATED',
      'Sign in again and try once more.',
    );
  } finally {
    mock.restore();
  }
});

test('errorResponse serializes safe error bodies and hides provider/SQL details', async () => {
  const api = errorResponse(new ApiError(429, 'RATE_LIMITED', 'Too many requests. Slow down.'));
  assert.equal(api.status, 429);
  assert.equal(api.headers.get('cache-control'), 'no-store');
  assert.deepEqual(await api.json(), {
    error: { code: 'RATE_LIMITED', message: 'Too many requests. Slow down.' },
  });

  class ConfigError extends Error {
    constructor() {
      super('SUPABASE_URL missing');
      this.name = 'ConfigError';
    }
  }
  const config = errorResponse(new ConfigError());
  assert.equal(config.status, 503);
  assert.deepEqual(await config.json(), {
    error: {
      code: 'PAYMENTS_DISABLED',
      message: 'Test-mode payments are not configured on the server.',
    },
  });

  class ProviderError extends Error {
    constructor() {
      super('Razorpay 500 key_secret leaked');
      this.name = 'ProviderError';
    }
  }
  const provider = errorResponse(new ProviderError());
  assert.equal(provider.status, 503);
  assert.deepEqual(await provider.json(), {
    error: {
      code: 'PROVIDER_UNAVAILABLE',
      message: 'The payment provider could not be reached. Check status before retrying.',
    },
  });

  const generic = errorResponse(new Error('duplicate key value violates unique constraint "work_bookings_pkey"'));
  assert.equal(generic.status, 500);
  const genericBody = await generic.json();
  assert.deepEqual(genericBody, {
    error: { code: 'INTERNAL_ERROR', message: 'Something went wrong. Please try again.' },
  });
  assert.equal(JSON.stringify(genericBody).includes('work_bookings'), false);
});

test('request validation helpers enforce bounds and idempotency keys', async () => {
  assert.equal(requireString({ name: '  Ravi  ' }, 'name', 2, 20), 'Ravi');
  for (const body of [{}, { name: 7 }, { name: 'x' }, { name: 'x'.repeat(21) }]) {
    await rejectsApi(
      Promise.resolve().then(() => requireString(body, 'name', 2, 20)),
      422,
      'VALIDATION_FAILED',
      'Missing or invalid name.',
    );
  }

  const generated = normalizeRequestKey(undefined, 'order');
  assert.equal(generated.startsWith('order:'), true);
  assert.equal(generated.length <= 128, true);
  assert.notEqual(normalizeRequestKey(undefined, 'order'), generated);
  assert.equal(normalizeRequestKey(null, 'order').startsWith('order:'), true);
  assert.equal(normalizeRequestKey('  request-key-123  ', 'order'), 'request-key-123');
  for (const bad of ['short', 'x'.repeat(129), 123, {}]) {
    await rejectsApi(
      Promise.resolve().then(() => normalizeRequestKey(bad, 'order')),
      422,
      'VALIDATION_FAILED',
      'A valid request key is required.',
    );
  }

  assert.deepEqual(await readJsonBody(new Request('https://x.test', { method: 'POST', body: '{"a":1}' })), { a: 1 });
  for (const raw of ['', 'not-json', '[]', 'null', '"text"']) {
    await rejectsApi(
      readJsonBody(new Request('https://x.test', { method: 'POST', body: raw })),
      400,
      'INVALID_BODY',
      raw === '' ? 'Request body is required.' : raw === '[]' || raw === 'null' || raw === '"text"' ? 'Request body must be a JSON object.' : 'Request body is not valid JSON.',
    );
  }
});

test('booking lookup and payment result attachment stay explicit and non-mutating', async () => {
  let mock = mockFetch(() => json(200, { id: 'booking-1', status: 'CONFIRMED' }));
  try {
    assert.deepEqual(await getBookingForUser('user-jwt', 'booking-1', ENV), {
      id: 'booking-1',
      status: 'CONFIRMED',
    });
    assert.equal(mock.calls[0].url, 'https://project.example.test/rest/v1/rpc/work_hire_get_booking');
    assert.deepEqual(JSON.parse(mock.calls[0].body ?? '{}'), { p_booking_id: 'booking-1' });
  } finally {
    mock.restore();
  }

  mock = mockFetch(() => json(200, null));
  try {
    await rejectsApi(getBookingForUser('user-jwt', 'missing', ENV), 404, 'NOT_FOUND', 'Booking not found.');
  } finally {
    mock.restore();
  }

  const booking = { id: 'booking-1', status: 'CONFIRMED' };
  const attached = attachPaymentResult(booking, { verified: true });
  assert.deepEqual(attached, {
    id: 'booking-1',
    status: 'CONFIRMED',
    payment_result: { verified: true },
  });
  assert.equal('payment_result' in booking, false);
});
