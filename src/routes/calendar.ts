import { Router } from 'express';
import { GoogleCalendarService } from '../calendar/googleCalendar.js';
import { IMemoryStore } from '../db/store.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';

export function createCalendarRouter(deps: {
  store: IMemoryStore;
  calendar: GoogleCalendarService;
}) {
  const api = Router();
  const { store, calendar } = deps;

  api.get('/users/:userId/calendar/status', requireAuth, requireTenantAccess, async (req, res) => {
    const conn = await store.getGoogleCalendarConnection(req.params.userId);
    res.json({
      configured: calendar.isConfigured(),
      connected: Boolean(conn),
      googleEmail: conn?.googleEmail ?? null,
      calendarId: conn?.calendarId ?? null,
      lastSyncedAt: conn?.lastSyncedAt ?? null,
    });
  });

  api.get('/users/:userId/calendar/auth-url', requireAuth, requireTenantAccess, (req, res) => {
    try {
      const authUrl = calendar.getAuthUrl(req.params.userId);
      return res.json({ authUrl });
    } catch (err) {
      return res.status(503).json({
        error: err instanceof Error ? err.message : 'Google Calendar OAuth not configured',
        code: 'GOOGLE_CALENDAR_NOT_CONFIGURED',
      });
    }
  });

  api.get('/calendar/google/callback', async (req, res) => {
    const code = String(req.query.code ?? '');
    const state = String(req.query.state ?? '');
    if (!code || !state) {
      return res.redirect(302, '/?calendar=error');
    }
    try {
      const userId = calendar.verifyOAuthState(state);
      await calendar.exchangeCode(code, userId);
      await calendar.syncTwoWay(userId).catch(() => undefined);
      return res.redirect(302, '/?calendar=connected');
    } catch (err) {
      console.error('[GoogleCalendar] OAuth callback failed:', err);
      return res.redirect(302, '/?calendar=error');
    }
  });

  api.post('/users/:userId/calendar/sync', requireAuth, requireTenantAccess, async (req, res) => {
    try {
      const result = await calendar.syncTwoWay(req.params.userId);
      return res.json({ sync: result });
    } catch (err) {
      return res.status(400).json({
        error: err instanceof Error ? err.message : 'Calendar sync failed',
      });
    }
  });

  api.delete('/users/:userId/calendar', requireAuth, requireTenantAccess, async (req, res) => {
    const disconnected = await store.deleteGoogleCalendarConnection(req.params.userId);
    return res.json({ disconnected });
  });

  return api;
}
