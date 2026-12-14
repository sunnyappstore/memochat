import { z } from 'zod';
import { IMemoryStore } from '../db/store.js';
import { LLMRouter } from '../llm/router.js';
import { MemoryRetrievalService } from '../memory/retrieval.js';
import { LLMProviderMode, QuizQuestion, StudyQuiz } from '../types/index.js';

const QuizQuestionSchema = z.object({
  question: z.string().min(5),
  options: z.array(z.string().min(1)).min(2).max(5),
  correctIndex: z.number().int().min(0),
  explanation: z.string().default(''),
});

const QuizResponseSchema = z.object({
  topic: z.string().min(2).max(120),
  questions: z.array(QuizQuestionSchema).min(1).max(10),
});

const GEMINI_QUIZ_SCHEMA = {
  type: 'OBJECT',
  properties: {
    topic: { type: 'STRING' },
    questions: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          question: { type: 'STRING' },
          options: { type: 'ARRAY', items: { type: 'STRING' } },
          correctIndex: { type: 'INTEGER' },
          explanation: { type: 'STRING' },
        },
        required: ['question', 'options', 'correctIndex', 'explanation'],
      },
    },
  },
  required: ['topic', 'questions'],
};

export interface QuizSubmissionResult {
  quiz: StudyQuiz;
  score: number;
  totalQuestions: number;
  percentage: number;
  breakdown: Array<{
    questionIndex: number;
    selectedIndex: number;
    correctIndex: number;
    isCorrect: boolean;
    explanation: string;
  }>;
}

export class StudyQuizService {
  constructor(
    private store: IMemoryStore,
    private retrieval: MemoryRetrievalService,
    private router: LLMRouter
  ) {}

  async generateQuiz(params: {
    userId: string;
    topic?: string;
    count?: number;
    provider?: LLMProviderMode;
  }): Promise<StudyQuiz> {
    const { userId, topic = '', count = 5, provider = 'gemini' } = params;
    const clampedCount = Math.max(1, Math.min(10, count));

    let sourceSnippets: string[] = [];
    if (topic.trim()) {
      const retrieved = await this.retrieval.retrieve(userId, topic.trim(), { topK: 10, minSimilarity: 0.05 });
      sourceSnippets = retrieved.map((r) => r.memory.content);
    }

    if (sourceSnippets.length < 3) {
      const allActive = await this.store.listMemories(userId, false);
      const files = await this.store.listStoredFiles(userId);
      const extra = [
        ...allActive.slice(0, 12).map((m) => m.content),
        ...files
          .filter((f) => f.extractedSummary)
          .slice(0, 5)
          .map((f) => `[File: ${f.filename}] ${f.extractedSummary}`),
      ];
      sourceSnippets = Array.from(new Set([...sourceSnippets, ...extra])).slice(0, 15);
    }

    if (sourceSnippets.length === 0) {
      throw new Error(
        'No saved memories, notes, or files found to generate a study quiz. Save some notes or ingest a URL/PDF first.'
      );
    }

    const llmRes = await this.router.generate({
      provider,
      jsonMode: true,
      responseSchema: GEMINI_QUIZ_SCHEMA,
      temperature: 0.3,
      messages: [
        {
          role: 'system',
          content: `You are an expert AI Study Tutor. Generate exactly ${clampedCount} engaging multiple-choice practice questions (4 options each) strictly grounded in the user's saved study notes, memories, and documents. Match the language of the notes (English or Bengali). Return STRICT JSON matching the schema.`,
        },
        {
          role: 'user',
          content: `Focus Topic: ${topic.trim() || 'General Review of Saved Notes'}\n\nSaved Study Notes & Memories:\n${sourceSnippets.map((s, i) => `${i + 1}. ${s}`).join('\n')}`,
        },
      ],
    });

    const cleaned = llmRes.text
      .trim()
      .replace(/^```json\s*/i, '')
      .replace(/```$/i, '')
      .trim();

    const parsed = QuizResponseSchema.safeParse(JSON.parse(cleaned));
    if (!parsed.success) {
      throw new Error(`Quiz generation schema validation failed: ${parsed.error.message}`);
    }

    const questions: QuizQuestion[] = parsed.data.questions.map((q) => ({
      question: q.question,
      options: q.options,
      correctIndex: Math.min(q.correctIndex, q.options.length - 1),
      explanation: q.explanation,
    }));

    return this.store.createQuiz({
      userId,
      topic: topic.trim() || parsed.data.topic,
      questions,
    });
  }

  async submitQuiz(params: {
    userId: string;
    quizId: string;
    answers: number[];
  }): Promise<QuizSubmissionResult> {
    const { userId, quizId, answers } = params;
    const quiz = await this.store.getQuiz(quizId, userId);
    if (!quiz) {
      throw new Error('Quiz not found');
    }

    let score = 0;
    const breakdown = quiz.questions.map((q, idx) => {
      const selectedIndex = typeof answers[idx] === 'number' ? answers[idx] : -1;
      const isCorrect = selectedIndex === q.correctIndex;
      if (isCorrect) score++;
      return {
        questionIndex: idx,
        selectedIndex,
        correctIndex: q.correctIndex,
        isCorrect,
        explanation: q.explanation,
      };
    });

    const updated = (await this.store.recordQuizScore(quiz.id, userId, score)) ?? quiz;
    const percentage =
      quiz.questions.length > 0 ? Math.round((score / quiz.questions.length) * 100) : 0;

    return {
      quiz: updated,
      score,
      totalQuestions: quiz.questions.length,
      percentage,
      breakdown,
    };
  }
}
