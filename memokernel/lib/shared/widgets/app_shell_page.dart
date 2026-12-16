import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/di/injection_container.dart';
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
            if (_isOffline)
              Material(
                color: AppColors.danger,
                child: SafeArea(
                  bottom: false,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.wifi_off_rounded, color: Colors.white, size: 15),
                        SizedBox(width: 8),
                        Text(
                          'You are offline. Reconnect to sync MemoKernel.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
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
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline_rounded),
              selectedIcon: Icon(Icons.chat_bubble_rounded),
              label: 'Chat',
            ),
            NavigationDestination(
              icon: Icon(Icons.psychology_outlined),
              selectedIcon: Icon(Icons.psychology_rounded),
              label: 'Memory',
            ),
            NavigationDestination(
              icon: Icon(Icons.notifications_none_rounded),
              selectedIcon: Icon(Icons.notifications_rounded),
              label: 'Remind',
            ),
            NavigationDestination(
              icon: Icon(Icons.hub_outlined),
              selectedIcon: Icon(Icons.hub_rounded),
              label: 'Hub',
            ),
          ],
        ),
      ),
    );
  }
}
