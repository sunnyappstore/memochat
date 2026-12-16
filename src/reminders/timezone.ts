import { config } from '../config.js';

export function isValidTimezone(tz: string | undefined | null): tz is string {
  if (!tz || typeof tz !== 'string') return false;
  const trimmed = tz.trim();
  if (!trimmed || trimmed.length > 64) return false;
  try {
    Intl.DateTimeFormat('en-US', { timeZone: trimmed });
    return true;
  } catch {
    return false;
  }
}

export function resolveTimezone(...candidates: Array<string | undefined | null>): string {
  for (const c of candidates) {
    if (isValidTimezone(c)) return c.trim();
  }
  return isValidTimezone(config.DEFAULT_TIMEZONE) ? config.DEFAULT_TIMEZONE : 'UTC';
}

/**
 * Formats the given Date in the user's IANA timezone with explicit offset,
 * e.g. "2026-12-16 10:35:00 (Asia/Dhaka, GMT+6)".
 */
export function formatLocalTimeInTimezone(timezone: string, date = new Date()): string {
  const tz = resolveTimezone(timezone);
  const localStr = new Intl.DateTimeFormat('sv-SE', {
    timeZone: tz,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hour12: false,
  }).format(date);

  const offsetPart =
    new Intl.DateTimeFormat('en-US', {
      timeZone: tz,
      timeZoneName: 'shortOffset',
    })
      .formatToParts(date)
      .find((p) => p.type === 'timeZoneName')?.value ?? 'UTC';

  return `${localStr} (${tz}, ${offsetPart})`;
}
