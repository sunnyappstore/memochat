import jwt from 'jsonwebtoken';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { ReminderSchedulerService } from '../reminders/scheduler.js';
import { decryptSecret, encryptSecret } from '../security/crypto.js';
import { GoogleCalendarConnection, Reminder, ReminderRecurrence } from '../types/index.js';

export interface TwoWaySyncResult {
  pushed: number;
  pulled: number;
  updated: number;
  syncedAt: string;
}

interface GoogleEventPayload {
  id?: string;
  summary?: string;
  description?: string;
  status?: string;
  start?: { dateTime?: string; date?: string; timeZone?: string };
  end?: { dateTime?: string; date?: string; timeZone?: string };
  recurrence?: string[];
}

function toRRule(recurrence: ReminderRecurrence): string[] | undefined {
  if (recurrence === 'daily') return ['RRULE:FREQ=DAILY'];
  if (recurrence === 'weekly') return ['RRULE:FREQ=WEEKLY'];
  if (recurrence === 'monthly') return ['RRULE:FREQ=MONTHLY'];
  return undefined;
}

export class GoogleCalendarService {
  private fetchFn: typeof fetch;

  constructor(
    private store: IMemoryStore,
    private scheduler: ReminderSchedulerService,
    fetchImpl: typeof fetch = fetch
  ) {
    this.fetchFn = fetchImpl;
  }

  isConfigured(): boolean {
    return Boolean(config.GOOGLE_CLIENT_ID && config.GOOGLE_CLIENT_SECRET);
  }

  getRedirectUri(): string {
    return (
      config.GOOGLE_REDIRECT_URI.trim() ||
      `${config.APP_BASE_URL.replace(/\/$/, '')}/api/calendar/google/callback`
    );
  }

  getAuthUrl(userId: string): string {
    if (!this.isConfigured()) {
      throw new Error(
        'Google Calendar OAuth is not configured. Set GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET in .env.'
      );
    }
    const state = jwt.sign({ sub: userId, purpose: 'gcal-oauth' }, config.JWT_SECRET, {
      expiresIn: '15m',
    });
    const params = new URLSearchParams({
      client_id: config.GOOGLE_CLIENT_ID,
      redirect_uri: this.getRedirectUri(),
      response_type: 'code',
      scope: 'https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/userinfo.email',
      access_type: 'offline',
      prompt: 'consent',
      state,
    });
    return `https://accounts.google.com/o/oauth2/v2/auth?${params.toString()}`;
  }

  verifyOAuthState(stateToken: string): string {
    const decoded = jwt.verify(stateToken, config.JWT_SECRET) as { sub?: string; purpose?: string };
    if (!decoded.sub || decoded.purpose !== 'gcal-oauth') {
      throw new Error('Invalid OAuth state token');
    }
    return decoded.sub;
  }

