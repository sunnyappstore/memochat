import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { BillingProvider, SubscriptionPlan, UserSubscription } from '../types/index.js';

export interface PlanLimits {
  maxMemories: number;
  maxReminders: number;
  maxVaultBytes: number;
  maxDailyMessages: number;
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

export type QuotaResource = 'memories' | 'reminders' | 'vault' | 'messages';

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
      maxDailyMessages: 15,
    },
    features: [
      '15 AI chat messages per day',
      '50 persistent memories',
      '10 active reminders',
      '25 MB Cloud Vault',
    ],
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
      maxDailyMessages: Number.POSITIVE_INFINITY,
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
      maxDailyMessages: Number.POSITIVE_INFINITY,
    },
    features: [
      'Everything in Pro Monthly',
      '50 GB Cloudflare R2 File Vault',
      'Priority AI inference & GDPR data controls',
      'Save 27% compared to monthly billing',
    ],
  },
};

export interface RevenueCatWebhookEvent {
  type?: string;
  id?: string;
  app_user_id?: string;
  original_app_user_id?: string;
  product_id?: string;
  new_product_id?: string;
  expiration_at_ms?: number | null;
}

export class BillingService {
  constructor(private store: IMemoryStore) {}

  isRevenueCatConfigured(): boolean {
    return Boolean(config.REVENUECAT_WEBHOOK_SECRET.trim());
  }

  getStatus() {
    return {
      provider: 'revenuecat' as const,
      revenueCatConfigured: this.isRevenueCatConfigured(),
      products: {
        pro_monthly: config.REVENUECAT_PRO_MONTHLY_PRODUCT_ID,
        pro_yearly: config.REVENUECAT_PRO_YEARLY_PRODUCT_ID,
      },
    };
  }

  resolvePlanFromProductId(productId: string | undefined | null): SubscriptionPlan | null {
    const id = (productId ?? '').trim().toLowerCase();
    if (!id) return null;
    if (
      id === config.REVENUECAT_PRO_YEARLY_PRODUCT_ID.toLowerCase() ||
      id.includes('year') ||
      id.includes('annual')
    ) {
      return 'pro_yearly';
    }
    if (
      id === config.REVENUECAT_PRO_MONTHLY_PRODUCT_ID.toLowerCase() ||
      id.includes('month') ||
      id.includes('pro')
    ) {
      return 'pro_monthly';
    }
    return null;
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

    if (resource === 'messages') {
      const limit = limits.maxDailyMessages;
      if (!Number.isFinite(limit)) {
        return {
          allowed: true,
          plan,
          resource,
          current: 0,
          limit: -1,
        };
      }
      const startOfUtcDay = new Date();
      startOfUtcDay.setUTCHours(0, 0, 0, 0);
      const current = await this.store.countUserMessagesSince(userId, startOfUtcDay.toISOString());
      const allowed = current < limit;
      return {
        allowed,
        plan,
        resource,
        current,
        limit,
        ...(allowed
          ? {}
          : {
              reason: `Daily free limit reached (${current}/${limit} AI messages today). Upgrade to MemoKernel Pro in the mobile app for unlimited AI chat!`,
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
    provider: BillingProvider = 'revenuecat',
    providerRef?: string,
    currentPeriodEndOverride?: string | null
  ): Promise<UserSubscription> {
    const def = BILLING_PLANS[plan];
    const currentPeriodEnd =
      currentPeriodEndOverride !== undefined
        ? currentPeriodEndOverride
        : def.durationDays > 0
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

  async handleRevenueCatEvent(event: RevenueCatWebhookEvent): Promise<{
    handled: boolean;
    eventType: string;
    userId?: string;
    subscription?: UserSubscription;
  }> {
    const eventType = String(event.type ?? '').toUpperCase();
    const userId = (event.app_user_id || event.original_app_user_id || '').trim();
    if (!eventType || !userId) {
      return { handled: false, eventType };
    }

    const user = await this.store.getUser(userId);
    if (!user) {
      return { handled: false, eventType, userId };
    }

    const periodEnd =
      typeof event.expiration_at_ms === 'number' && event.expiration_at_ms > 0
        ? new Date(event.expiration_at_ms).toISOString()
        : null;

    if (
      eventType === 'INITIAL_PURCHASE' ||
      eventType === 'RENEWAL' ||
      eventType === 'UNCANCELLATION' ||
      eventType === 'PRODUCT_CHANGE' ||
      eventType === 'NON_RENEWING_PURCHASE'
    ) {
      const productId = eventType === 'PRODUCT_CHANGE' ? (event.new_product_id || event.product_id) : event.product_id;
      const plan = this.resolvePlanFromProductId(productId) ?? 'pro_monthly';
      const subscription = await this.activateSubscription(
        userId,
        plan,
        'revenuecat',
        event.id ?? productId ?? undefined,
        periodEnd ?? undefined
      );
      return { handled: true, eventType, userId, subscription };
    }

    if (eventType === 'BILLING_ISSUE') {
      const existing = await this.store.getSubscription(userId);
      const subscription = await this.store.upsertSubscription({
        userId,
        plan: existing.plan,
        status: 'past_due',
        provider: 'revenuecat',
        providerRef: event.id ?? existing.providerRef ?? null,
        currentPeriodEnd: periodEnd ?? existing.currentPeriodEnd ?? null,
      });
      return { handled: true, eventType, userId, subscription };
    }

    if (eventType === 'CANCELLATION') {
      const existing = await this.store.getSubscription(userId);
      const subscription = await this.store.upsertSubscription({
        userId,
        plan: existing.plan,
        status: 'cancelled',
        provider: 'revenuecat',
        providerRef: event.id ?? existing.providerRef ?? null,
        currentPeriodEnd: periodEnd ?? existing.currentPeriodEnd ?? null,
      });
      return { handled: true, eventType, userId, subscription };
    }

    if (eventType === 'EXPIRATION') {
      const subscription = await this.store.upsertSubscription({
        userId,
        plan: 'free',
        status: 'active',
        provider: 'revenuecat',
        providerRef: event.id ?? null,
        currentPeriodEnd: null,
      });
      return { handled: true, eventType, userId, subscription };
    }

    return { handled: false, eventType, userId };
  }
}
