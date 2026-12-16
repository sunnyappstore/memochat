import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_branding.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/bloc/theme_cubit.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../../shared/widgets/app_tab_header.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../bloc/hub_bloc.dart';
import 'finance_page.dart';
import 'paywall_page.dart';
import 'profile_page.dart';
import 'vault_page.dart';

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

  Future<void> _openProPaywall(BuildContext context) async {
    final unlocked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const PaywallPage(),
      ),
    );
    if (unlocked == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Welcome to MemoKernel Pro!')),
      );
      final hubBloc = context.read<HubBloc>();
      hubBloc.add(HubLoadRequested(user.id));
      // Re-fetch once more after webhook settles on Vercel
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (!hubBloc.isClosed) {
          hubBloc.add(HubLoadRequested(user.id));
        }
      });
    }
  }

  void _openProfilePage(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfilePage(initialUser: user),
      ),
    );
  }

  void _confirmGdprErase(BuildContext context) {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppSheetContainer(
        icon: Icons.warning_amber_rounded,
        iconColor: AppColors.danger,
        title: ctx.l10n('hub_gdpr_title'),
        subtitle: ctx.l10n('sheet_gdpr_sub'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.25)),
              ),
              child: Text(
                ctx.l10n('sheet_gdpr_warn'),
                style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
            const SizedBox(height: 18),
            AppSheetPrimaryButton(
              label: ctx.l10n('sheet_gdpr_confirm'),
              icon: Icons.delete_forever_rounded,
              isDanger: true,
              onPressed: () {
                Navigator.pop(ctx);
                context.read<AuthBloc>().add(const AuthPurgeAccountRequested());
              },
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(ctx.l10n('sheet_gdpr_keep')),
            ),
          ],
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
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return Scaffold(
      appBar: AppTabAppBar(
        title: context.l10n('hub_title'),
        subtitle: context.l10n('hub_subtitle'),
        leadingIcon: Icons.grid_view_rounded,
        accentColor: AppColors.infoText(isDark),
        actions: [
          AppBarCircleAction(
            icon: Icons.settings_outlined,
            tooltip: context.l10n('profile_title'),
            onTap: () => _openProfilePage(context),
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
            if (state.isLoading &&
                state.overview.channels.isEmpty &&
                state.overview.files.isEmpty) {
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

            return ResponsiveContent(
              maxWidth: 920,
              child: RefreshIndicator(
                onRefresh: () async => context.read<HubBloc>().add(HubLoadRequested(user.id)),
                child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  // Premium MemoKernel Pro RevenueCat Banner
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          AppColors.emeraldDeep,
                          AppColors.emeraldPrimary,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.emeraldPrimary.withValues(alpha: 0.28),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.workspace_premium_rounded,
                                color: Color(0xFFFDE68A),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Text(
                              'MemoKernel Pro',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: sub.isPro
                                    ? const Color(0xFFFDE68A)
                                    : Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                sub.plan.replaceAll('_', ' ').toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: sub.isPro ? AppColors.emeraldDeep : Colors.white,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          sub.isPro
                              ? 'Your Pro subscription is active via Google Play / App Store.'
                              : 'Unlock unlimited persistent memories, proactive reminders & 10 GB Encrypted Cloud Vault.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _openProPaywall(context),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: AppColors.emeraldDeep,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                                icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                                label: Text(
                                  sub.isPro
                                      ? context.l10n('hub_manage_plan')
                                      : context.l10n('hub_upgrade'),
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => context
                                  .read<HubBloc>()
                                  .add(HubRestorePurchasesRequested(user.id)),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(color: Colors.white.withValues(alpha: 0.45)),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                              child: Text(
                                context.l10n('hub_restore'),
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 2-Column Vault & Finance KPI Grid (Tappable -> Full Screens)
                  Row(
                    children: [
                      Expanded(
                        child: _HubKpiCard(
                          icon: Icons.cloud_done_outlined,
                          accent: AppColors.info,
                          label: context.l10n('hub_vault_files'),
                          value: '${state.overview.files.length}',
                          isDark: isDark,
                          onTap: () {
                            final hubBloc = context.read<HubBloc>();
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => BlocProvider.value(
                                  value: hubBloc,
                                  child: VaultPage(userId: user.id),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _HubKpiCard(
                          icon: Icons.account_balance_wallet_outlined,
                          accent: AppColors.goldPrimary,
                          label: context.l10n('hub_logged_expense'),
                          value: '${fin.currency} ${fin.totalExpense.toStringAsFixed(0)}',
                          isDark: isDark,
                          onTap: () {
                            final hubBloc = context.read<HubBloc>();
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => BlocProvider.value(
                                  value: hubBloc,
                                  child: FinancePage(userId: user.id),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Section Label: Integrations
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      'CONNECTED CHANNELS & SYNC',
                      style: theme.textTheme.labelSmall?.copyWith(
                        letterSpacing: 0.9,
                        fontWeight: FontWeight.w700,
                        color: inkMuted,
                      ),
                    ),
                  ),

                  // Telegram 1-Click Card (Single Account Link per User)
                  Builder(
                    builder: (context) {
                      final tgLinks = state.overview.channels
                          .where((c) => c.platform.toLowerCase() == 'telegram')
                          .toList();
                      final tgLink = tgLinks.isNotEmpty ? tgLinks.first : null;
                      final tgConnected = tgLink != null;
                      final tgLabel = (tgLink != null && tgLink.displayName.trim().isNotEmpty)
                          ? tgLink.displayName.trim()
                          : 'Telegram Account';

                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(9),
                                  decoration: BoxDecoration(
                                    color: AppColors.infoText(isDark).withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.send_rounded,
                                    color: AppColors.infoText(isDark),
                                    size: 19,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Telegram Sync',
                                        style: theme.textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        tgConnected
                                            ? 'Live sync active · $tgLabel'
                                            : 'Sync chats, voice notes & instant reminders',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _StatusPill(
                                  connected: tgConnected,
                                  label: tgConnected ? 'Connected' : 'Not Linked',
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (!tgConnected)
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: () => context
                                      .read<HubBloc>()
                                      .add(HubTelegramOneClickRequested(user.id)),
                                  icon: const Icon(Icons.bolt_rounded, size: 18),
                                  label: Text(context.l10n('hub_connect_telegram')),
                                ),
                              )
                            else
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: () => _launchExternal(
                                        context,
                                        'https://t.me/${AppBranding.telegramBotUsername}',
                                      ),
                                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                                      label: const Text('Open Telegram'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: () async {
                                      final ok = await showConfirmDeleteSheet(
                                        context: context,
                                        title: context.l10n('confirm_disconnect_tg_title'),
                                        message: context.l10n('confirm_disconnect_tg_msg'),
                                        confirmLabel: context.l10n('hub_disconnect'),
                                      );
                                      if (ok && context.mounted) {
                                        context
                                            .read<HubBloc>()
                                            .add(HubTelegramDisconnectRequested(user.id));
                                      }
                                    },
                                    child: Text(context.l10n('hub_disconnect')),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // Google Calendar 2-Way Sync Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: AppColors.emeraldPrimary.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.calendar_month_rounded,
                                color: AppColors.emeraldPrimary,
                                size: 19,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Google Calendar',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    cal.connected
                                        ? (cal.googleEmail ?? '2-way sync active')
                                        : '2-way reminder sync',
                                    style: theme.textTheme.bodySmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            _StatusPill(
                              connected: cal.connected,
                              label: cal.connected ? 'Connected' : 'Off',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (cal.connected)
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => context
                                    .read<HubBloc>()
                                    .add(HubCalendarSyncRequested(user.id)),
                                icon: const Icon(Icons.sync_rounded, size: 16),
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
                          )
                        else
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => context
                                  .read<HubBloc>()
                                  .add(HubCalendarConnectRequested(user.id)),
                              icon: const Icon(Icons.link_rounded, size: 17),
                              label: Text(context.l10n('hub_connect_gcal')),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Appearance / Theme Switch Card
                  Material(
                    color: surface,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(color: border),
                    ),
                    child: SwitchListTile(
                      secondary: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.goldText(isDark).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                          color: AppColors.goldText(isDark),
                          size: 19,
                        ),
                      ),
                      title: Text(
                        isDark ? 'Dark Mode' : 'Light Mode',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        isDark
                            ? 'Obsidian Emerald dark theme active'
                            : 'Warm Champagne light theme active',
                        style: theme.textTheme.bodySmall,
                      ),
                      value: isDark,
                      activeThumbColor: AppColors.emeraldLight,
                      onChanged: (_) => context.read<ThemeCubit>().toggleTheme(),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Danger Zone
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: isDark ? 0.1 : 0.06),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.danger.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.shield_outlined,
                          color: AppColors.danger,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'GDPR Account Erasure',
                                style: TextStyle(
                                  color: AppColors.danger,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                'Permanently wipe all memories, chats & vault data.',
                                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => _confirmGdprErase(context),
                          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                          child: const Text('Erase', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            );
          },
        ),
      ),
    );
  }
}

class _HubKpiCard extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String label;
  final String value;
  final bool isDark;
  final VoidCallback? onTap;

  const _HubKpiCard({
    required this.icon,
    required this.accent,
    required this.label,
    required this.value,
    required this.isDark,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 18, color: accent),
                  ),
                  const Spacer(),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final bool connected;
  final String label;

  const _StatusPill({required this.connected, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = connected ? AppColors.emeraldPrimary : AppColors.goldPrimary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
