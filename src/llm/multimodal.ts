import { GoogleGenAI } from '@google/genai';
import { config } from '../config.js';
import { LLMProviderError } from './router.js';
import { MediaAttachment } from '../types/index.js';

export interface ProcessedAttachment {
  kind: 'audio' | 'image' | 'pdf';
  mimeType: string;
  filename?: string;
  extractedText: string;
}

const AUDIO_PROMPT = `Transcribe this voice note accurately.
The speaker may speak in English, Bengali (বাংলা), or Banglish (mixed Bengali and English).
Preserve exact dates, times, numbers, names, and reminder requests.
Return ONLY the clean transcript text without extra commentary.`;

const DOCUMENT_PROMPT = `Extract all useful information from this image or PDF document (e.g., prescription, bill, receipt, NID/ID card, handwritten note, screenshot, schedule).
Support English, Bengali (বাংলা), and Banglish text.
Provide a concise structured summary including key dates, amounts, names, medicines, numbers, and actionable items so it can be searched and remembered later.`;

export function inferAttachmentKind(mimeType: string): 'audio' | 'image' | 'pdf' {
  const lower = mimeType.toLowerCase();
  if (lower.startsWith('audio/')) return 'audio';
  if (lower === 'application/pdf') return 'pdf';
  return 'image';
}

export class MultimodalProcessor {
  private gemini: GoogleGenAI | null;

  constructor(apiKey = config.GEMINI_API_KEY) {
    this.gemini = apiKey ? new GoogleGenAI({ apiKey }) : null;
  }

  isConfigured(): boolean {
    return Boolean(this.gemini);
  }

  async processAttachment(attachment: MediaAttachment): Promise<ProcessedAttachment> {
    if (!this.gemini) {
      throw new LLMProviderError(
        'GEMINI_API_KEY is required for voice transcription, image OCR, and PDF parsing.',
        503,
        'MULTIMODAL_NOT_CONFIGURED'
      );
    }

    const prompt = attachment.kind === 'audio' ? AUDIO_PROMPT : DOCUMENT_PROMPT;
    const response = await this.gemini.models.generateContent({
      model: config.GEMINI_CHAT_MODEL,
      contents: [
        {
          role: 'user',
          parts: [
            { text: prompt },
            {
              inlineData: {
                mimeType: attachment.mimeType,
                data: attachment.dataBase64,
              },
            },
          ],
        },
      ],
      config: {
        temperature: 0.1,
      },
    });

    return {
      kind: attachment.kind,
      mimeType: attachment.mimeType,
      filename: attachment.filename,
      extractedText: (response.text ?? '').trim(),
    };
  }

  async processMany(attachments: MediaAttachment[]): Promise<ProcessedAttachment[]> {
    const results: ProcessedAttachment[] = [];
    for (const att of attachments) {
      results.push(await this.processAttachment(att));
    }
    return results;
  }
}

export function mergeMessageWithAttachments(
  userText: string,
  processed: ProcessedAttachment[]
): string {
  if (processed.length === 0) return userText;
  const sections: string[] = [];
  if (userText.trim()) {
    sections.push(userText.trim());
  }
  for (const item of processed) {
    const label =
      item.kind === 'audio'
        ? '[Voice Note Transcript]'
        : item.kind === 'pdf'
          ? `[PDF Document${item.filename ? `: ${item.filename}` : ''}]`
          : `[Image/Photo${item.filename ? `: ${item.filename}` : ''}]`;
    sections.push(`${label}\n${item.extractedText}`);
  }
  return sections.join('\n\n');
}
