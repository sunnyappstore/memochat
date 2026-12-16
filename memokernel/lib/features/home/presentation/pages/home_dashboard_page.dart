import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/config/app_branding.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/app_tab_header.dart';
import '../../../../shared/widgets/language_picker_sheet.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../chat/presentation/bloc/chat_bloc.dart';
import '../../../hub/presentation/bloc/hub_bloc.dart';
import '../../../hub/presentation/pages/finance_page.dart';
import '../../../hub/presentation/pages/vault_page.dart';
import '../../../memories/presentation/bloc/memory_bloc.dart';
import '../../../reminders/presentation/bloc/reminder_bloc.dart';
import 'notifications_page.dart';

class HomeDashboardPage extends StatelessWidget {
  final UserModel user;
  final VoidCallback onOpenChat;
  final ValueChanged<String> onOpenChatWithPrompt;
  final ValueChanged<int> onSwitchTab;

  const HomeDashboardPage({
    super.key,
    required this.user,
    required this.onOpenChat,
    required this.onOpenChatWithPrompt,
    required this.onSwitchTab,
  });

  String _greeting(BuildContext context) {
    final hour = DateTime.now().hour;
    if (hour < 12) return context.l10n('home_good_morning');
    if (hour < 17) return context.l10n('home_good_afternoon');
    return context.l10n('home_good_evening');
  }

  String _firstName() {
    final name = user.name.trim();
    if (name.isEmpty) return 'there';
    return name.split(RegExp(r'\s+')).first;
  }

  Future<void> _onRefresh(BuildContext context) async {
    final uid = user.id;
    final remBloc = context.read<ReminderBloc>();
    final memBloc = context.read<MemoryBloc>();
    final hubBloc = context.read<HubBloc>();
    final chatBloc = context.read<ChatBloc>();

    final doneFuture = hubBloc.stream
        .skipWhile((s) => !s.isLoading)
        .firstWhere((s) => !s.isLoading)
        .timeout(const Duration(seconds: 6), onTimeout: () => hubBloc.state);

    remBloc.add(ReminderLoadRequested(uid));
    memBloc.add(MemoryLoadRequested(uid));
    hubBloc.add(HubLoadRequested(uid));
    chatBloc.add(ChatLoadConversations(uid));

    await doneFuture;
  }

