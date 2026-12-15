import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { IMemoryStore } from '../db/store.js';
import { assertSafeExternalUrl } from '../security/crypto.js';
import { IEmbeddingProvider } from './embeddings.js';
import { LLMRouter } from './router.js';
import { LLMProviderMode, UserMemory } from '../types/index.js';

export interface IngestedUrlResult {
  url: string;
  sourceType: 'youtube' | 'webpage';
  title: string;
  summary: string;
  memory: Omit<UserMemory, 'embedding'>;
}

export function extractYouTubeVideoId(rawUrl: string): string | null {
  try {
    const u = new URL(rawUrl);
    const host = u.hostname.replace(/^www\./, '').toLowerCase();
    if (host === 'youtu.be') {
      return u.pathname.slice(1).split('/')[0] || null;
    }
    if (host === 'youtube.com' || host === 'm.youtube.com') {
      if (u.pathname === '/watch') return u.searchParams.get('v');
      if (u.pathname.startsWith('/shorts/')) return u.pathname.split('/')[2] || null;
      if (u.pathname.startsWith('/embed/')) return u.pathname.split('/')[2] || null;
    }
  } catch {
    return null;
  }
  return null;
}

export function stripHtmlToText(html: string): { title: string; text: string } {
  const titleMatch = html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
  const title = (titleMatch?.[1] ?? '').replace(/\s+/g, ' ').trim();
  const cleaned = html
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<noscript[\s\S]*?<\/noscript>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/\s+/g, ' ')
    .trim();
  return { title, text: cleaned };
}

export class UrlIngestionService {
  constructor(
    private store: IMemoryStore,
    private embedder: IEmbeddingProvider,
    private router: LLMRouter,
    private cache?: SemanticMemoryCache
  ) {}

  private async safeFetch(rawUrl: string, timeoutMs = 10_000, maxRedirects = 3): Promise<Response> {
    let currentUrl = rawUrl;
    for (let hop = 0; hop <= maxRedirects; hop++) {
      await assertSafeExternalUrl(currentUrl);
      const res = await fetch(currentUrl, {
        headers: { 'User-Agent': 'MemoKernelBot/2.1 (+https://memokernel.app)' },
        redirect: 'manual',
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (res.status >= 300 && res.status < 400) {
        const location = res.headers.get('location');
        if (!location) return res;
        currentUrl = new URL(location, currentUrl).toString();
        continue;
      }
      return res;
    }
    throw new Error('Too many redirects while fetching URL');
  }

  async ingestUrl(params: {
    userId: string;
    url: string;
    note?: string;
    provider?: LLMProviderMode;
    rawContentOverride?: string; // optional override for deterministic tests
  }): Promise<IngestedUrlResult> {
    const { userId, url, note = '', provider = 'gemini', rawContentOverride } = params;
    if (!rawContentOverride) {
      await assertSafeExternalUrl(url);
    }
    const ytId = extractYouTubeVideoId(url);
    const sourceType: 'youtube' | 'webpage' = ytId ? 'youtube' : 'webpage';

    let title = url;
    let bodyText = rawContentOverride ?? '';

    if (!rawContentOverride) {
      if (sourceType === 'youtube') {
        const oembedUrl = `https://www.youtube.com/oembed?url=${encodeURIComponent(url)}&format=json`;
        try {
          const res = await fetch(oembedUrl, { signal: AbortSignal.timeout(8_000) });
          if (res.ok) {
            const data = (await res.json()) as { title?: string; author_name?: string };
            title = data.title ? `${data.title}${data.author_name ? ` — ${data.author_name}` : ''}` : url;
            bodyText = `YouTube Video: ${title}\nURL: ${url}`;
          }
        } catch {
          // fallback to direct page fetch below
        }
      }

      if (!bodyText) {
        const res = await this.safeFetch(url, 10_000);
        if (!res.ok) {
          throw new Error(`Failed to fetch URL (HTTP ${res.status})`);
        }
        const html = await res.text();
        const parsed = stripHtmlToText(html);
        title = parsed.title || title;
        bodyText = parsed.text.slice(0, 8000);
      }
    }

    let summary = `${title}${note ? ` (${note})` : ''}: ${bodyText.slice(0, 220)}`;
    if (this.router.getStatus().geminiConfigured || provider === 'self-hosted') {
      try {
        const llmRes = await this.router.generate({
          provider,
          temperature: 0.2,
          messages: [
            {
              role: 'system',
              content:
                'Summarize this saved web page or YouTube video into a concise, searchable 2-3 sentence knowledge note (max 260 chars) capturing key facts, topic, and takeaways.',
            },
            {
              role: 'user',
              content: `URL: ${url}\nTitle: ${title}\nUser Note: ${note || 'None'}\nContent:\n${bodyText.slice(0, 6000)}`,
            },
          ],
        });
        if (llmRes.text.trim()) {
          summary = llmRes.text.trim().slice(0, 280);
        }
      } catch {
        // graceful extractive fallback
      }
    }

    const memoryContent = `[${sourceType === 'youtube' ? 'YouTube' : 'Web'}] ${title} — ${summary} (${url})`.slice(
      0,
      300
    );
    const embedding = await this.embedder.embed(memoryContent);
    const created = await this.store.createMemory({
      userId,
      category: 'fact',
      memoryType: 'semantic',
      content: memoryContent,
      embedding,
      importance: 0.85,
    });

    await this.store.addAuditLog({
      userId,
      memoryId: created.id,
      action: 'INSERT',
      details: { source: 'url_ingestion', sourceType, url, title },
    });

    if (this.cache) {
      await this.cache.invalidateUser(userId);
    }

    const { embedding: _e, ...publicMem } = created;
    return {
      url,
      sourceType,
      title,
      summary,
      memory: publicMem,
    };
  }
}
