import crypto from 'node:crypto';
import dotenv from 'dotenv';
import { z } from 'zod';

dotenv.config();

const EnvSchema = z.object({
  PORT: z.coerce.number().default(3000),
  NODE_ENV: z.enum(['development', 'production', 'test']).default('development'),
  // Authentication & Security
  JWT_SECRET: z
    .string()
    .optional()
    .transform((v) =>
      v && v.trim().length >= 16
        ? v.trim()
        : crypto
            .createHash('sha256')
            .update(v && v.trim().length > 0 ? v.trim() : 'memochat-default-ephemeral-secret')
            .digest('hex')
    ),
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
  LOCAL_DATA_FILE: z.string().default('./data/memochat-store.json'),
  // Memory Compaction
  COMPACTION_MIN_EPISODIC: z.coerce.number().default(6),
  // Localization & Proactive Reminders
  DEFAULT_TIMEZONE: z.string().default('Asia/Dhaka'),
  REMINDER_FOLLOWUP_MINUTES: z.coerce.number().default(30),
  REMINDER_MAX_FOLLOWUPS: z.coerce.number().default(2),
  // Telegram Bot API
  TELEGRAM_BOT_TOKEN: z.string().optional().default(''),
  TELEGRAM_WEBHOOK_SECRET: z.string().optional().default(''),
  // WhatsApp Cloud API (Meta)
  WHATSAPP_ACCESS_TOKEN: z.string().optional().default(''),
  WHATSAPP_PHONE_NUMBER_ID: z.string().optional().default(''),
  WHATSAPP_VERIFY_TOKEN: z.string().optional().default('memochat-whatsapp-verify'),
  WHATSAPP_API_VERSION: z.string().default('v21.0'),
  // Cloudflare R2 Original File Vault (S3-compatible)
  R2_ACCOUNT_ID: z.string().optional().default(''),
  R2_ACCESS_KEY_ID: z.string().optional().default(''),
  R2_SECRET_ACCESS_KEY: z.string().optional().default(''),
  R2_BUCKET_NAME: z.string().optional().default(''),
  R2_PUBLIC_URL: z.string().optional().default(''),
  LOCAL_VAULT_DIR: z.string().default('./data/vault'),
  // Billing & Subscriptions (bKash + Stripe)
  APP_BASE_URL: z.string().default('http://localhost:3000'),
  BKASH_BASE_URL: z.string().default('https://tokenized.sandbox.bka.sh/v1.2.0-beta'),
  BKASH_APP_KEY: z.string().optional().default(''),
  BKASH_APP_SECRET: z.string().optional().default(''),
  BKASH_USERNAME: z.string().optional().default(''),
  BKASH_PASSWORD: z.string().optional().default(''),
  STRIPE_SECRET_KEY: z.string().optional().default(''),
  STRIPE_WEBHOOK_SECRET: z.string().optional().default(''),
  // Google Calendar 2-Way Sync (OAuth 2.0)
  GOOGLE_CLIENT_ID: z.string().optional().default(''),
  GOOGLE_CLIENT_SECRET: z.string().optional().default(''),
  GOOGLE_REDIRECT_URI: z.string().optional().default(''),
});

export const config = EnvSchema.parse(process.env);
export type AppConfig = typeof config;
