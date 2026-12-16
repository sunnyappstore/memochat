import { Router } from 'express';
import { z } from 'zod';
import { BILLING_PLANS, BillingService } from '../billing/service.js';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { TelegramClient } from '../channels/messaging.js';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { requireAdmin, requireAuth } from '../middleware/auth.js';
import { ReminderSchedulerService } from '../reminders/scheduler.js';
import { CloudflareR2VaultService } from '../storage/r2Vault.js';
import { SubscriptionPlan } from '../types/index.js';

const UpdatePlanSchema = z.object({
  plan: z.enum(['free', 'pro_monthly', 'pro_yearly']),
});

const UpdateFlagsSchema = z.object({
  isSuspended: z.boolean().optional(),
  adminFlags: z.array(z.string().trim().min(1).max(24)).max(8).optional(),
});

const BroadcastSchema = z.object({
  target: z.enum(['all', 'free', 'pro']).default('all'),
  message: z.string().trim().min(3).max(2000),
});

interface ResolvedRange {
  key: string;
  label: string;
  fromIso: string | null;
  toIso: string;
}

function resolveDateRange(rawRange?: unknown, rawFrom?: unknown, rawTo?: unknown): ResolvedRange {
  const key = String(rawRange ?? 'today').trim().toLowerCase();
  const now = new Date();
  const toEndOfToday = new Date(now);
  toEndOfToday.setUTCHours(23, 59, 59, 999);

  if (key === 'all') {
    return { key: 'all', label: 'All Time', fromIso: null, toIso: toEndOfToday.toISOString() };
  }

  if (key === 'weekly') {
    const start = new Date(now.getTime() - 6 * 24 * 60 * 60 * 1000);
    start.setUTCHours(0, 0, 0, 0);
    return { key: 'weekly', label: 'Last 7 Days', fromIso: start.toISOString(), toIso: toEndOfToday.toISOString() };
  }

  if (key === 'monthly') {
    const start = new Date(now.getTime() - 29 * 24 * 60 * 60 * 1000);
    start.setUTCHours(0, 0, 0, 0);
    return { key: 'monthly', label: 'Last 30 Days', fromIso: start.toISOString(), toIso: toEndOfToday.toISOString() };
  }

  if (key === 'yearly') {
    const start = new Date(now.getTime() - 364 * 24 * 60 * 60 * 1000);
    start.setUTCHours(0, 0, 0, 0);
    return { key: 'yearly', label: 'Last 365 Days', fromIso: start.toISOString(), toIso: toEndOfToday.toISOString() };
  }

  if (key === 'custom') {
    const fromStr = String(rawFrom ?? '').trim();
    const toStr = String(rawTo ?? '').trim();
    const parsedFrom = fromStr ? new Date(`${fromStr}T00:00:00.000Z`) : null;
    const parsedTo = toStr ? new Date(`${toStr}T23:59:59.999Z`) : toEndOfToday;
    const validFrom = parsedFrom && !Number.isNaN(parsedFrom.getTime()) ? parsedFrom.toISOString() : null;
    const validTo = !Number.isNaN(parsedTo.getTime()) ? parsedTo.toISOString() : toEndOfToday.toISOString();
    return {
      key: 'custom',
      label: fromStr && toStr ? `${fromStr} → ${toStr}` : 'Custom Range',
      fromIso: validFrom,
      toIso: validTo,
    };
  }

  const startOfUtcDay = new Date(now);
  startOfUtcDay.setUTCHours(0, 0, 0, 0);
  return {
    key: 'today',
    label: 'Today',
    fromIso: startOfUtcDay.toISOString(),
    toIso: toEndOfToday.toISOString(),
  };
}

