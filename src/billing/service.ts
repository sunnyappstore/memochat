import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { BillingProvider, SubscriptionPlan, UserSubscription } from '../types/index.js';

export interface PlanLimits {
  maxMemories: number;
  maxReminders: number;
  maxVaultBytes: number;
}

export interface PlanDefinition {
  id: SubscriptionPlan;
  name: string;
  priceUsd: number;
  priceEur: number;
  durationDays: number;
  limits: PlanLimits;
  features: string[];
}

export type QuotaResource = 'memories' | 'reminders' | 'vault';

export interface QuotaCheckResult {
  allowed: boolean;
  plan: SubscriptionPlan;
  resource: QuotaResource;
  current: number;
  limit: number;
  reason?: string;
}

const MB = 1024 * 1024;
const GB = 1024 * MB;

export const BILLING_PLANS: Record<SubscriptionPlan, PlanDefinition> = {
  free: {
    id: 'free',
    name: 'Free Starter',
    priceUsd: 0,
    priceEur: 0,
    durationDays: 0,
    limits: {
      maxMemories: 50,
      maxReminders: 10,
      maxVaultBytes: 25 * MB,
    },
    features: ['50 persistent memories', '10 active reminders', '25 MB Cloudflare R2 Vault'],
  },
  pro_monthly: {
    id: 'pro_monthly',
    name: 'Pro Monthly',
    priceUsd: 9,
    priceEur: 9,
    durationDays: 30,
    limits: {
      maxMemories: Number.POSITIVE_INFINITY,
      maxReminders: Number.POSITIVE_INFINITY,
      maxVaultBytes: 10 * GB,
    },
    features: [
      'Unlimited persistent memories & Knowledge Graph',
      'Unlimited recurring reminders + Google Calendar 2-way sync',
      'WhatsApp & Telegram interactive buttons',
      'Voice notes, Image OCR, PDF & URL/YouTube ingestion',
      '10 GB Cloudflare R2 File Vault + MCP Server access',
    ],
  },
  pro_yearly: {
    id: 'pro_yearly',
    name: 'Pro Yearly (Best Value)',
    priceUsd: 79,
    priceEur: 75,
    durationDays: 365,
    limits: {
      maxMemories: Number.POSITIVE_INFINITY,
      maxReminders: Number.POSITIVE_INFINITY,
      maxVaultBytes: 50 * GB,
    },
    features: [
      'Everything in Pro Monthly',
      '50 GB Cloudflare R2 File Vault',
      'Priority AI inference & GDPR data controls',
      'Save 27% compared to monthly billing',
    ],
  },
};

export class BillingService {
  constructor(private store: IMemoryStore) {}

  isStripeConfigured(): boolean {
    return Boolean(config.STRIPE_SECRET_KEY);
  }

  getStatus() {
    return {
      stripeConfigured: this.isStripeConfigured(),
    };
  }

  async getEffectivePlan(userId: string): Promise<SubscriptionPlan> {
    const sub = await this.store.getSubscription(userId);
    if (sub.status !== 'active') return 'free';
    if (sub.currentPeriodEnd && Date.parse(sub.currentPeriodEnd) <= Date.now()) {
      return 'free';
    }
    return sub.plan;
  }

  async checkQuota(
    userId: string,
    resource: QuotaResource,
    additionalBytes = 0
  ): Promise<QuotaCheckResult> {
    const plan = await this.getEffectivePlan(userId);
    const limits = BILLING_PLANS[plan].limits;

    if (resource === 'memories') {
      const current = (await this.store.listMemories(userId, false)).length;
      const limit = limits.maxMemories;
      const allowed = current < limit;
      return {
        allowed,
        plan,
        resource,
        current,
        limit: Number.isFinite(limit) ? limit : -1,
        ...(allowed
          ? {}
          : {
              reason: `Plan "${BILLING_PLANS[plan].name}" limit reached (${current}/${limit} active memories). Upgrade to Pro for unlimited memories.`,
            }),
      };
    }

    if (resource === 'reminders') {
      const current = (await this.store.listReminders(userId, false)).length;
      const limit = limits.maxReminders;
      const allowed = current < limit;
      return {
        allowed,
        plan,
        resource,
        current,
        limit: Number.isFinite(limit) ? limit : -1,
        ...(allowed
          ? {}
          : {
              reason: `Plan "${BILLING_PLANS[plan].name}" limit reached (${current}/${limit} active reminders). Upgrade to Pro for unlimited reminders.`,
            }),
      };
    }

    const files = await this.store.listStoredFiles(userId);
    const current = files.reduce((acc, f) => acc + (f.sizeBytes || 0), 0);
    const limit = limits.maxVaultBytes;
    const allowed = current + Math.max(0, additionalBytes) <= limit;
    return {
      allowed,
      plan,
      resource,
      current,
      limit,
      ...(allowed
        ? {}
        : {
            reason: `Vault storage limit reached for "${BILLING_PLANS[plan].name}" (${Math.round(limit / MB)} MB max). Upgrade to Pro for more storage.`,
          }),
    };
  }

  async activateSubscription(
    userId: string,
    plan: SubscriptionPlan,
    provider: BillingProvider,
    providerRef?: string
  ): Promise<UserSubscription> {
    const def = BILLING_PLANS[plan];
    const currentPeriodEnd =
      def.durationDays > 0
        ? new Date(Date.now() + def.durationDays * 86_400_000).toISOString()
        : null;
    return this.store.upsertSubscription({
      userId,
      plan,
      status: 'active',
      provider,
      providerRef: providerRef ?? null,
      currentPeriodEnd,
    });
  }

  async createStripeCheckout(
    userId: string,
    plan: Exclude<SubscriptionPlan, 'free'>,
    currency: 'usd' | 'eur' = 'usd'
  ) {
    const def = BILLING_PLANS[plan];
    if (!this.isStripeConfigured()) {
      throw new Error('Stripe is not configured. Set STRIPE_SECRET_KEY in .env.');
    }

    const amount = currency === 'eur' ? def.priceEur : def.priceUsd;
    const params = new URLSearchParams({
      mode: 'payment',
      success_url: `${config.APP_BASE_URL.replace(/\/$/, '')}/?billing=success&plan=${plan}`,
      cancel_url: `${config.APP_BASE_URL.replace(/\/$/, '')}/?billing=cancelled`,
      'metadata[userId]': userId,
      'metadata[plan]': plan,
      'line_items[0][quantity]': '1',
      'line_items[0][price_data][currency]': currency,
      'line_items[0][price_data][unit_amount]': String(amount * 100),
      'line_items[0][price_data][product_data][name]': `MemoKernel ${def.name}`,
    });

    const res = await fetch('https://api.stripe.com/v1/checkout/sessions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${config.STRIPE_SECRET_KEY}`,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: params.toString(),
    });
    const data = (await res.json()) as { id?: string; url?: string; error?: { message?: string } };
    if (!res.ok || !data.url) {
      throw new Error(`Stripe checkout failed: ${data.error?.message ?? res.status}`);
    }

    return {
      provider: 'stripe' as const,
      sessionId: data.id ?? '',
      checkoutUrl: data.url,
      amount,
      currency: currency.toUpperCase(),
    };
  }
}