  void _openVault(BuildContext context) {
    final hubBloc = context.read<HubBloc>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider.value(
          value: hubBloc,
          child: VaultPage(userId: user.id),
        ),
      ),
    );
  }

  void _openFinance(BuildContext context) {
    final hubBloc = context.read<HubBloc>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider.value(
          value: hubBloc,
          child: FinancePage(userId: user.id),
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
    final inkPrimary = isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    final remState = context.watch<ReminderBloc>().state;
    final memState = context.watch<MemoryBloc>().state;
    final hubState = context.watch<HubBloc>().state;

    final pendingReminders = remState.reminders
        .where((r) => r.status == 'pending' || r.status == 'snoozed')
        .toList();
    final recentMemories = memState.memories.take(3).toList();
    final vaultFiles = hubState.overview.files;
    final finance = hubState.overview.finance;
    final todayLabel = DateFormat('EEEE, MMM d').format(DateTime.now());

    final quickActions = [
      (
        Icons.alarm_add_rounded,
        AppColors.goldText(isDark),
        context.l10n('home_action_reminder'),
        'Remind me to drink water in 30 minutes',
      ),
      (
        Icons.receipt_long_rounded,
        AppColors.emeraldText(isDark),
        context.l10n('home_action_expense'),
        'Spent \$15 on lunch today',
      ),
      (
        Icons.psychology_rounded,
        AppColors.infoText(isDark),
        context.l10n('home_action_note'),
        'Remember I prefer concise bullet points',
      ),
      (
        Icons.auto_awesome_rounded,
        isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
        context.l10n('home_action_recall'),
        'What do you remember about me?',
      ),
    ];

    return Scaffold(
      appBar: AppTabAppBar(
        title: AppBranding.appName,
        subtitle: AppBranding.appTagline,
        showBrandLogo: true,
        showLiveDot: true,
        actions: [
          AppBarCircleAction(
            icon: Icons.translate_rounded,
            tooltip: context.l10n('hub_language'),
            onTap: () => showLanguagePickerSheet(context),
          ),
          const SizedBox(width: 8),
          AppBarCircleAction(
            icon: Icons.notifications_none_rounded,
            tooltip: 'Notifications',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => NotificationsPage(userId: user.id),
                ),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.emeraldPrimary,
        onRefresh: () => _onRefresh(context),
        child: ResponsiveContent(
          maxWidth: 920,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              // Flagship Hero Greeting & Ask AI Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? const [Color(0xFF143524), Color(0xFF0C2217), Color(0xFF0A1912)]
                        : const [AppColors.emeraldDeep, AppColors.emeraldPrimary],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: AppColors.emeraldLight.withValues(alpha: isDark ? 0.3 : 0.2),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.emeraldPrimary.withValues(alpha: isDark ? 0.22 : 0.24),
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
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            todayLabel.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.7,
                              color: Color(0xFFA7F3D0),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${_greeting(context)}, ${_firstName()}',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Material(
                      color: isDark ? const Color(0xFF0E1B14) : Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: onOpenChat,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: isDark
                                  ? AppColors.emeraldLight.withValues(alpha: 0.25)
                                  : Colors.white.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                                color: AppColors.emeraldText(isDark),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  context.l10n('home_ask_hint'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: inkMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [AppColors.emeraldLight, AppColors.emeraldPrimary],
                                  ),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 4-Card Overview Grid (Reminders, Memories, Vault, Finance)
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 620 ? 4 : 2;
                  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final statExtent = (114 * textScale).clamp(112.0, 152.0);
                  return GridView(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 11,
                      crossAxisSpacing: 11,
                      mainAxisExtent: statExtent,
                    ),
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      _OverviewStatCard(
                        icon: Icons.notifications_active_outlined,
                        accent: AppColors.goldText(isDark),
                        label: context.l10n('rem_upcoming'),
                        value: '${pendingReminders.length}',
                        subtitle: context.l10n('nav_remind'),
                        isDark: isDark,
                        onTap: () => onSwitchTab(2),
                      ),
                      _OverviewStatCard(
                        icon: Icons.psychology_outlined,
                        accent: AppColors.emeraldText(isDark),
                        label: context.l10n('mem_memories'),
                        value: '${memState.memories.length}',
                        subtitle: '${memState.entities.length} · ${context.l10n('mem_graph')}',
                        isDark: isDark,
                        onTap: () => onSwitchTab(1),
                      ),
                      _OverviewStatCard(
                        icon: Icons.cloud_done_outlined,
                        accent: AppColors.infoText(isDark),
                        label: context.l10n('vault_title'),
                        value: '${vaultFiles.length}',
                        subtitle: context.l10n('home_docs_photos'),
                        isDark: isDark,
                        onTap: () => _openVault(context),
                      ),
                      _OverviewStatCard(
                        icon: Icons.account_balance_wallet_outlined,
                        accent: isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
                        label: context.l10n('home_spent'),
                        value: '\$${finance.totalExpense.toStringAsFixed(0)}',
                        subtitle: '${context.l10n('finance_income')} \$${finance.totalIncome.toStringAsFixed(0)}',
                        isDark: isDark,
                        onTap: () => _openFinance(context),
                      ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 22),

              // Quick AI Actions (Symmetrical 2x2 Grid)
              _SectionHeader(title: context.l10n('home_quick_actions'), isDark: isDark),
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final actionExtent = (52 * textScale).clamp(50.0, 72.0);
                  return GridView(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 9,
                      crossAxisSpacing: 9,
                      mainAxisExtent: actionExtent,
                    ),
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final (icon, accent, label, prompt) in quickActions)
                        Material(
                          color: surface,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => onOpenChatWithPrompt(prompt),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: border),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(icon, size: 15, color: accent),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 22),

              // Upcoming Reminders Preview
              _SectionHeader(
                title: context.l10n('home_upcoming_reminders'),
                isDark: isDark,
                actionLabel: context.l10n('home_see_all'),
                onAction: () => onSwitchTab(2),
              ),
              const SizedBox(height: 10),
              if (pendingReminders.isEmpty)
                _EmptyMiniCard(
                  icon: Icons.notifications_none_rounded,
                  message: context.l10n('home_empty_reminders'),
                  isDark: isDark,
                  onTap: () => onOpenChatWithPrompt('Remind me about my meeting tomorrow at 10 AM'),
                )
              else
                ...pendingReminders.take(3).map((r) {
                  final dueStr = DateFormat('MMM d · h:mm a').format(r.dueAt.toLocal());
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.goldText(isDark).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.alarm_rounded,
                            size: 16,
                            color: AppColors.goldText(isDark),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                dueStr,
                                style: TextStyle(fontSize: 11.5, color: inkMuted),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Mark Done',
                          onPressed: () => context.read<ReminderBloc>().add(
                                ReminderCompleteRequested(userId: user.id, reminderId: r.id),
                              ),
                          icon: Icon(
                            Icons.check_circle_outline_rounded,
                            size: 20,
                            color: AppColors.emeraldText(isDark),
                          ),
                        ),
                      ],
                    ),
                  );
                }),

              const SizedBox(height: 18),

              // Recent Memories Preview
              _SectionHeader(
                title: context.l10n('home_recent_memories'),
                isDark: isDark,
                actionLabel: context.l10n('home_see_all'),
                onAction: () => onSwitchTab(1),
              ),
              const SizedBox(height: 10),
              if (memState.isLoading && recentMemories.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.emeraldPrimary,
                      ),
                    ),
                  ),
                )
              else if (recentMemories.isEmpty)
                _EmptyMiniCard(
                  icon: Icons.psychology_outlined,
                  message: context.l10n('home_empty_memories'),
                  isDark: isDark,
                  onTap: onOpenChat,
                )
              else
                ...recentMemories.map((m) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 2),
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: AppColors.emeraldText(isDark),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            m.content,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewStatCard extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String label;
  final String value;
  final String subtitle;
  final bool isDark;
  final VoidCallback onTap;

  const _OverviewStatCard({
    required this.icon,
    required this.accent,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final inkPrimary = isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return Material(
      color: surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6.5),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 15, color: accent),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: inkMuted,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 15, color: inkMuted),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: inkPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: inkMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final bool isDark;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _SectionHeader({
    required this.title,
    required this.isDark,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final inkPrimary = isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: inkPrimary,
          ),
        ),
        if (actionLabel != null && onAction != null)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onAction,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                actionLabel!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.emeraldText(isDark),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _EmptyMiniCard extends StatelessWidget {
  final IconData icon;
  final String message;
  final bool isDark;
  final VoidCallback onTap;

  const _EmptyMiniCard({
    required this.icon,
    required this.message,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return Material(
      color: surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(fontSize: 12.5, color: inkMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
