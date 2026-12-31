export class ConfigError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ConfigError';
  }
}

export interface PaymentRuntimeConfig {
  environment: 'test';
  keyId: string;
  keySecret: string;
  webhookSecret?: string;
}

export interface WebhookRuntimeConfig {
  environment: 'test';
  webhookSecret: string;
}

function assertTestOnly(env: { get(key: string): string | undefined }): void {
  const mode = (env.get('WORKER_HIRING_PAYMENT_MODE') ?? '').trim().toLowerCase();
  if (mode !== 'test') {
    throw new ConfigError(
      'WORKER_HIRING_PAYMENT_MODE must be set to test; live payments are disabled.',
    );
  }
  if ((env.get('WORKER_HIRING_LIVE_PAYMENTS_ENABLED') ?? 'false').trim().toLowerCase() === 'true') {
    throw new ConfigError('Live payments are disabled in this phase.');
  }
  if ((env.get('WORKER_HIRING_PAYOUTS_ENABLED') ?? 'false').trim().toLowerCase() === 'true') {
    throw new ConfigError('Payouts and transfers are disabled in this phase.');
  }
  if ((env.get('WORKER_HIRING_ENABLED') ?? 'true').trim().toLowerCase() === 'false') {
    throw new ConfigError('Worker hiring payments are disabled.');
  }
}

export function readPaymentConfig(
  env: { get(key: string): string | undefined } = Deno.env,
): PaymentRuntimeConfig {
  assertTestOnly(env);
  const keyId = (env.get('RAZORPAY_KEY_ID') ?? '').trim();
  const keySecret = (env.get('RAZORPAY_KEY_SECRET') ?? '').trim();
  if (!keyId) throw new ConfigError('RAZORPAY_KEY_ID is not configured.');
  if (!keyId.startsWith('rzp_test_')) {
    throw new ConfigError('RAZORPAY_KEY_ID must be a Razorpay test key in this phase.');
  }
  if (!keySecret) throw new ConfigError('RAZORPAY_KEY_SECRET is not configured.');
  return {
    environment: 'test',
    keyId,
    keySecret,
    webhookSecret: (env.get('RAZORPAY_WEBHOOK_SECRET') ?? '').trim() || undefined,
  };
}

export function readWebhookConfig(
  env: { get(key: string): string | undefined } = Deno.env,
): WebhookRuntimeConfig {
  assertTestOnly(env);
  const webhookSecret = (env.get('RAZORPAY_WEBHOOK_SECRET') ?? '').trim();
  if (!webhookSecret) {
    throw new ConfigError('RAZORPAY_WEBHOOK_SECRET is not configured.');
  }
  return { environment: 'test', webhookSecret };
}
