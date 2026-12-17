import crypto from 'node:crypto';
import dotenv from 'dotenv';
import { z } from 'zod';

dotenv.config();

const INSECURE_JWT_PLACEHOLDERS = new Set([
  'replace-with-a-strong-64-char-random-secret-key',
  'changeme',
  'secret',
  'memokernel-default-ephemeral-secret',
]);

const RawEnvSchema = z.object({
  PORT: z.coerce.number().default(3000),
  NODE_ENV: z.enum(['development', 'production', 'test']).default('development'),
  // Authentication & Security
  ADMIN_EMAILS: z.string().default('suny.dev.io@gmail.com'),
  JWT_SECRET: z.string().optional().default(''),
  TOKEN_ENCRYPTION_KEY: z.string().optional().default(''),
  JWT_EXPIRES_IN: z.string().default('7d'),
  RATE_LIMIT_WINDOW_MS: z.coerce.number().default(60_000),
  RATE_LIMIT_MAX_REQUESTS: z.coerce.number().default(120),
  // LLM Providers
  GEMINI_API_KEY: z.string().optional().default(''),
  GEMINI_CHAT_MODEL: z.string().default('gemini-2.5-flash'),
  GEMINI_EXTRACTOR_MODEL: z.string().default('gemini-2.5-flash'),
  GEMINI_EMBEDDING_MODEL: z.string().default('gemini-embedding-001'),
  SELF_HOSTED_LLM_URL: z.string().default('http://localhost:11434/v1'),
  SELF_HOSTED_LLM_MODEL: z.string().default('qwen2.5:7b-instruct'),
  SELF_HOSTED_API_KEY: z.string().default('ollama'),
  // Storage & Distributed Infrastructure
  DATABASE_URL: z.string().optional().default(''),
  REDIS_URL: z.string().optional().default(''),
  LOCAL_DATA_FILE: z.string().default('./data/memokernel-store.json'),
  // Memory Compaction
  COMPACTION_MIN_EPISODIC: z.coerce.number().default(6),
  // Localization & Proactive Reminders
  DEFAULT_TIMEZONE: z.string().default('UTC'),
  REMINDER_FOLLOWUP_MINUTES: z.coerce.number().default(30),
  REMINDER_MAX_FOLLOWUPS: z.coerce.number().default(2),
  CRON_SECRET: z.string().optional().default(''),
  // Telegram Bot API
  TELEGRAM_BOT_TOKEN: z.string().optional().default(''),
  TELEGRAM_WEBHOOK_SECRET: z.string().optional().default(''),
  // WhatsApp Cloud API (Meta)
  WHATSAPP_ACCESS_TOKEN: z.string().optional().default(''),
  WHATSAPP_PHONE_NUMBER_ID: z.string().optional().default(''),
  WHATSAPP_VERIFY_TOKEN: z.string().optional().default('memokernel-whatsapp-verify'),
  WHATSAPP_APP_SECRET: z.string().optional().default(''),
  WHATSAPP_API_VERSION: z.string().default('v21.0'),
  // Cloudflare R2 Original File Vault (S3-compatible)
  R2_ACCOUNT_ID: z.string().optional().default(''),
  R2_ACCESS_KEY_ID: z.string().optional().default(''),
  R2_SECRET_ACCESS_KEY: z.string().optional().default(''),
  R2_BUCKET_NAME: z.string().optional().default(''),
  R2_PUBLIC_URL: z.string().optional().default(''),
  LOCAL_VAULT_DIR: z.string().default('./data/vault'),
  // Billing & Subscriptions (RevenueCat — Google Play & App Store In-App Subscriptions)
  APP_BASE_URL: z.string().default('http://localhost:3000'),
  GOOGLE_PLAY_APP_URL: z
    .string()
    .default('https://play.google.com/store/apps/details?id=com.robiulsuny.memokernel'),
  APPLE_APP_STORE_URL: z.string().optional().default(''),
  REVENUECAT_WEBHOOK_SECRET: z.string().optional().default(''),
  REVENUECAT_PRO_MONTHLY_PRODUCT_ID: z.string().default('memokernel_pro_monthly'),
  REVENUECAT_PRO_YEARLY_PRODUCT_ID: z.string().default('memokernel_pro_yearly'),
  // Google Calendar 2-Way Sync & Google Sign-In (OAuth 2.0)
  GOOGLE_CLIENT_ID: z.string().optional().default(''),
  GOOGLE_ANDROID_CLIENT_ID: z.string().optional().default(''),
  GOOGLE_IOS_CLIENT_ID: z.string().optional().default(''),
  GOOGLE_CLIENT_SECRET: z.string().optional().default(''),
  GOOGLE_REDIRECT_URI: z.string().optional().default(''),
  // Transactional Email (Resend HTTP API — Password Reset OTPs)
  RESEND_API_KEY: z.string().optional().default(''),
  EMAIL_FROM: z.string().default('MemoKernel <onboarding@resend.dev>'),
});

export function parseConfig(env: NodeJS.ProcessEnv = process.env) {
  const raw = RawEnvSchema.parse(env);
  const trimmedJwt = raw.JWT_SECRET.trim();

  if (raw.NODE_ENV === 'production') {
    if (trimmedJwt.length < 32 || INSECURE_JWT_PLACEHOLDERS.has(trimmedJwt.toLowerCase())) {
      throw new Error(
        'FATAL: JWT_SECRET must be set to a strong secret (>= 32 chars) in production (NODE_ENV=production).'
      );
    }
  }

  const resolvedJwtSecret =
    trimmedJwt.length >= 16
      ? trimmedJwt
      : crypto
          .createHash('sha256')
          .update(trimmedJwt.length > 0 ? trimmedJwt : 'memokernel-default-ephemeral-secret')
          .digest('hex');

  return {
    ...raw,
    JWT_SECRET: resolvedJwtSecret,
  };
}

export const config = parseConfig(process.env);
export type AppConfig = ReturnType<typeof parseConfig>;

export function isAdminEmail(email: string | undefined | null): boolean {
  if (!email) return false;
  const normalized = email.trim().toLowerCase();
  const list = config.ADMIN_EMAILS.split(',')
    .map((e) => e.trim().toLowerCase())
    .filter(Boolean);
  return list.includes(normalized);
}
