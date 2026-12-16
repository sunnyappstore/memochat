import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/json_parsers.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/state_views.dart';

class _AdminNotificationItem {
  final String id;
  final String target;
  final String message;
  final DateTime createdAt;

  const _AdminNotificationItem({
    required this.id,
    required this.target,
    required this.message,
    required this.createdAt,
  });

  factory _AdminNotificationItem.fromJson(Map<String, dynamic> json) {
    return _AdminNotificationItem(
      id: JsonParsers.safeString(json['id']),
      target: JsonParsers.safeString(json['target'], fallback: 'all'),
      message: JsonParsers.safeString(json['message']),
      createdAt: JsonParsers.safeDateTime(json['createdAt']),
    );
  }
}

class NotificationsPage extends StatefulWidget {
  final String userId;

  const NotificationsPage({super.key, required this.userId});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  List<_AdminNotificationItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await sl<DioClient>().get(ApiEndpoints.notifications(widget.userId));
      final list = JsonParsers.safeList(data['notifications'], _AdminNotificationItem.fromJson);
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final inkPrimary = isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ResponsiveContent(
        maxWidth: 780,
        child: _loading && _items.isEmpty
            ? const Center(child: CircularProgressIndicator(color: AppColors.emeraldPrimary))
            : _error != null && _items.isEmpty
                ? AppErrorView(message: _error!, onRetry: _load)
                : RefreshIndicator(
                    color: AppColors.emeraldPrimary,
                    onRefresh: _load,
                    child: _items.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: const [
                              SizedBox(height: 80),
                              AppEmptyView(
                                icon: Icons.notifications_none_rounded,
                                title: 'No Announcements Yet',
                                subtitle:
                                    'Updates, offers, and important announcements from the MemoKernel team will appear here.',
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                            itemCount: _items.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (_, idx) {
                              final item = _items[idx];
                              final dateStr =
                                  DateFormat('MMM d, y · h:mm a').format(item.createdAt.toLocal());
                              final isProTarget = item.target == 'pro';
                              final accent = isProTarget
                                  ? AppColors.goldText(isDark)
                                  : AppColors.emeraldText(isDark);

                              return Container(
                                padding: const EdgeInsets.all(15),
                                decoration: BoxDecoration(
                                  color: surface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(7),
                                          decoration: BoxDecoration(
                                            color: accent.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Icon(
                                            isProTarget
                                                ? Icons.workspace_premium_rounded
                                                : Icons.campaign_rounded,
                                            size: 16,
                                            color: accent,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isProTarget ? 'Pro Announcement' : 'MemoKernel Update',
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: inkPrimary,
                                                ),
                                              ),
                                              Text(
                                                dateStr,
                                                style: TextStyle(fontSize: 11, color: inkMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      item.message,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.48,
                                        color: inkPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
      ),
    );
  }
}
