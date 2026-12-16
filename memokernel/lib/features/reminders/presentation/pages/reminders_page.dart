import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../../shared/widgets/app_tab_header.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/reminder_bloc.dart';

class RemindersPage extends StatefulWidget {
  final String userId;

  const RemindersPage({super.key, required this.userId});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  String _statusFilter = 'all';

  void _showAddReminderSheet(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final titleCtrl = TextEditingController();
    DateTime selectedDue = DateTime.now().add(const Duration(hours: 1));
    String selectedPreset = '1h';
    String recurrence = 'none';

    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppSheetContainer(
          icon: Icons.alarm_add_rounded,
          iconColor: AppColors.goldPrimary,
          title: ctx.l10n('rem_schedule_title'),
          subtitle: ctx.l10n('sheet_rem_sub'),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  ctx.l10n('sheet_rem_what'),
                  style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: ctx.l10n('sheet_rem_hint'),
                    prefixIcon: const Icon(Icons.edit_notifications_outlined, size: 20),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().length < 2) {
                      return 'Please enter a reminder title';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Text(
                  ctx.l10n('sheet_rem_quick'),
                  style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AppSheetPillChip(
                      label: ctx.l10n('sheet_rem_15m'),
                      icon: Icons.bolt_rounded,
                      selected: selectedPreset == '15m',
                      accent: AppColors.goldPrimary,
                      onTap: () => setModalState(() {
                        selectedPreset = '15m';
                        selectedDue = DateTime.now().add(const Duration(minutes: 15));
                      }),
                    ),
                    AppSheetPillChip(
                      label: ctx.l10n('sheet_rem_1h'),
                      icon: Icons.schedule_rounded,
                      selected: selectedPreset == '1h',
                      accent: AppColors.goldPrimary,
                      onTap: () => setModalState(() {
                        selectedPreset = '1h';
                        selectedDue = DateTime.now().add(const Duration(hours: 1));
                      }),
                    ),
                    AppSheetPillChip(
                      label: ctx.l10n('sheet_rem_tmrw'),
                      icon: Icons.wb_sunny_outlined,
                      selected: selectedPreset == 'tmrw',
                      accent: AppColors.goldPrimary,
                      onTap: () {
                        final tomorrow = DateTime.now().add(const Duration(days: 1));
                        setModalState(() {
                          selectedPreset = 'tmrw';
                          selectedDue = DateTime(
                            tomorrow.year,
                            tomorrow.month,
                            tomorrow.day,
                            9,
                            0,
                          );
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: ctx,
                      initialDate: selectedDue,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (date == null || !ctx.mounted) return;
                    final time = await showTimePicker(
                      context: ctx,
                      initialTime: TimeOfDay.fromDateTime(selectedDue),
                    );
                    if (time == null) return;
                    setModalState(() {
                      selectedPreset = 'custom';
                      selectedDue = DateTime(
                        date.year,
                        date.month,
                        date.day,
                        time.hour,
                        time.minute,
                      );
                    });
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 17),
                  label: Text(DateFormat('EEE, MMM d · h:mm a').format(selectedDue)),
                ),
                const SizedBox(height: 16),
                Text(
                  ctx.l10n('sheet_rem_repeat'),
                  style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ('none', ctx.l10n('sheet_rem_once')),
                    ('daily', ctx.l10n('sheet_rem_daily')),
                    ('weekly', ctx.l10n('sheet_rem_weekly')),
                    ('monthly', ctx.l10n('sheet_rem_monthly')),
                  ].map((entry) {
                    final (val, label) = entry;
                    return AppSheetPillChip(
                      label: label,
                      selected: recurrence == val,
                      onTap: () => setModalState(() => recurrence = val),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 20),
                AppSheetPrimaryButton(
                  label: ctx.l10n('rem_schedule_btn'),
                  icon: Icons.check_rounded,
                  onPressed: () {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    context.read<ReminderBloc>().add(
                          ReminderCreateRequested(
                            userId: widget.userId,
                            title: titleCtrl.text.trim(),
                            dueAt: selectedDue,
                            recurrence: recurrence,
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
      appBar: AppTabAppBar(
        title: context.l10n('rem_title'),
        subtitle: context.l10n('rem_subtitle'),
        leadingIcon: Icons.notifications_active_rounded,
        accentColor: AppColors.goldText(isDark),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'reminders_add_fab',
        onPressed: () => _showAddReminderSheet(context),
        backgroundColor: AppColors.emeraldPrimary,
        foregroundColor: Colors.white,
        elevation: 3,
        icon: const Icon(Icons.alarm_add_rounded),
        label: Text(context.l10n('rem_new'), style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: BlocBuilder<ReminderBloc, ReminderState>(
        builder: (context, state) {
          if (state.isLoading && state.reminders.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.errorMessage != null && state.reminders.isEmpty) {
            return AppErrorView(
              message: state.errorMessage!,
              onRetry: () =>
                  context.read<ReminderBloc>().add(ReminderLoadRequested(widget.userId)),
            );
          }

          final pendingCount = state.reminders.where((r) => r.status == 'pending').length;
          final sentCount = state.reminders.where((r) => r.status == 'sent').length;
          final filtered = _statusFilter == 'all'
              ? state.reminders
              : state.reminders.where((r) => r.status == _statusFilter).toList();

          return ResponsiveContent(
            maxWidth: 920,
            child: Column(
              children: [
              // Stats & Filter Strip
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _ReminderStatCard(
                            label: context.l10n('rem_upcoming'),
                            value: '$pendingCount',
                            icon: Icons.schedule_rounded,
                            color: AppColors.goldText(isDark),
                            isDark: isDark,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ReminderStatCard(
                            label: context.l10n('rem_delivered'),
                            value: '$sentCount',
                            icon: Icons.mark_chat_read_outlined,
                            color: AppColors.emeraldText(isDark),
                            isDark: isDark,
                          ),
                        ),
                      ],
                    ),
                    if (state.reminders.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final (val, label) in [
                              ('all', context.l10n('filter_all')),
                              ('pending', context.l10n('filter_pending')),
                              ('sent', context.l10n('rem_delivered')),
                            ])
                              ChoiceChip(
                                label: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _statusFilter == val ? Colors.white : null,
                                  ),
                                ),
                                selected: _statusFilter == val,
                                selectedColor: AppColors.emeraldPrimary,
                                checkmarkColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setState(() => _statusFilter = val),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              Expanded(
                child: filtered.isEmpty
                    ? AppEmptyView(
                        icon: Icons.notifications_none_rounded,
                        title: state.reminders.isEmpty
                            ? context.l10n('rem_empty_title')
                            : 'No $_statusFilter reminders',
                        subtitle:
                            'Schedule reminders here or simply tell MemoKernel in chat or Telegram.',
                        actionLabel: state.reminders.isEmpty ? context.l10n('rem_schedule_btn') : null,
                        onAction:
                            state.reminders.isEmpty ? () => _showAddReminderSheet(context) : null,
                      )
                    : RefreshIndicator(
                        onRefresh: () async => context
                            .read<ReminderBloc>()
                            .add(ReminderLoadRequested(widget.userId)),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final r = filtered[idx];
                            final dueLocal = r.dueAt.toLocal();
                            final monthLabel = DateFormat('MMM').format(dueLocal).toUpperCase();
                            final dayLabel = DateFormat('d').format(dueLocal);
                            final timeLabel = DateFormat('h:mm a').format(dueLocal);
                            final isSent = r.status == 'sent';
                            final statusColor =
                                isSent ? AppColors.emeraldText(isDark) : AppColors.goldText(isDark);

                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // Calendar Date Badge
                                      Container(
                                        width: 52,
                                        padding: const EdgeInsets.symmetric(vertical: 7),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(
                                            alpha: isDark ? 0.18 : 0.11,
                                          ),
                                          borderRadius: BorderRadius.circular(13),
                                          border: Border.all(
                                            color: statusColor.withValues(alpha: 0.28),
                                          ),
                                        ),
                                        child: Column(
                                          children: [
                                            Text(
                                              monthLabel,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: statusColor,
                                                letterSpacing: 0.5,
                                              ),
                                            ),
                                            Text(
                                              dayLabel,
                                              style: TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.w800,
                                                color: isDark
                                                    ? AppColors.darkInkPrimary
                                                    : AppColors.lightInkPrimary,
                                                height: 1.15,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 2.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: statusColor.withValues(alpha: 0.14),
                                                    borderRadius: BorderRadius.circular(999),
                                                  ),
                                                  child: Text(
                                                    r.status.toUpperCase(),
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w800,
                                                      color: statusColor,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Icon(
                                                  Icons.access_time_rounded,
                                                  size: 13,
                                                  color: isDark
                                                      ? AppColors.darkInkMuted
                                                      : AppColors.lightInkMuted,
                                                ),
                                                const SizedBox(width: 3),
                                                Text(
                                                  timeLabel,
                                                  style: theme.textTheme.bodySmall?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                const Spacer(),
                                                Text(
                                                  r.channel.toUpperCase(),
                                                  style: theme.textTheme.bodySmall?.copyWith(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              r.title,
                                              style: theme.textTheme.titleMedium?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            if (r.notes.isNotEmpty) ...[
                                              const SizedBox(height: 3),
                                              Text(
                                                r.notes,
                                                style: theme.textTheme.bodyMedium,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Divider(height: 1, color: border),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      _ActionChipButton(
                                        icon: Icons.snooze_rounded,
                                        label: context.l10n('rem_snooze'),
                                        color: AppColors.goldText(isDark),
                                        onTap: () => context.read<ReminderBloc>().add(
                                              ReminderSnoozeRequested(
                                                userId: widget.userId,
                                                reminderId: r.id,
                                              ),
                                            ),
                                      ),
                                      const SizedBox(width: 8),
                                      _ActionChipButton(
                                        icon: Icons.check_circle_outline_rounded,
                                        label: context.l10n('rem_done'),
                                        color: AppColors.emeraldText(isDark),
                                        onTap: () => context.read<ReminderBloc>().add(
                                              ReminderCompleteRequested(
                                                userId: widget.userId,
                                                reminderId: r.id,
                                              ),
                                            ),
                                      ),
                                      const Spacer(),
                                      IconButton(
                                        onPressed: () async {
                                          final ok = await showConfirmDeleteSheet(
                                            context: context,
                                            title: context.l10n('confirm_delete_reminder'),
                                            message: r.title,
                                          );
                                          if (ok && context.mounted) {
                                            context.read<ReminderBloc>().add(
                                                  ReminderCancelRequested(
                                                    userId: widget.userId,
                                                    reminderId: r.id,
                                                  ),
                                                );
                                          }
                                        },
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: AppColors.dangerText(isDark),
                                        ),
                                        tooltip: 'Cancel Reminder',
                                        constraints:
                                            const BoxConstraints(minWidth: 32, minHeight: 32),
                                        padding: EdgeInsets.zero,
                                      ),
                                    ],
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

class _ReminderStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final bool isDark;

  const _ReminderStatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionChipButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.11),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
