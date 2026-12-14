import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { BillingProvider, SubscriptionPlan, UserSubscription } from '../types/index.js';

export interface PlanDefinition {
  id: SubscriptionPlan;
  name: string;
  priceUsd: number;
  priceEur: number;
  durationDays: number;
  features: string[];
}

export const BILLING_PLANS: Record<SubscriptionPlan, PlanDefinition> = {
  free: {
    id: 'free',
    name: 'Free Starter',
    priceUsd: 0,
    priceEur: 0,
    durationDays: 0,
    features: ['50 persistent memories', '10 active reminders', '25 MB Cloudflare R2 Vault'],
  },
  pro_monthly: {
    id: 'pro_monthly',
    name: 'Pro Monthly',
    priceUsd: 9,
    priceEur: 9,
    durationDays: 30,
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
      'line_items[0][price_data][product_data][name]': `MemoChat ${def.name}`,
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
