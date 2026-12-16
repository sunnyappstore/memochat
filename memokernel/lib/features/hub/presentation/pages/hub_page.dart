import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_branding.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/bloc/theme_cubit.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../../shared/widgets/language_picker_sheet.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../bloc/hub_bloc.dart';
import 'finance_page.dart';
import 'paywall_page.dart';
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

  static const _commonTimezones = [
    'Asia/Dhaka',
    'Asia/Kolkata',
    'Asia/Dubai',
    'Asia/Singapore',
    'Asia/Tokyo',
    'Europe/London',
    'Europe/Berlin',
    'America/New_York',
    'America/Chicago',
    'America/Los_Angeles',
    'Australia/Sydney',
    'UTC',
  ];

  void _openTimezonePickerSheet(BuildContext context) {
    String query = '';
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final filtered = _commonTimezones
              .where((tz) => tz.toLowerCase().contains(query.toLowerCase()))
              .toList();
          return AppSheetContainer(
            icon: Icons.public_rounded,
            title: 'Select Timezone',
            subtitle: 'Reminders fire accurately in your local time',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search city or timezone (e.g. Dhaka)...',
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                  ),
                  onChanged: (v) => setModalState(() => query = v.trim()),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.38,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final tz = filtered[idx];
                      final selected = tz == user.timezone;
                      return ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        selected: selected,
                        leading: Icon(
                          selected ? Icons.check_circle_rounded : Icons.schedule_rounded,
                          size: 18,
                          color: selected ? AppColors.emeraldPrimary : null,
                        ),
                        title: Text(
                          tz,
                          style: TextStyle(
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          context.read<AuthBloc>().add(AuthTimezoneUpdateRequested(tz));
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openEditProfileDialog(BuildContext context) {
    final nameCtrl = TextEditingController(text: user.name);
    final bioCtrl = TextEditingController(text: user.bio);
    final formKey = GlobalKey<FormState>();

    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppSheetContainer(
        icon: Icons.person_outline_rounded,
        title: 'Edit Profile',
        subtitle: 'Customize how MemoKernel addresses you',
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Display Name',
                style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'Your name',
                  prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                ),
                validator: (v) {
                  if (v == null || v.trim().length < 2) {
                    return 'Name must be at least 2 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              Text(
                'Bio (Optional)',
                style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: bioCtrl,
                maxLines: 2,
                maxLength: 240,
                decoration: const InputDecoration(
                  hintText: 'Role, goals, or preferences for your AI',
                  prefixIcon: Icon(Icons.info_outline_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 16),
              AppSheetPrimaryButton(
                label: 'Save Changes',
                icon: Icons.check_rounded,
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmGdprErase(BuildContext context) {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppSheetContainer(
        icon: Icons.warning_amber_rounded,
        iconColor: AppColors.danger,
        title: 'GDPR Account Erasure',
        subtitle: 'Permanent & irreversible data deletion',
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
                'This will permanently delete your MemoKernel account, persistent memories, reminders, Cloud Vault files, and chat history. This action cannot be undone.',
                style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
            const SizedBox(height: 18),
            AppSheetPrimaryButton(
              label: 'Permanently Erase Account',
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
              child: const Text('Keep My Account'),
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
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n('hub_title'),
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              context.l10n('hub_subtitle'),
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
            ),
          ],
        ),
        actions: [
          Material(
            color: surface,
            shape: CircleBorder(side: BorderSide(color: border)),
            child: IconButton(
              onPressed: () => showLanguagePickerSheet(context),
              icon: const Icon(Icons.translate_rounded, size: 19),
              tooltip: context.l10n('hub_language'),
              constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              padding: EdgeInsets.zero,
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: surface,
            shape: CircleBorder(side: BorderSide(color: border)),
            child: IconButton(
              onPressed: () => context.read<ThemeCubit>().toggleTheme(),
              icon: Icon(
                isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                size: 19,
              ),
              tooltip: 'Toggle Theme',
              constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              padding: EdgeInsets.zero,
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: surface,
            shape: CircleBorder(side: BorderSide(color: border)),
            child: IconButton(
              onPressed: () => context.read<HubBloc>().add(HubLoadRequested(user.id)),
              icon: const Icon(Icons.refresh_rounded, size: 19),
              tooltip: 'Refresh',
              constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              padding: EdgeInsets.zero,
            ),
          ),
          const SizedBox(width: 12),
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
                  // Hero Profile Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [AppColors.emeraldPrimary, AppColors.emeraldDeep],
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  user.initials,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.name,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    user.email,
                                    style: theme.textTheme.bodySmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (user.bio.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      user.bio,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: isDark
                                            ? AppColors.darkInkSecondary
                                            : AppColors.lightInkSecondary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _openTimezonePickerSheet(context),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.darkInput : const Color(0xFFF3EFE6),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.public_rounded, size: 13, color: inkMuted),
                                    const SizedBox(width: 5),
                                    Text(
                                      user.timezone,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Icon(Icons.expand_more_rounded, size: 14, color: inkMuted),
                                  ],
                                ),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _openEditProfileDialog(context),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                minimumSize: Size.zero,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 15),
                              label: Text(context.l10n('hub_edit'), style: const TextStyle(fontSize: 12)),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  context.read<AuthBloc>().add(const AuthLogoutRequested()),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                minimumSize: Size.zero,
                              ),
                              icon: const Icon(Icons.logout_rounded, size: 15),
                              label: Text(
                                context.l10n('hub_sign_out'),
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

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

                  // Telegram 1-Click Card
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
                                color: AppColors.info.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.send_rounded,
                                color: AppColors.info,
                                size: 19,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Telegram Bot Sync',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '@${AppBranding.telegramBotUsername}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            _StatusPill(
                              connected: state.overview.channels.isNotEmpty,
                              label: state.overview.channels.isNotEmpty
                                  ? '${state.overview.channels.length} Linked'
                                  : 'Not Linked',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => context
                                .read<HubBloc>()
                                .add(HubTelegramOneClickRequested(user.id)),
                            icon: const Icon(Icons.bolt_rounded, size: 18),
                            label: Text(context.l10n('hub_connect_telegram')),
                          ),
                        ),
                        if (state.overview.channels.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ...state.overview.channels.map(
                            (c) => Container(
                              margin: const EdgeInsets.only(top: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: isDark ? AppColors.darkInput : const Color(0xFFF6F3EB),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    size: 15,
                                    color: AppColors.emeraldPrimary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    c.platform.toUpperCase(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      c.externalId,
                                      style: AppTypography.mono(fontSize: 11.5),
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
