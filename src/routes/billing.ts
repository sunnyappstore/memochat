import { Router } from 'express';
import { z } from 'zod';
import { BILLING_PLANS, BillingService } from '../billing/service.js';
import { IMemoryStore } from '../db/store.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { SubscriptionPlan } from '../types/index.js';

const CheckoutSchema = z.object({
  plan: z.enum(['pro_monthly', 'pro_yearly']),
  provider: z.enum(['bkash', 'stripe']),
});

export function createBillingRouter(deps: { store: IMemoryStore; billing: BillingService }) {
  const api = Router();
  const { store, billing } = deps;

  api.get('/billing/plans', (_req, res) => {
    res.json({
      plans: Object.values(BILLING_PLANS),
      providers: billing.getStatus(),
    });
  });

  api.get('/users/:userId/subscription', requireAuth, requireTenantAccess, async (req, res) => {
    const subscription = await store.getSubscription(req.params.userId);
    res.json({ subscription, plans: Object.values(BILLING_PLANS), providers: billing.getStatus() });
  });

  api.post('/billing/checkout', requireAuth, async (req, res) => {
    const parsed = CheckoutSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid checkout payload', details: parsed.error.flatten() });
    }
    const userId = req.authUser!.sub;
    const { plan, provider } = parsed.data;

    try {
      const checkout =
        provider === 'bkash'
          ? await billing.createBkashCheckout(userId, plan)
          : await billing.createStripeCheckout(userId, plan);
      return res.json({ checkout });
    } catch (err) {
      return res.status(503).json({
        error: err instanceof Error ? err.message : 'Checkout initialization failed',
        code: 'BILLING_PROVIDER_NOT_CONFIGURED',
      });
    }
  });

  // bKash Tokenized Checkout callback redirect
  api.get('/billing/bkash/callback', async (req, res) => {
    const status = String(req.query.status ?? '');
    const paymentID = String(req.query.paymentID ?? '');
    const userId = String(req.query.userId ?? '');
    const plan = String(req.query.plan ?? 'pro_monthly') as SubscriptionPlan;

    if (status === 'success' && paymentID && userId && (plan === 'pro_monthly' || plan === 'pro_yearly')) {
      await billing.activateSubscription(userId, plan, 'bkash', paymentID);
      return res.redirect(302, '/?billing=success&provider=bkash');
    }
    return res.redirect(302, '/?billing=failed&provider=bkash');
  });

  // Stripe Webhook receiver
  api.post('/billing/stripe/webhook', async (req, res) => {
    const event = req.body as {
      type?: string;
      data?: {
        object?: {
          id?: string;
          metadata?: { userId?: string; plan?: SubscriptionPlan };
        };
      };
    };

    if (event?.type === 'checkout.session.completed') {
      const session = event.data?.object;
      const userId = session?.metadata?.userId;
      const plan = session?.metadata?.plan;
      if (userId && (plan === 'pro_monthly' || plan === 'pro_yearly')) {
        await billing.activateSubscription(userId, plan, 'stripe', session?.id);
      }
    }
    return res.json({ received: true });
  });

  return api;
}