  async exchangeCode(code: string, userId: string): Promise<GoogleCalendarConnection> {
    const tokenRes = await this.fetchFn('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        code,
        client_id: config.GOOGLE_CLIENT_ID,
        client_secret: config.GOOGLE_CLIENT_SECRET,
        redirect_uri: this.getRedirectUri(),
        grant_type: 'authorization_code',
      }).toString(),
    });
    const tokenData = (await tokenRes.json()) as {
      access_token?: string;
      refresh_token?: string;
      expires_in?: number;
      error_description?: string;
    };
    if (!tokenRes.ok || !tokenData.access_token) {
      throw new Error(`Google OAuth exchange failed: ${tokenData.error_description ?? tokenRes.status}`);
    }

    let googleEmail = '';
    try {
      const infoRes = await this.fetchFn('https://www.googleapis.com/oauth2/v2/userinfo', {
        headers: { Authorization: `Bearer ${tokenData.access_token}` },
      });
      if (infoRes.ok) {
        const info = (await infoRes.json()) as { email?: string };
        googleEmail = info.email ?? '';
      }
    } catch {
      // non-fatal
    }

    const expiresAt = new Date(Date.now() + (tokenData.expires_in ?? 3600) * 1000).toISOString();
    return this.store.upsertGoogleCalendarConnection({
      userId,
      googleEmail,
      accessToken: encryptSecret(tokenData.access_token),
      refreshToken: tokenData.refresh_token ? encryptSecret(tokenData.refresh_token) : '',
      expiresAt,
      calendarId: 'primary',
      lastSyncedAt: null,
    });
  }

  private async getValidAccessToken(conn: GoogleCalendarConnection): Promise<string> {
    const plainAccess = decryptSecret(conn.accessToken);
    const plainRefresh = decryptSecret(conn.refreshToken);
    const expiresMs = Date.parse(conn.expiresAt);
    if (!Number.isNaN(expiresMs) && expiresMs > Date.now() + 60_000) {
      return plainAccess;
    }
    if (!plainRefresh || !this.isConfigured()) {
      return plainAccess;
    }
    const res = await this.fetchFn('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        client_id: config.GOOGLE_CLIENT_ID,
        client_secret: config.GOOGLE_CLIENT_SECRET,
        refresh_token: plainRefresh,
        grant_type: 'refresh_token',
      }).toString(),
    });
    const data = (await res.json()) as { access_token?: string; expires_in?: number };
    if (!res.ok || !data.access_token) {
      return plainAccess;
    }
    const nextExpires = new Date(Date.now() + (data.expires_in ?? 3600) * 1000).toISOString();
    await this.store.upsertGoogleCalendarConnection({
      ...conn,
      accessToken: encryptSecret(data.access_token),
      refreshToken: encryptSecret(plainRefresh),
      expiresAt: nextExpires,
    });
    return data.access_token;
  }

  async pushReminderToCalendar(reminder: Reminder): Promise<string | null> {
    const conn = await this.store.getGoogleCalendarConnection(reminder.userId);
    if (!conn) return null;

    const accessToken = await this.getValidAccessToken(conn);
    const startMs = Date.parse(reminder.dueAt);
    const endIso = new Date(startMs + 30 * 60_000).toISOString();

    const eventBody: GoogleEventPayload = {
      summary: reminder.title,
      description: [reminder.notes, 'Synced by MemoKernel'].filter(Boolean).join('\n\n'),
      start: { dateTime: new Date(startMs).toISOString(), timeZone: reminder.timezone || config.DEFAULT_TIMEZONE },
      end: { dateTime: endIso, timeZone: reminder.timezone || config.DEFAULT_TIMEZONE },
      ...(toRRule(reminder.recurrence) ? { recurrence: toRRule(reminder.recurrence) } : {}),
    };

    const calId = encodeURIComponent(conn.calendarId || 'primary');
    const url = reminder.googleEventId
      ? `https://www.googleapis.com/calendar/v3/calendars/${calId}/events/${encodeURIComponent(reminder.googleEventId)}`
      : `https://www.googleapis.com/calendar/v3/calendars/${calId}/events`;

    const res = await this.fetchFn(url, {
      method: reminder.googleEventId ? 'PATCH' : 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(eventBody),
    });

    if (!res.ok) {
      console.warn('[GoogleCalendar] pushReminder failed:', res.status, await res.text());
      return null;
    }

    const created = (await res.json()) as { id?: string };
    const eventId = created.id ?? reminder.googleEventId ?? null;
    if (eventId && eventId !== reminder.googleEventId) {
      await this.store.updateReminder(reminder.id, reminder.userId, { googleEventId: eventId });
    }
    return eventId;
  }

  async deleteCalendarEvent(userId: string, googleEventId: string): Promise<boolean> {
    const conn = await this.store.getGoogleCalendarConnection(userId);
    if (!conn || !googleEventId) return false;
    const accessToken = await this.getValidAccessToken(conn);
    const calId = encodeURIComponent(conn.calendarId || 'primary');
    const res = await this.fetchFn(
      `https://www.googleapis.com/calendar/v3/calendars/${calId}/events/${encodeURIComponent(googleEventId)}`,
      {
        method: 'DELETE',
        headers: { Authorization: `Bearer ${accessToken}` },
      }
    );
    return res.ok || res.status === 404 || res.status === 410;
  }

  async syncTwoWay(userId: string): Promise<TwoWaySyncResult> {
    const conn = await this.store.getGoogleCalendarConnection(userId);
    if (!conn) {
      throw new Error('Google Calendar is not connected for this user.');
    }

    let pushed = 0;
    let pulled = 0;
    let updated = 0;

    // 1. Push unsynced active MemoKernel reminders -> Google Calendar
    const activeReminders = await this.store.listReminders(userId, false);
    for (const rem of activeReminders) {
      if (!rem.googleEventId) {
        const eventId = await this.pushReminderToCalendar(rem);
        if (eventId) pushed++;
      }
    }

    // 2. Pull upcoming Google Calendar events (next 14 days) -> MemoKernel reminders
    const accessToken = await this.getValidAccessToken(conn);
    const now = new Date();
    const timeMin = now.toISOString();
    const timeMax = new Date(now.getTime() + 14 * 86_400_000).toISOString();
    const calId = encodeURIComponent(conn.calendarId || 'primary');

    const listUrl = `https://www.googleapis.com/calendar/v3/calendars/${calId}/events?singleEvents=true&orderBy=startTime&timeMin=${encodeURIComponent(timeMin)}&timeMax=${encodeURIComponent(timeMax)}&maxResults=50`;
    const listRes = await this.fetchFn(listUrl, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    if (!listRes.ok) {
      throw new Error(`Google Calendar pull failed (HTTP ${listRes.status})`);
    }

    const listData = (await listRes.json()) as { items?: GoogleEventPayload[] };
    const links = await this.store.listChannelLinks(userId);
    const preferredChannel = links[0]?.platform ?? 'web';
    const preferredTarget = links[0]?.externalId ?? null;

    for (const ev of listData.items ?? []) {
      if (!ev.id || ev.status === 'cancelled') continue;
      const startStr = ev.start?.dateTime ?? (ev.start?.date ? `${ev.start.date}T09:00:00.000Z` : null);
      if (!startStr || Number.isNaN(Date.parse(startStr))) continue;

      const title = (ev.summary || 'Calendar Event').trim();
      const dueAt = new Date(startStr).toISOString();
      const existing = await this.store.getReminderByGoogleEventId(userId, ev.id);

      if (!existing) {
        await this.scheduler.createAndSchedule({
          userId,
          title,
          notes: (ev.description ?? '').slice(0, 350),
          dueAt,
          timezone: ev.start?.timeZone || config.DEFAULT_TIMEZONE,
          recurrence: 'none',
          channel: preferredChannel,
          channelTarget: preferredTarget,
          googleEventId: ev.id,
        });
        pulled++;
      } else if (existing.title !== title || existing.dueAt !== dueAt) {
        await this.store.updateReminder(existing.id, userId, { title, dueAt });
        updated++;
      }
    }

    const syncedAt = new Date().toISOString();
    await this.store.upsertGoogleCalendarConnection({
      ...conn,
      lastSyncedAt: syncedAt,
    });

    return { pushed, pulled, updated, syncedAt };
  }
}
