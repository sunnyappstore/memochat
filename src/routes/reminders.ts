import crypto from 'node:crypto';
import { Request, Response, Router } from 'express';
import { z } from 'zod';
import { BillingService } from '../billing/service.js';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { ReminderSchedulerService } from '../reminders/scheduler.js';

const CreateReminderSchema = z.object({
  title: z.string().min(2).max(200),
  notes: z.string().max(400).optional().default(''),
  dueAt: z.string().refine((val) => !Number.isNaN(Date.parse(val)), {
    message: 'dueAt must be a valid ISO-8601 date/time string',
  }),
  timezone: z.string().optional().default(config.DEFAULT_TIMEZONE),
  recurrence: z.enum(['none', 'daily', 'weekly', 'monthly']).optional().default('none'),
  channel: z.enum(['web', 'telegram', 'whatsapp']).optional().default('web'),
  channelTarget: z.string().nullable().optional(),
});

const SnoozeSchema = z.object({
  minutes: z.number().min(1).max(10_080).default(60),
});

export function createRemindersRouter(deps: {
  store: IMemoryStore;
  scheduler: ReminderSchedulerService;
  billing?: BillingService;
}) {
  const api = Router();
  const { store, scheduler, billing } = deps;

  api.get('/users/:userId/reminders', requireAuth, requireTenantAccess, async (req, res) => {
    const includeInactive = req.query.includeInactive === 'true';
    const reminders = await store.listReminders(req.params.userId, includeInactive);
    const notifications = await scheduler.getDeliveredNotificationsAsync(req.params.userId);
    res.json({
      reminders,
      notifications,
      scheduler: scheduler.getTelemetry(),
    });
  });

  api.post('/users/:userId/reminders', requireAuth, requireTenantAccess, async (req, res) => {
    const parsed = CreateReminderSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid reminder payload', details: parsed.error.flatten() });
    }
    if (billing) {
      const quota = await billing.checkQuota(req.params.userId, 'reminders');
      if (!quota.allowed) {
        return res.status(402).json({
          error: quota.reason,
          code: 'QUOTA_EXCEEDED',
          quota,
        });
      }
    }
    const reminder = await scheduler.createAndSchedule({
      userId: req.params.userId,
      ...parsed.data,
    });
    return res.status(201).json({ reminder });
  });

  api.post(
    '/users/:userId/reminders/:reminderId/snooze',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      const parsed = SnoozeSchema.safeParse(req.body ?? {});
      if (!parsed.success) {
        return res.status(400).json({ error: 'Invalid snooze minutes' });
      }
      const updated = await scheduler.snoozeReminder(
        req.params.reminderId,
        req.params.userId,
        parsed.data.minutes
      );
      if (!updated) return res.status(404).json({ error: 'Reminder not found' });
      return res.json({ reminder: updated });
    }
  );

  api.post(
    '/users/:userId/reminders/:reminderId/complete',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      const updated = await scheduler.completeReminder(req.params.reminderId, req.params.userId);
      if (!updated) return res.status(404).json({ error: 'Reminder not found' });
      return res.json({ reminder: updated });
    }
  );

  api.delete(
    '/users/:userId/reminders/:reminderId',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      const updated = await scheduler.cancelReminder(req.params.reminderId, req.params.userId);
      if (!updated) return res.status(404).json({ error: 'Reminder not found' });
      return res.json({ cancelled: true, reminder: updated });
    }
  );

  // Serverless Cron Trigger (Vercel Cron / cron-job.org / Upstash QStash)
  const handleCronTrigger = async (req: Request, res: Response) => {
    const expected = config.CRON_SECRET.trim();
    if (expected) {
      const authHeader = req.headers.authorization ?? '';
      const bearer = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
      const xSecret = Array.isArray(req.headers['x-cron-secret'])
        ? req.headers['x-cron-secret'][0]
        : (req.headers['x-cron-secret'] ?? '');
      const qSecret = typeof req.query.secret === 'string' ? req.query.secret : '';
      const provided = bearer || String(xSecret).trim() || qSecret.trim();

      const a = Buffer.from(provided);
      const b = Buffer.from(expected);
      if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
        return res.status(401).json({ error: 'Unauthorized cron trigger', code: 'INVALID_CRON_SECRET' });
      }
    } else if (config.NODE_ENV === 'production') {
      return res.status(503).json({
        error: 'CRON_SECRET is not configured in production',
        code: 'CRON_NOT_CONFIGURED',
      });
    }

    const firedCount = await scheduler.processDueNow();
    return res.json({
      ok: true,
      firedCount,
      timestamp: new Date().toISOString(),
    });
  };

  api.get('/internal/cron/reminders', handleCronTrigger);
  api.post('/internal/cron/reminders', handleCronTrigger);

  return api;
}
