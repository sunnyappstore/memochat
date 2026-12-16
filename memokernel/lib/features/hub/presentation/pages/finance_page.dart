import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/hub_bloc.dart';

class FinancePage extends StatelessWidget {
  final String userId;

  const FinancePage({super.key, required this.userId});

  static const _categories = ['food', 'transport', 'bills', 'shopping', 'health', 'salary', 'other'];

  void _showAddTransactionSheet(BuildContext context, String defaultCurrency) {
    final formKey = GlobalKey<FormState>();
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String type = 'expense';
    String category = 'food';
    String currency = defaultCurrency.isNotEmpty ? defaultCurrency : 'USD';

    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppSheetContainer(
          icon: Icons.account_balance_wallet_outlined,
          iconColor: AppColors.goldPrimary,
          title: ctx.l10n('sheet_fin_title'),
          subtitle: ctx.l10n('sheet_fin_sub'),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    AppSheetPillChip(
                      label: ctx.l10n('finance_expense'),
                      icon: Icons.arrow_upward_rounded,
                      selected: type == 'expense',
                      accent: AppColors.danger,
                      onTap: () => setModalState(() => type = 'expense'),
                    ),
                    AppSheetPillChip(
                      label: ctx.l10n('finance_income'),
                      icon: Icons.arrow_downward_rounded,
                      selected: type == 'income',
                      accent: AppColors.emeraldPrimary,
                      onTap: () => setModalState(() => type = 'income'),
                    ),
                    AppSheetPillChip(
                      label: ctx.l10n('sheet_fin_lent'),
                      selected: type == 'lent',
                      accent: AppColors.goldPrimary,
                      onTap: () => setModalState(() => type = 'lent'),
                    ),
                    AppSheetPillChip(
                      label: ctx.l10n('sheet_fin_borrowed'),
                      selected: type == 'borrowed',
                      accent: AppColors.info,
                      onTap: () => setModalState(() => type = 'borrowed'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: amountCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: ctx.l10n('sheet_fin_amount'),
                          hintText: '0.00',
                          prefixIcon: const Icon(Icons.attach_money_rounded, size: 20),
                        ),
                        validator: (v) {
                          final parsed = double.tryParse((v ?? '').trim());
                          if (parsed == null || parsed <= 0) {
                            return 'Enter valid amount';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: currency,
                        decoration: InputDecoration(labelText: ctx.l10n('sheet_fin_currency')),
                        items: const [
                          DropdownMenuItem(value: 'USD', child: Text('USD')),
                          DropdownMenuItem(value: 'BDT', child: Text('BDT')),
                          DropdownMenuItem(value: 'EUR', child: Text('EUR')),
                          DropdownMenuItem(value: 'GBP', child: Text('GBP')),
                          DropdownMenuItem(value: 'INR', child: Text('INR')),
                        ],
                        onChanged: (v) => setModalState(() => currency = v ?? 'USD'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  ctx.l10n('sheet_category'),
                  style: Theme.of(ctx).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _categories.map((cat) {
                    return AppSheetPillChip(
                      label: cat[0].toUpperCase() + cat.substring(1),
                      selected: category == cat,
                      onTap: () => setModalState(() => category = cat),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: noteCtrl,
                  decoration: InputDecoration(
                    labelText: ctx.l10n('sheet_fin_note'),
                    hintText: 'e.g. Team lunch or Client invoice',
                    prefixIcon: const Icon(Icons.notes_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: 20),
                AppSheetPrimaryButton(
                  label: ctx.l10n('sheet_fin_save'),
                  icon: Icons.check_rounded,
                  onPressed: () {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    final amount = double.parse(amountCtrl.text.trim());
                    context.read<HubBloc>().add(
                          HubTransactionCreateRequested(
                            userId: userId,
                            type: type,
                            amount: amount,
                            currency: currency,
                            category: category,
                            note: noteCtrl.text.trim(),
                          ),
                        );
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n('finance_title')),
      ),
      floatingActionButton: BlocBuilder<HubBloc, HubState>(
        builder: (context, state) => FloatingActionButton.extended(
          heroTag: 'finance_add_fab',
          onPressed: () => _showAddTransactionSheet(context, state.overview.finance.currency),
          backgroundColor: AppColors.emeraldPrimary,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: Text(context.l10n('finance_log'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      ),
      body: BlocBuilder<HubBloc, HubState>(
        builder: (context, state) {
          final fin = state.overview.finance;
          final txs = state.overview.transactions;

          return ResponsiveContent(
            maxWidth: 920,
            child: Column(
              children: [
              // Summary Banner
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: _FinStatBox(
                        label: context.l10n('finance_income'),
                        value: '${fin.currency} ${fin.totalIncome.toStringAsFixed(0)}',
                        color: AppColors.emeraldText(isDark),
                        isDark: isDark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FinStatBox(
                        label: context.l10n('finance_expense'),
                        value: '${fin.currency} ${fin.totalExpense.toStringAsFixed(0)}',
                        color: AppColors.dangerText(isDark),
                        isDark: isDark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FinStatBox(
                        label: context.l10n('finance_balance'),
                        value: '${fin.currency} ${fin.netBalance.toStringAsFixed(0)}',
                        color: AppColors.goldText(isDark),
                        isDark: isDark,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: txs.isEmpty
                    ? AppEmptyView(
                        icon: Icons.account_balance_wallet_outlined,
                        title: 'No Transactions Logged',
                        subtitle:
                            'Tap + Log Entry or simply tell MemoKernel in chat (e.g. "Spent \$15 on lunch").',
                        actionLabel: 'Log First Entry',
                        onAction: () => _showAddTransactionSheet(context, fin.currency),
                      )
                    : RefreshIndicator(
                        onRefresh: () async =>
                            context.read<HubBloc>().add(HubLoadRequested(userId)),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                          itemCount: txs.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final tx = txs[idx];
                            final isIncome = tx.type == 'income';
                            final accent = isIncome
                                ? AppColors.emeraldText(isDark)
                                : tx.type == 'expense'
                                    ? AppColors.dangerText(isDark)
                                    : AppColors.goldText(isDark);

                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: border),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(9),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.13),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(
                                      isIncome
                                          ? Icons.arrow_downward_rounded
                                          : Icons.arrow_upward_rounded,
                                      size: 18,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tx.note.isNotEmpty
                                              ? tx.note
                                              : tx.category[0].toUpperCase() +
                                                  tx.category.substring(1),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          '${tx.category.toUpperCase()} · ${DateFormat('MMM d').format(tx.occurredAt.toLocal())}',
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${isIncome ? '+' : '-'}${tx.currency} ${tx.amount.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: accent,
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () async {
                                      final ok = await showConfirmDeleteSheet(
                                        context: context,
                                        title: context.l10n('confirm_delete_tx'),
                                        message:
                                            '${tx.currency} ${tx.amount.toStringAsFixed(2)} · ${tx.category}${tx.note.isNotEmpty ? ' — ${tx.note}' : ''}',
                                      );
                                      if (ok && context.mounted) {
                                        context.read<HubBloc>().add(
                                              HubTransactionDeleteRequested(
                                                userId: userId,
                                                txId: tx.id,
                                              ),
                                            );
                                      }
                                    },
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: AppColors.danger.withValues(alpha: 0.8),
                                    ),
                                    constraints:
                                        const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
          );
        },
      ),
    );
  }
}

class _FinStatBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool isDark;

  const _FinStatBox({
    required this.label,
    required this.value,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
