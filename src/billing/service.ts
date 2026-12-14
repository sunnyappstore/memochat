import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { BillingProvider, SubscriptionPlan, UserSubscription } from '../types/index.js';

export interface PlanDefinition {
  id: SubscriptionPlan;
  name: string;
  priceBdt: number;
  priceUsd: number;
  durationDays: number;
  features: string[];
}

export const BILLING_PLANS: Record<SubscriptionPlan, PlanDefinition> = {
  free: {
    id: 'free',
    name: 'Free Starter',
    priceBdt: 0,
    priceUsd: 0,
    durationDays: 0,
    features: ['50 persistent memories', '10 active reminders', '25 MB File Vault'],
  },
  pro_monthly: {
    id: 'pro_monthly',
    name: 'Pro Monthly',
    priceBdt: 290,
    priceUsd: 4,
    durationDays: 30,
    features: [
      'Unlimited persistent memories & Knowledge Graph',
      'Unlimited recurring reminders + follow-up nudges',
      'WhatsApp + Telegram multi-platform sync',
      'Voice notes, Image OCR, PDF & URL/YouTube ingestion',
      '5 GB Cloudflare R2 File Vault + MCP Server access',
    ],
  },
  pro_yearly: {
    id: 'pro_yearly',
    name: 'Pro Yearly (Best Value)',
    priceBdt: 1990,
    priceUsd: 29,
    durationDays: 365,
    features: [
      'Everything in Pro Monthly',
      '25 GB Cloudflare R2 File Vault',
      'Priority Gemini inference & self-hosted LLM routing',
      'Save 43% compared to monthly billing',
    ],
  },
};

export class BillingService {
  constructor(private store: IMemoryStore) {}

  isBkashConfigured(): boolean {
    return Boolean(
      config.BKASH_APP_KEY &&
        config.BKASH_APP_SECRET &&
        config.BKASH_USERNAME &&
        config.BKASH_PASSWORD
    );
  }

  isStripeConfigured(): boolean {
    return Boolean(config.STRIPE_SECRET_KEY);
  }

  getStatus() {
    return {
      bkashConfigured: this.isBkashConfigured(),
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

  async createBkashCheckout(userId: string, plan: Exclude<SubscriptionPlan, 'free'>) {
    const def = BILLING_PLANS[plan];
    if (!this.isBkashConfigured()) {
      throw new Error(
        'bKash credentials not configured. Set BKASH_APP_KEY, BKASH_APP_SECRET, BKASH_USERNAME, and BKASH_PASSWORD in .env.'
      );
    }

    const base = config.BKASH_BASE_URL.replace(/\/$/, '');
    const tokenRes = await fetch(`${base}/tokenized/checkout/token/grant`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        username: config.BKASH_USERNAME,
        password: config.BKASH_PASSWORD,
      },
      body: JSON.stringify({
        app_key: config.BKASH_APP_KEY,
        app_secret: config.BKASH_APP_SECRET,
      }),
    });
    const tokenData = (await tokenRes.json()) as { id_token?: string; statusMessage?: string };
    if (!tokenRes.ok || !tokenData.id_token) {
      throw new Error(`bKash token grant failed: ${tokenData.statusMessage ?? tokenRes.status}`);
    }

    const callbackUrl = `${config.APP_BASE_URL.replace(/\/$/, '')}/api/billing/bkash/callback?userId=${encodeURIComponent(userId)}&plan=${encodeURIComponent(plan)}`;
    const createRes = await fetch(`${base}/tokenized/checkout/create`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: tokenData.id_token,
        'X-APP-Key': config.BKASH_APP_KEY,
      },
      body: JSON.stringify({
        mode: '0011',
        payerReference: userId,
        callbackURL: callbackUrl,
        amount: String(def.priceBdt),
        currency: 'BDT',
        intent: 'sale',
        merchantInvoiceNumber: `MC-${Date.now()}`,
      }),
    });
    const createData = (await createRes.json()) as {
      paymentID?: string;
      bkashURL?: string;
      statusMessage?: string;
    };
    if (!createRes.ok || !createData.bkashURL) {
      throw new Error(`bKash checkout create failed: ${createData.statusMessage ?? createRes.status}`);
    }

    return {
      provider: 'bkash' as const,
      paymentId: createData.paymentID ?? '',
      checkoutUrl: createData.bkashURL,
      amountBdt: def.priceBdt,
    };
  }

  async createStripeCheckout(userId: string, plan: Exclude<SubscriptionPlan, 'free'>) {
    const def = BILLING_PLANS[plan];
    if (!this.isStripeConfigured()) {
      throw new Error('Stripe not configured. Set STRIPE_SECRET_KEY in .env.');
    }

    const params = new URLSearchParams({
      mode: 'payment',
      success_url: `${config.APP_BASE_URL.replace(/\/$/, '')}/?billing=success&plan=${plan}`,
      cancel_url: `${config.APP_BASE_URL.replace(/\/$/, '')}/?billing=cancelled`,
      'metadata[userId]': userId,
      'metadata[plan]': plan,
      'line_items[0][quantity]': '1',
      'line_items[0][price_data][currency]': 'usd',
      'line_items[0][price_data][unit_amount]': String(def.priceUsd * 100),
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
      amountUsd: def.priceUsd,
    };
  }
}
