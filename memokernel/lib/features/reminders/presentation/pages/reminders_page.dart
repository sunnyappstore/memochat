import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/reminder_bloc.dart';

class RemindersPage extends StatelessWidget {
  final String userId;

  const RemindersPage({super.key, required this.userId});

  void _showAddReminderSheet(BuildContext context) {
    final titleCtrl = TextEditingController();
    DateTime selectedDue = DateTime.now().add(const Duration(hours: 1));
    String recurrence = 'none';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: StatefulBuilder(
          builder: (ctx, setState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Schedule Proactive Reminder', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reminder Title',
                  hintText: 'e.g. Call Sarah or Take vitamins',
                ),
              ),
              const SizedBox(height: 12),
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
                  setState(() {
                    selectedDue = DateTime(
                      date.year,
                      date.month,
                      date.day,
                      time.hour,
                      time.minute,
                    );
                  });
                },
                icon: const Icon(Icons.schedule_rounded),
                label: Text(DateFormat('EEE, MMM d · h:mm a').format(selectedDue)),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: recurrence,
                decoration: const InputDecoration(labelText: 'Repeat'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('One-time')),
                  DropdownMenuItem(value: 'daily', child: Text('Daily')),
                  DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                  DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                ],
                onChanged: (v) => setState(() => recurrence = v ?? 'none'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final title = titleCtrl.text.trim();
                  if (title.length < 2) return;
                  context.read<ReminderBloc>().add(
                        ReminderCreateRequested(
                          userId: userId,
                          title: title,
                          dueAt: selectedDue,
                          recurrence: recurrence,
                        ),
                      );
                  Navigator.pop(ctx);
                },
                child: const Text('Schedule Reminder'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Proactive Reminders'),
        actions: [
          IconButton(
            onPressed: () => context.read<ReminderBloc>().add(ReminderLoadRequested(userId)),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddReminderSheet(context),
        icon: const Icon(Icons.alarm_add_rounded),
        label: const Text('New Reminder'),
      ),
      body: BlocBuilder<ReminderBloc, ReminderState>(
        builder: (context, state) {
          if (state.isLoading && state.reminders.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.errorMessage != null && state.reminders.isEmpty) {
            return AppErrorView(
              message: state.errorMessage!,
              onRetry: () => context.read<ReminderBloc>().add(ReminderLoadRequested(userId)),
            );
          }
          if (state.reminders.isEmpty) {
            return const AppEmptyView(
              icon: Icons.notifications_none_rounded,
              title: 'No Active Reminders',
              subtitle: 'Schedule reminders here or simply ask MemoKernel in chat.',
            );
          }

          return RefreshIndicator(
            onRefresh: () async =>
                context.read<ReminderBloc>().add(ReminderLoadRequested(userId)),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
              itemCount: state.reminders.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, idx) {
                final r = state.reminders[idx];
                final localDue = DateFormat('MMM d, h:mm a').format(r.dueAt.toLocal());
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: r.status == 'sent'
                                    ? AppColors.emeraldPrimary.withValues(alpha: 0.14)
                                    : AppColors.goldPrimary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                r.status.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: r.status == 'sent'
                                      ? AppColors.emeraldPrimary
                                      : AppColors.goldPrimary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(localDue, style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(r.title, style: Theme.of(context).textTheme.titleMedium),
                        if (r.notes.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(r.notes, style: Theme.of(context).textTheme.bodyMedium),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(
                              'via ${r.channel}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: () => context.read<ReminderBloc>().add(
                                    ReminderSnoozeRequested(userId: userId, reminderId: r.id),
                                  ),
                              child: const Text('Snooze 1h'),
                            ),
                            TextButton(
                              onPressed: () => context.read<ReminderBloc>().add(
                                    ReminderCompleteRequested(userId: userId, reminderId: r.id),
                                  ),
                              child: const Text('Done'),
                            ),
                            TextButton(
                              onPressed: () => context.read<ReminderBloc>().add(
                                    ReminderCancelRequested(userId: userId, reminderId: r.id),
                                  ),
                              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                              child: const Text('Cancel'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
