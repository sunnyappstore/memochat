import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/bloc/theme_cubit.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../bloc/hub_bloc.dart';

class HubPage extends StatelessWidget {
  final UserModel user;

  const HubPage({super.key, required this.user});

  Future<void> _launchExternal(BuildContext context, String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open external link')),
      );
    }
  }

  void _openEditProfileDialog(BuildContext context) {
    final nameCtrl = TextEditingController(text: user.name);
    final bioCtrl = TextEditingController(text: user.bio);
    final formKey = GlobalKey<FormState>();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Profile'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Display Name',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                validator: (v) {
                  if (v == null || v.trim().length < 2) {
                    return 'Name must be at least 2 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: bioCtrl,
                maxLines: 2,
                maxLength: 240,
                decoration: const InputDecoration(
                  labelText: 'Bio (Optional)',
                  prefixIcon: Icon(Icons.info_outline_rounded),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;
              context.read<AuthBloc>().add(
                    AuthProfileUpdateRequested(
                      name: nameCtrl.text.trim(),
                      bio: bioCtrl.text.trim(),
                    ),
                  );
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _confirmGdprErase(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('GDPR Permanent Erasure'),
        content: const Text(
          'This will permanently delete your account, memories, reminders, files, and chats. This action cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<AuthBloc>().add(const AuthPurgeAccountRequested());
            },
            child: const Text('Erase Everything'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hub & Settings'),
        actions: [
          IconButton(
            onPressed: () => context.read<ThemeCubit>().toggleTheme(),
            icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            tooltip: 'Toggle Theme',
          ),
          IconButton(
            onPressed: () => context.read<HubBloc>().add(HubLoadRequested(user.id)),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: BlocListener<AuthBloc, AuthState>(
        listener: (context, authState) {
          if (authState is AuthAuthenticated) {
            if (authState.profileFeedback != null && authState.profileFeedback!.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(authState.profileFeedback!)),
              );
            } else if (authState.profileError != null && authState.profileError!.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(authState.profileError!),
                  backgroundColor: AppColors.danger,
                ),
              );
            }
          }
        },
        child: BlocConsumer<HubBloc, HubState>(
        listener: (context, state) {
          if (state.launchUrl != null && state.launchUrl!.isNotEmpty) {
            _launchExternal(context, state.launchUrl!);
          }
          if (state.infoMessage != null && state.infoMessage!.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.infoMessage!)),
            );
          }
          if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.errorMessage!), backgroundColor: AppColors.danger),
            );
          }
        },
        builder: (context, state) {
          if (state.isLoading && state.overview.channels.isEmpty && state.overview.files.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.errorMessage != null &&
              state.overview.channels.isEmpty &&
              state.overview.files.isEmpty) {
            return AppErrorView(
              message: state.errorMessage!,
              onRetry: () => context.read<HubBloc>().add(HubLoadRequested(user.id)),
            );
          }

          final sub = state.overview.subscription;
          final cal = state.overview.calendar;
          final fin = state.overview.finance;

          return RefreshIndicator(
            onRefresh: () async => context.read<HubBloc>().add(HubLoadRequested(user.id)),
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                // Profile Card
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.emeraldPrimary,
                      foregroundColor: Colors.white,
                      child: Text(user.initials),
                    ),
                    title: Text(user.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      user.bio.isNotEmpty
                          ? '${user.bio}\n${user.email} · ${user.timezone}'
                          : '${user.email} · ${user.timezone}',
                    ),
                    isThreeLine: user.bio.isNotEmpty,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: () => _openEditProfileDialog(context),
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          tooltip: 'Edit Profile',
                        ),
                        TextButton(
                          onPressed: () =>
                              context.read<AuthBloc>().add(const AuthLogoutRequested()),
                          child: const Text('Sign Out'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // RevenueCat Subscription Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'MemoKernel Pro',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const Spacer(),
                            Chip(
                              label: Text(
                                sub.plan.toUpperCase(),
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          sub.isPro
                              ? 'Your Pro subscription is active via Google Play / App Store.'
                              : 'Unlock unlimited persistent memories, reminders & 10 GB R2 Vault.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => context
                                    .read<HubBloc>()
                                    .add(HubUpgradePaywallRequested(user.id)),
                                icon: const Icon(Icons.workspace_premium_rounded, size: 18),
                                label: Text(sub.isPro ? 'Manage Plan' : 'Upgrade to Pro'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => context
                                  .read<HubBloc>()
                                  .add(HubRestorePurchasesRequested(user.id)),
                              child: const Text('Restore'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 1-Click Telegram Sync Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Messaging Channels',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const Spacer(),
                            Text(
                              '${state.overview.channels.length} Connected',
                              style: const TextStyle(
                                color: AppColors.emeraldPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => context
                                .read<HubBloc>()
                                .add(HubTelegramOneClickRequested(user.id)),
                            icon: const Icon(Icons.send_rounded, size: 17),
                            label: const Text('Connect Telegram (1-Click)'),
                          ),
                        ),
                        if (state.overview.channels.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ...state.overview.channels.map(
                            (c) => Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    size: 16,
                                    color: AppColors.emeraldPrimary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    c.platform.toUpperCase(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      c.externalId,
                                      style: AppTypography.mono(fontSize: 12),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Google Calendar 2-Way Sync Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Google Calendar 2-Way Sync',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const Spacer(),
                            Text(
                              cal.connected ? 'CONNECTED' : 'OFF',
                              style: TextStyle(
                                color:
                                    cal.connected ? AppColors.emeraldPrimary : AppColors.goldPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          cal.connected
                              ? 'Synced with ${cal.googleEmail ?? 'Google Calendar'}'
                              : 'Sync reminders with Google Calendar from the web console.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        if (cal.connected) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => context
                                    .read<HubBloc>()
                                    .add(HubCalendarSyncRequested(user.id)),
                                icon: const Icon(Icons.sync_rounded, size: 17),
                                label: const Text('Sync Now'),
                              ),
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () => context
                                    .read<HubBloc>()
                                    .add(HubCalendarDisconnectRequested(user.id)),
                                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                                child: const Text('Disconnect'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Finance & Vault Quick Summary
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Vault & Finance Overview',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Cloudflare R2 Vault Files',
                                style: Theme.of(context).textTheme.bodyMedium),
                            Text(
                              '${state.overview.files.length} files',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Total Logged Expense',
                                style: Theme.of(context).textTheme.bodyMedium),
                            Text(
                              '${fin.currency} ${fin.totalExpense.toStringAsFixed(2)}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // GDPR Erasure
                TextButton.icon(
                  onPressed: () => _confirmGdprErase(context),
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  icon: const Icon(Icons.delete_forever_rounded),
                  label: const Text('GDPR Permanent Account Erasure'),
                ),
              ],
            ),
          );
        },
        ),
      ),
    );
  }
}
