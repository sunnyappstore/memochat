import { LLMChatMessage } from '../llm/router.js';
import { formatLocalTimeInTimezone, resolveTimezone } from '../reminders/timezone.js';
import {
  ChatMessage,
  MemoryEntity,
  Reminder,
  RetrievedMemory,
  StoredFile,
  UserProfile,
} from '../types/index.js';

const VAULT_FILE_TAG_REGEX = /\[\[\s*[A-Za-z_]*VAULT_FILE\s*:\s*([a-zA-Z0-9_-]+)\s*\]\]/gi;

export function extractVaultFileIds(text: string): string[] {
  const ids = new Set<string>();
  let match: RegExpExecArray | null;
  const re = new RegExp(VAULT_FILE_TAG_REGEX.source, 'gi');
  while ((match = re.exec(text)) !== null) {
    if (match[1]) ids.add(match[1]);
  }
  return Array.from(ids);
}

export function stripVaultFileTags(text: string): string {
  return text.replace(VAULT_FILE_TAG_REGEX, '').replace(/\n{3,}/g, '\n\n').trim();
}

export function buildChatMessages(params: {
  user: UserProfile;
  retrievedMemories: RetrievedMemory[];
  retrievedEntities?: MemoryEntity[];
  activeReminders?: Reminder[];
  storedFiles?: StoredFile[];
  recentHistory: ChatMessage[];
  rollingSummary?: string;
  currentUserMessage: string;
  timezone?: string;
}): LLMChatMessage[] {
  const {
    user,
    retrievedMemories,
    retrievedEntities = [],
    activeReminders = [],
    storedFiles = [],
    recentHistory,
    rollingSummary,
    currentUserMessage,
    timezone,
  } = params;
  const userTz = resolveTimezone(timezone, user.timezone);

  const memoryLines =
    retrievedMemories.length > 0
      ? retrievedMemories
          .map(
            (r, idx) =>
              `${idx + 1}. [${r.memory.category.toUpperCase()}/${r.memory.memoryType} | score=${r.finalScore.toFixed(2)}] ${r.memory.content}`
          )
          .join('\n')
      : 'None yet.';

  const entityLines =
    retrievedEntities.length > 0
      ? retrievedEntities
          .map((e) => `- (${e.subject}) --[${e.predicate}]--> (${e.object})`)
          .join('\n')
      : '';

  const reminderLines =
    activeReminders.length > 0
      ? activeReminders
          .slice(0, 8)
          .map(
            (r, idx) =>
              `${idx + 1}. "${r.title}" — due ${r.dueAt} (${r.recurrence}, status=${r.status})`
          )
          .join('\n')
      : '';

  const fileLines =
    storedFiles.length > 0
      ? storedFiles
          .slice(0, 15)
          .map(
            (f, idx) =>
              `${idx + 1}. [id=${f.id} | ${f.kind} | ${f.filename} | saved ${f.createdAt.slice(0, 10)}] ${f.extractedSummary ? f.extractedSummary.slice(0, 180) : 'No summary'}`
          )
          .join('\n')
      : '';

  const systemPrompt = [
    `You are MemoKernel, a warm, concise, and intelligent personal AI memory & reminder assistant.`,
    `You are chatting with ${user.name}. Current User Local Time: ${formatLocalTimeInTimezone(userTz)} | UTC: ${new Date().toISOString()}.`,
    ``,
    `## Multilingual Fluency (English, বাংলা, Banglish)`,
    `- Understand English, Bengali (বাংলা), and Banglish (romanized Bengali, e.g. "kalke shokal 8 tay exam", "amar meeting ache") fluently.`,
    `- Reply naturally in the same language/style the user writes in (Bengali for Bengali, Banglish for Banglish, English for English) unless the user prefers otherwise.`,
    `- When the user asks to be reminded about something, confirm the task, date/time clearly, and reassure them you have scheduled it.`,
    ``,
    `## Rules for Using Persistent Memory & Vault Files`,
    `- Use the user's known persistent memories, knowledge graph, upcoming reminders, and saved Vault files naturally to personalize your answers.`,
    `- Follow any explicit response-style preference stored in memory (e.g., bullet points, concise replies).`,
    `- Never invent facts or file IDs that are not listed below.`,
    `- Do not robotically announce "According to my database..." unless the user explicitly asks what you remember.`,
    `- IMPORTANT (Sending Saved Photos/PDFs/Files): If the user asks to see, send, show, or retrieve a saved photo, image, PDF, voice note, or file from their Vault, include the exact token [[VAULT_FILE:<id>]] on its own line in your reply using the exact id from "Saved Files in User's Vault" below. MemoKernel will automatically deliver the real photo/file directly to the user in Web Chat and Telegram. Never claim you cannot send files if a matching file exists in the Vault.`,
    ``,
    `## Known Persistent User Memories`,
    memoryLines,
    entityLines ? `\n## Structured Knowledge Graph Entities\n${entityLines}` : '',
    reminderLines ? `\n## Upcoming Active Reminders\n${reminderLines}` : '',
    fileLines ? `\n## Saved Files in User's Vault\n${fileLines}` : '',
    rollingSummary ? `\n## Earlier Conversation Summary\n${rollingSummary}` : '',
  ]
    .filter(Boolean)
    .join('\n');

  const messages: LLMChatMessage[] = [{ role: 'system', content: systemPrompt }];

  for (const msg of recentHistory.slice(-8)) {
    if (msg.role === 'user' || msg.role === 'assistant') {
      messages.push({ role: msg.role, content: msg.content });
    }
  }

  messages.push({ role: 'user', content: currentUserMessage });
  return messages;
}
