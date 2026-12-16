import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/config/app_branding.dart';
import '../../core/constants/app_assets.dart';
import '../../core/di/injection_container.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/network/network_info.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/responsive.dart';
import '../../features/auth/data/models/user_model.dart';
import '../../features/chat/presentation/bloc/chat_bloc.dart';
import '../../features/chat/presentation/pages/chat_page.dart';
import '../../features/hub/presentation/bloc/hub_bloc.dart';
import '../../features/hub/presentation/pages/hub_page.dart';
import '../../features/memories/presentation/bloc/memory_bloc.dart';
import '../../features/memories/presentation/pages/memories_page.dart';
import '../../features/reminders/presentation/bloc/reminder_bloc.dart';
import '../../features/reminders/presentation/pages/reminders_page.dart';

class AppShellPage extends StatefulWidget {
  final UserModel user;

  const AppShellPage({super.key, required this.user});

  @override
  State<AppShellPage> createState() => _AppShellPageState();
}

class _AppShellPageState extends State<AppShellPage> {
  int _index = 0;
  bool _isOffline = false;
  StreamSubscription<bool>? _connSub;

  @override
  void initState() {
    super.initState();
    final net = sl<NetworkInfo>();
    net.isConnected.then((online) {
      if (mounted) setState(() => _isOffline = !online);
    });
    _connSub = net.onConnectivityChanged.listen((online) {
      if (mounted) setState(() => _isOffline = !online);
    });
  }

  @override
  void dispose() {
    _connSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final useSideNav = Responsive.useSideNavigation(context);
    final isDesktop = Responsive.isDesktop(context);

    final navDestinations = [
      (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, context.l10n('nav_chat')),
      (Icons.psychology_outlined, Icons.psychology_rounded, context.l10n('nav_memory')),
      (Icons.notifications_none_rounded, Icons.notifications_rounded, context.l10n('nav_remind')),
      (Icons.grid_view_outlined, Icons.grid_view_rounded, context.l10n('nav_hub')),
    ];

    final mainContent = IndexedStack(
      index: _index,
      children: [
        ChatPage(userId: widget.user.id),
        MemoriesPage(userId: widget.user.id),
        RemindersPage(userId: widget.user.id),
        HubPage(user: widget.user),
      ],
    );

    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => sl<ChatBloc>()..add(ChatLoadConversations(widget.user.id)),
        ),
        BlocProvider(
          create: (_) => sl<MemoryBloc>()..add(MemoryLoadRequested(widget.user.id)),
        ),
        BlocProvider(
          create: (_) => sl<ReminderBloc>()..add(ReminderLoadRequested(widget.user.id)),
        ),
        BlocProvider(
          create: (_) => sl<HubBloc>()..add(HubLoadRequested(widget.user.id)),
        ),
      ],
      child: Scaffold(
        body: Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _isOffline
                  ? Material(
                      color: AppColors.danger,
                      child: SafeArea(
                        bottom: false,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 15),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  context.l10n('offline_banner'),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            Expanded(
              child: useSideNav
                  ? Row(
                      children: [
                        _AdaptiveSideNav(
                          expanded: isDesktop,
                          selectedIndex: _index,
                          destinations: navDestinations,
                          user: widget.user,
                          isDark: isDark,
                          onSelect: (i) => setState(() => _index = i),
                        ),
                        Expanded(child: mainContent),
                      ],
                    )
                  : mainContent,
            ),
          ],
        ),
        bottomNavigationBar: useSideNav
            ? null
            : Container(
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(top: BorderSide(color: border)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
                      blurRadius: 16,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: SizedBox(
                      height: 54,
                      child: Stack(
                        children: [
                          // Smooth sliding emerald pill indicator (RTL-aware, zero flash)
                          AnimatedAlign(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            alignment: AlignmentDirectional(-1.0 + (_index * (2.0 / 3.0)), 0),
                            child: FractionallySizedBox(
                              widthFactor: 0.25,
                              heightFactor: 1,
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 3),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? AppColors.emeraldPrimary.withValues(alpha: 0.2)
                                      : AppColors.emeraldSoft,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.emeraldPrimary.withValues(
                                      alpha: isDark ? 0.34 : 0.16,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Row(
                            children: List.generate(navDestinations.length, (i) {
                              final (icon, activeIcon, label) = navDestinations[i];
                              return _NavItem(
                                icon: icon,
                                activeIcon: activeIcon,
                                label: label,
                                selected: _index == i,
                                isDark: isDark,
                                onTap: () => setState(() => _index = i),
                              );
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _AdaptiveSideNav extends StatelessWidget {
  final bool expanded;
  final int selectedIndex;
  final List<(IconData, IconData, String)> destinations;
  final UserModel user;
  final bool isDark;
  final ValueChanged<int> onSelect;

  const _AdaptiveSideNav({
    required this.expanded,
    required this.selectedIndex,
    required this.destinations,
    required this.user,
    required this.isDark,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final activeColor = isDark ? AppColors.emeraldLight : AppColors.emeraldPrimary;
    final inactiveColor = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;
    final pillBg = isDark
        ? AppColors.emeraldPrimary.withValues(alpha: 0.2)
        : AppColors.emeraldSoft;

    return Container(
      width: expanded ? 236 : 82,
      decoration: BoxDecoration(
        color: surface,
        border: BorderDirectional(end: BorderSide(color: border)),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? 14 : 10,
            vertical: 16,
          ),
          child: Column(
            crossAxisAlignment:
                expanded ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
            children: [
              // Brand Header
              Row(
                mainAxisAlignment:
                    expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Image.asset(AppAssets.logo, width: 38, height: 38, fit: BoxFit.cover),
                  ),
                  if (expanded) ...[
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppBranding.appName,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          Text(
                            AppBranding.appTagline,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 24),

              // Nav Items
              ...List.generate(destinations.length, (i) {
                final (icon, activeIcon, label) = destinations[i];
                final selected = selectedIndex == i;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: selected ? pillBg : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => onSelect(i),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: expanded ? 14 : 8,
                          vertical: expanded ? 12 : 11,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: selected
                              ? Border.all(
                                  color: AppColors.emeraldPrimary.withValues(
                                    alpha: isDark ? 0.34 : 0.18,
                                  ),
                                )
                              : null,
                        ),
                        child: expanded
                            ? Row(
                                children: [
                                  Icon(
                                    selected ? activeIcon : icon,
                                    size: 21,
                                    color: selected ? activeColor : inactiveColor,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      label,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                        color: selected ? activeColor : inactiveColor,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    selected ? activeIcon : icon,
                                    size: 22,
                                    color: selected ? activeColor : inactiveColor,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                      color: selected ? activeColor : inactiveColor,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                );
              }),

              const Spacer(),

              // Bottom User Mini-Card
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSelect(3),
                child: Container(
                  padding: EdgeInsets.all(expanded ? 10 : 6),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkInput : const Color(0xFFF5F2EA),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border),
                  ),
                  child: Row(
                    mainAxisAlignment:
                        expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: AppColors.emeraldPrimary,
                        foregroundColor: Colors.white,
                        child: Text(
                          user.initials,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (expanded) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                user.email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontSize: 11,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = isDark ? AppColors.emeraldLight : AppColors.emeraldPrimary;
    final inactiveColor = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? activeIcon : icon,
                size: 22,
                color: selected ? activeColor : inactiveColor,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? activeColor : inactiveColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
