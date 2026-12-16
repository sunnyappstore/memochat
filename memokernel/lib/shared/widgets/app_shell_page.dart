import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/di/injection_container.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/network/network_info.dart';
import '../../core/theme/app_colors.dart';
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
              child: IndexedStack(
                index: _index,
                children: [
                  ChatPage(userId: widget.user.id),
                  MemoriesPage(userId: widget.user.id),
                  RemindersPage(userId: widget.user.id),
                  HubPage(user: widget.user),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: Container(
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
                      children: [
                        _NavItem(
                          icon: Icons.chat_bubble_outline_rounded,
                          activeIcon: Icons.chat_bubble_rounded,
                          label: context.l10n('nav_chat'),
                          selected: _index == 0,
                          isDark: isDark,
                          onTap: () => setState(() => _index = 0),
                        ),
                        _NavItem(
                          icon: Icons.psychology_outlined,
                          activeIcon: Icons.psychology_rounded,
                          label: context.l10n('nav_memory'),
                          selected: _index == 1,
                          isDark: isDark,
                          onTap: () => setState(() => _index = 1),
                        ),
                        _NavItem(
                          icon: Icons.notifications_none_rounded,
                          activeIcon: Icons.notifications_rounded,
                          label: context.l10n('nav_remind'),
                          selected: _index == 2,
                          isDark: isDark,
                          onTap: () => setState(() => _index = 2),
                        ),
                        _NavItem(
                          icon: Icons.grid_view_outlined,
                          activeIcon: Icons.grid_view_rounded,
                          label: context.l10n('nav_hub'),
                          selected: _index == 3,
                          isDark: isDark,
                          onTap: () => setState(() => _index = 3),
                        ),
                      ],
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
