import { Router } from 'express';
import { z } from 'zod';
import { IMemoryStore } from '../db/store.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { FinanceTransaction } from '../types/index.js';

const CreateTransactionSchema = z.object({
  type: z.enum(['expense', 'income', 'lent', 'borrowed']),
  amount: z.number().positive(),
  currency: z.string().min(2).max(10).optional().default('BDT'),
  category: z.string().max(40).optional().default('other'),
  counterparty: z.string().max(80).optional().default(''),
  note: z.string().max(240).optional().default(''),
  occurredAt: z.string().optional(),
});

export interface FinanceSummary {
  currency: string;
  totalExpense: number;
  totalIncome: number;
  netBalance: number;
  totalLent: number;
  totalBorrowed: number;
  byCategory: Record<string, number>;
  count: number;
}

export function computeFinanceSummary(transactions: FinanceTransaction[]): FinanceSummary {
  let totalExpense = 0;
  let totalIncome = 0;
  let totalLent = 0;
  let totalBorrowed = 0;
  const byCategory: Record<string, number> = {};
  const currency = transactions[0]?.currency ?? 'BDT';

  for (const tx of transactions) {
    if (tx.type === 'expense') {
      totalExpense += tx.amount;
      byCategory[tx.category] = (byCategory[tx.category] ?? 0) + tx.amount;
    } else if (tx.type === 'income') {
      totalIncome += tx.amount;
    } else if (tx.type === 'lent') {
      totalLent += tx.amount;
    } else if (tx.type === 'borrowed') {
      totalBorrowed += tx.amount;
    }
  }

  return {
    currency,
    totalExpense: Number(totalExpense.toFixed(2)),
    totalIncome: Number(totalIncome.toFixed(2)),
    netBalance: Number((totalIncome - totalExpense).toFixed(2)),
    totalLent: Number(totalLent.toFixed(2)),
    totalBorrowed: Number(totalBorrowed.toFixed(2)),
    byCategory,
    count: transactions.length,
  };
}

export function createFinanceRouter(deps: { store: IMemoryStore }) {
  const api = Router();
  const { store } = deps;

  api.get('/users/:userId/finance', requireAuth, requireTenantAccess, async (req, res) => {
    const transactions = await store.listTransactions(req.params.userId, 200);
    const summary = computeFinanceSummary(transactions);
    res.json({ summary, transactions });
  });

  api.post('/users/:userId/finance', requireAuth, requireTenantAccess, async (req, res) => {
    const parsed = CreateTransactionSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid transaction payload', details: parsed.error.flatten() });
    }
    const transaction = await store.createTransaction({
      userId: req.params.userId,
      ...parsed.data,
    });
    return res.status(201).json({ transaction });
  });

  api.delete(
    '/users/:userId/finance/:transactionId',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      const deleted = await store.deleteTransaction(req.params.transactionId, req.params.userId);
      if (!deleted) return res.status(404).json({ error: 'Transaction not found' });
      return res.json({ deleted: true, transactionId: req.params.transactionId });
    }
  );

  return api;
}
