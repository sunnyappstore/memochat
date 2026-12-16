import crypto from 'node:crypto';
import { Router } from 'express';
import { BILLING_PLANS, BillingService, RevenueCatWebhookEvent } from '../billing/service.js';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';

export function verifyRevenueCatAuthHeader(
  authHeader: string | undefined,
  expectedSecret: string
): boolean {
  const cleanExpected = expectedSecret.trim();
  if (!cleanExpected || !authHeader) return false;
  const raw = authHeader.trim();
  const provided = raw.startsWith('Bearer ') ? raw.slice(7).trim() : raw;
  const a = Buffer.from(provided);
  const b = Buffer.from(cleanExpected);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

export function createBillingRouter(deps: { store: IMemoryStore; billing: BillingService }) {
  const api = Router();
  const { store, billing } = deps;

  api.get('/billing/plans', (_req, res) => {
    res.json({
      plans: Object.values(BILLING_PLANS),
      providers: billing.getStatus(),
      storeLinks: {
        googlePlayUrl: config.GOOGLE_PLAY_APP_URL,
        appStoreUrl: config.APPLE_APP_STORE_URL,
      },
    });
  });

  api.get('/users/:userId/subscription', requireAuth, requireTenantAccess, async (req, res) => {
    const subscription = await store.getSubscription(req.params.userId);
    res.json({
      subscription,
      plans: Object.values(BILLING_PLANS),
      providers: billing.getStatus(),
      storeLinks: {
        googlePlayUrl: config.GOOGLE_PLAY_APP_URL,
        appStoreUrl: config.APPLE_APP_STORE_URL,
      },
    });
  });

  // RevenueCat Webhook receiver (Google Play & App Store in-app subscriptions)
  api.post('/billing/revenuecat/webhook', async (req, res) => {
    const expectedSecret = config.REVENUECAT_WEBHOOK_SECRET.trim();
    if (expectedSecret) {
      if (!verifyRevenueCatAuthHeader(req.headers.authorization, expectedSecret)) {
        return res.status(401).json({
          error: 'Unauthorized RevenueCat webhook',
          code: 'INVALID_REVENUECAT_SECRET',
        });
      }
    } else if (config.NODE_ENV === 'production') {
      return res.status(503).json({
        error: 'REVENUECAT_WEBHOOK_SECRET is not configured in production',
        code: 'REVENUECAT_NOT_CONFIGURED',
      });
    }

    const body = req.body as { event?: RevenueCatWebhookEvent } | undefined;
    if (!body?.event) {
      return res.status(400).json({ error: 'Missing RevenueCat event payload' });
    }

    const result = await billing.handleRevenueCatEvent(body.event);
    return res.json({ received: true, ...result });
  });

  return api;
}