export function createAdminRouter(deps: {
  store: IMemoryStore;
  billing: BillingService;
  cache: SemanticMemoryCache;
  scheduler: ReminderSchedulerService;
  telegram: TelegramClient;
  vault: CloudflareR2VaultService;
}) {
  const api = Router();
  const { store, billing, cache, scheduler, telegram, vault } = deps;

  // All /api/admin/* endpoints strictly require Bearer JWT + Admin role/email
  api.use('/admin', requireAuth, requireAdmin);

  api.get('/admin/overview', async (req, res) => {
    const range = resolveDateRange(req.query.range, req.query.from, req.query.to);
    const users = await store.listUsers();
    const fromMs = range.fromIso ? Date.parse(range.fromIso) : 0;
    const toMs = Date.parse(range.toIso);
    const msgFromIso = range.fromIso ?? '1970-01-01T00:00:00.000Z';

    let newUsersInRange = 0;
    let proMonthlyCount = 0;
    let proYearlyCount = 0;
    let suspendedCount = 0;
    let telegramLinkedCount = 0;
    let messagesInRange = 0;
    let totalMemories = 0;
    let activeReminders = 0;
    let totalVaultFiles = 0;
    let totalVaultBytes = 0;

    const usageRows: Array<{
      id: string;
      name: string;
      email: string;
      plan: SubscriptionPlan;
      messagesInRange: number;
      memories: number;
      vaultBytes: number;
    }> = [];

    for (const u of users) {
      const createdMs = Date.parse(u.createdAt);
      if (createdMs >= fromMs && createdMs <= toMs) {
        newUsersInRange++;
      }
      if (u.isSuspended) suspendedCount++;

      const [sub, msgCount, mems, rems, files, links] = await Promise.all([
        store.getSubscription(u.id),
        store.countUserMessagesInRange(u.id, msgFromIso, range.toIso),
        store.listMemories(u.id, false),
        store.listReminders(u.id, false),
        store.listStoredFiles(u.id),
        store.listChannelLinks(u.id),
      ]);

      const effectivePlan: SubscriptionPlan =
        sub && sub.status === 'active' ? sub.plan : 'free';
      if (effectivePlan === 'pro_monthly') proMonthlyCount++;
      if (effectivePlan === 'pro_yearly') proYearlyCount++;
      if (links.some((l) => l.platform === 'telegram')) telegramLinkedCount++;

      const userVaultBytes = files.reduce((acc, f) => acc + (f.sizeBytes || 0), 0);
      messagesInRange += msgCount;
      totalMemories += mems.length;
      activeReminders += rems.length;
      totalVaultFiles += files.length;
      totalVaultBytes += userVaultBytes;

      usageRows.push({
        id: u.id,
        name: u.name,
        email: u.email,
        plan: effectivePlan,
        messagesInRange: msgCount,
        memories: mems.length,
        vaultBytes: userVaultBytes,
      });
    }

    const proUsers = proMonthlyCount + proYearlyCount;
    const freeUsers = Math.max(0, users.length - proUsers);
    const estimatedMrrUsd = Number(
      (
        proMonthlyCount * BILLING_PLANS.pro_monthly.priceUsd +
        proYearlyCount * (BILLING_PLANS.pro_yearly.priceUsd / 12)
      ).toFixed(2)
    );

    const topHeavyUsers = [...usageRows]
      .sort((a, b) => b.messagesInRange - a.messagesInRange || b.memories - a.memories)
      .slice(0, 6);

    const cacheStats = cache.getStats();

    return res.json({
      range,
      kpis: {
        totalUsers: users.length,
        newUsersInRange,
        proUsers,
        freeUsers,
        suspendedCount,
        proMonthlyCount,
        proYearlyCount,
        estimatedMrrUsd,
        telegramLinkedCount,
        messagesInRange,
        totalMemories,
        activeReminders,
        totalVaultFiles,
        totalVaultBytes,
      },
      limits: BILLING_PLANS.free.limits,
      topHeavyUsers,
      systemHealth: {
        databaseMode: store.mode,
        redisBackend: cacheStats.backend,
        geminiConfigured: Boolean(config.GEMINI_API_KEY),
        telegramConfigured: telegram.isConfigured(),
        revenueCatConfigured: billing.getStatus().revenueCatConfigured,
        vaultBackend: vault.getStatus().backend,
        uptimeSeconds: Math.round(process.uptime()),
      },
    });
  });

  api.get('/admin/users', async (req, res) => {
    const q = String(req.query.q ?? '').trim().toLowerCase();
    const filter = String(req.query.filter ?? 'all').trim().toLowerCase();
    const range = resolveDateRange(req.query.range ?? 'all', req.query.from, req.query.to);
    const fromMs = range.fromIso ? Date.parse(range.fromIso) : 0;
    const toMs = Date.parse(range.toIso);
    const msgFromIso = range.fromIso ?? '1970-01-01T00:00:00.000Z';

    const startOfUtcDay = new Date();
    startOfUtcDay.setUTCHours(0, 0, 0, 0);
    const dayIso = startOfUtcDay.toISOString();

    const users = await store.listUsers();

    const enriched = await Promise.all(
      users.map(async (u) => {
        const [sub, todayMessages, rangeMessages, mems, rems, files, links] = await Promise.all([
          store.getSubscription(u.id),
          store.countUserMessagesSince(u.id, dayIso),
          store.countUserMessagesInRange(u.id, msgFromIso, range.toIso),
          store.listMemories(u.id, false),
          store.listReminders(u.id, false),
          store.listStoredFiles(u.id),
          store.listChannelLinks(u.id),
        ]);
        const plan: SubscriptionPlan = sub && sub.status === 'active' ? sub.plan : 'free';
        const telegramLinked = links.some((l) => l.platform === 'telegram');
        return {
          id: u.id,
          name: u.name,
          email: u.email,
          role: u.role,
          timezone: u.timezone,
          isSuspended: Boolean(u.isSuspended),
          adminFlags: u.adminFlags ?? [],
          createdAt: u.createdAt,
          plan,
          planStatus: sub?.status ?? 'active',
          provider: sub?.provider ?? 'none',
          todayMessages,
          rangeMessages,
          dailyLimit: plan === 'free' ? BILLING_PLANS.free.limits.maxDailyMessages : -1,
          memoriesCount: mems.length,
          remindersCount: rems.length,
          vaultFilesCount: files.length,
          vaultBytes: files.reduce((acc, f) => acc + (f.sizeBytes || 0), 0),
          telegramLinked,
        };
      })
    );

    const filtered = enriched.filter((u) => {
      if (range.fromIso) {
        const createdMs = Date.parse(u.createdAt);
        if (createdMs < fromMs || createdMs > toMs) return false;
      }
      if (q && !u.name.toLowerCase().includes(q) && !u.email.toLowerCase().includes(q) && !u.id.toLowerCase().includes(q)) {
        return false;
      }
      if (filter === 'pro') return u.plan !== 'free';
      if (filter === 'free') return u.plan === 'free';
      if (filter === 'telegram') return u.telegramLinked;
      if (filter === 'suspended') return u.isSuspended;
      if (filter === 'vip' || filter === 'beta' || filter === 'flagged') {
        return u.adminFlags.includes(filter);
      }
      return true;
    });

    filtered.sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));

    return res.json({ users: filtered, total: filtered.length, range });
  });

  api.patch('/admin/users/:userId/plan', async (req, res) => {
    const parsed = UpdatePlanSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid plan payload', details: parsed.error.flatten() });
    }
    const targetUser = await store.getUser(req.params.userId);
    if (!targetUser) {
      return res.status(404).json({ error: 'User not found' });
    }

    const { plan } = parsed.data;
    const subscription = await billing.activateSubscription(
      targetUser.id,
      plan,
      plan === 'free' ? 'none' : 'revenuecat',
      `admin:${req.authUser!.email}`
    );
    await cache.invalidateUser(targetUser.id);
    return res.json({ updated: true, subscription });
  });

  api.patch('/admin/users/:userId/flags', async (req, res) => {
    const parsed = UpdateFlagsSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid flags payload', details: parsed.error.flatten() });
    }
    const targetUserId = req.params.userId;
    if (parsed.data.isSuspended === true && targetUserId === req.authUser!.sub) {
      return res.status(400).json({ error: 'Admin cannot suspend their own active account.' });
    }
    const updated = await store.updateUserAdminFlags(targetUserId, parsed.data);
    if (!updated) {
      return res.status(404).json({ error: 'User not found' });
    }
    await cache.invalidateUser(targetUserId);
    return res.json({ updated: true, user: updated });
  });

  api.delete('/admin/users/:userId', async (req, res) => {
    const targetUserId = req.params.userId;
    if (targetUserId === req.authUser!.sub) {
      return res.status(400).json({ error: 'Admin cannot delete their own active account from dashboard.' });
    }
    const purged = await store.purgeUserData(targetUserId);
    await cache.invalidateUser(targetUserId);
    if (!purged) {
      return res.status(404).json({ error: 'User not found' });
    }
    return res.json({ deleted: true, userId: targetUserId });
  });

  api.get('/admin/broadcasts', async (req, res) => {
    const range = resolveDateRange(req.query.range ?? 'all', req.query.from, req.query.to);
    const fromMs = range.fromIso ? Date.parse(range.fromIso) : 0;
    const toMs = Date.parse(range.toIso);
    const all = await store.listAdminBroadcasts(100);
    const filtered = range.fromIso
      ? all.filter((b) => {
          const t = Date.parse(b.createdAt);
          return t >= fromMs && t <= toMs;
        })
      : all;
    return res.json({ broadcasts: filtered, total: filtered.length, range });
  });

  api.post('/admin/broadcast/telegram', async (req, res) => {
    const parsed = BroadcastSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid broadcast payload', details: parsed.error.flatten() });
    }
    if (!telegram.isConfigured()) {
      return res.status(503).json({ error: 'Telegram Bot is not configured on this server.' });
    }

    const { target, message } = parsed.data;
    const users = await store.listUsers();
    let sent = 0;
    let failed = 0;
    let matched = 0;

    for (const u of users) {
      if (u.isSuspended) continue;
      const [sub, links] = await Promise.all([
        store.getSubscription(u.id),
        store.listChannelLinks(u.id),
      ]);
      const tgLink = links.find((l) => l.platform === 'telegram');
      if (!tgLink) continue;

      const isPro = Boolean(sub && sub.status === 'active' && sub.plan !== 'free');
      if (target === 'pro' && !isPro) continue;
      if (target === 'free' && isPro) continue;

      matched++;
      const ok = await telegram.sendMessage(tgLink.externalId, message).catch(() => false);
      if (ok) sent++;
      else failed++;
    }

    const log = await store.recordAdminBroadcast({
      adminEmail: req.authUser!.email,
      target,
      message,
      matchedCount: matched,
      sentCount: sent,
      failedCount: failed,
    });

    return res.json({ ok: true, target, matched, sent, failed, log });
  });

  api.post('/admin/ops/trigger-reminders', async (_req, res) => {
    const processed = await scheduler.processDueNow();
    return res.json({ ok: true, stats: { processed }, timestamp: new Date().toISOString() });
  });

  return api;
}
