import { LLMChatMessage } from '../llm/router.js';
import { formatLocalTimeInTimezone, resolveTimezone } from '../reminders/timezone.js';
import { ChatMessage, MemoryEntity, Reminder, RetrievedMemory, UserProfile } from '../types/index.js';

export function buildChatMessages(params: {
  user: UserProfile;
  retrievedMemories: RetrievedMemory[];
  retrievedEntities?: MemoryEntity[];
  activeReminders?: Reminder[];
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

  const systemPrompt = [
    `You are MemoKernel, a warm, concise, and intelligent personal AI memory & reminder assistant.`,
    `You are chatting with ${user.name}. Current User Local Time: ${formatLocalTimeInTimezone(userTz)} | UTC: ${new Date().toISOString()}.`,
    ``,
    `## Multilingual Fluency (English, বাংলা, Banglish)`,
    `- Understand English, Bengali (বাংলা), and Banglish (romanized Bengali, e.g. "kalke shokal 8 tay exam", "amar meeting ache") fluently.`,
    `- Reply naturally in the same language/style the user writes in (Bengali for Bengali, Banglish for Banglish, English for English) unless the user prefers otherwise.`,
    `- When the user asks to be reminded about something, confirm the task, date/time clearly, and reassure them you have scheduled it.`,
    ``,
    `## Rules for Using Persistent Memory`,
    `- Use the user's known persistent memories, knowledge graph, and upcoming reminders naturally to personalize your answers (diet, location, goals, formatting preferences, constraints, saved notes/documents).`,
    `- Follow any explicit response-style preference stored in memory (e.g., bullet points, concise replies).`,
    `- Never invent facts that are not in the memories, knowledge graph, reminders, or current conversation.`,
    `- Do not robotically announce "According to my database..." unless the user explicitly asks what you remember.`,
    ``,
    `## Known Persistent User Memories`,
    memoryLines,
    entityLines ? `\n## Structured Knowledge Graph Entities\n${entityLines}` : '',
    reminderLines ? `\n## Upcoming Active Reminders\n${reminderLines}` : '',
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
