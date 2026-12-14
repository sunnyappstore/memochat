import { Router } from 'express';
import { z } from 'zod';
import { IMemoryStore } from '../db/store.js';
import { LLMProviderError } from '../llm/router.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { StudyQuizService } from '../quiz/generator.js';

const GenerateQuizSchema = z.object({
  topic: z.string().max(120).optional().default(''),
  count: z.number().int().min(1).max(10).optional().default(5),
  provider: z.enum(['gemini', 'self-hosted']).optional().default('gemini'),
});

const SubmitQuizSchema = z.object({
  answers: z.array(z.number().int().min(-1).max(5)),
});

export function createQuizRouter(deps: { store: IMemoryStore; quizService: StudyQuizService }) {
  const api = Router();
  const { store, quizService } = deps;

  api.get('/users/:userId/quizzes', requireAuth, requireTenantAccess, async (req, res) => {
    const quizzes = await store.listQuizzes(req.params.userId, 20);
    res.json({ quizzes });
  });

  api.post('/users/:userId/quizzes/generate', requireAuth, requireTenantAccess, async (req, res) => {
    const parsed = GenerateQuizSchema.safeParse(req.body ?? {});
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid quiz request', details: parsed.error.flatten() });
    }
    try {
      const quiz = await quizService.generateQuiz({
        userId: req.params.userId,
        topic: parsed.data.topic,
        count: parsed.data.count,
        provider: parsed.data.provider,
      });
      return res.status(201).json({ quiz });
    } catch (err) {
      if (err instanceof LLMProviderError) {
        return res.status(err.statusCode).json({ error: err.message, code: err.code });
      }
      return res.status(400).json({
        error: err instanceof Error ? err.message : 'Quiz generation failed',
      });
    }
  });

  api.post(
    '/users/:userId/quizzes/:quizId/submit',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      const parsed = SubmitQuizSchema.safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({ error: 'Invalid answers array' });
      }
      try {
        const result = await quizService.submitQuiz({
          userId: req.params.userId,
          quizId: req.params.quizId,
          answers: parsed.data.answers,
        });
        return res.json(result);
      } catch (err) {
        return res.status(404).json({
          error: err instanceof Error ? err.message : 'Quiz submission failed',
        });
      }
    }
  );

  return api;
}
