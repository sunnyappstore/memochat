import 'package:flutter/material.dart';
import '../../core/constants/app_assets.dart';
import '../../core/theme/app_colors.dart';

/// Unified, professional AppBar used across all 4 bottom-navigation tabs
/// (Home, Memory, Remind, Hub) for consistent height, icon badge, typography, and actions.
class AppTabAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String subtitle;
  final bool showBrandLogo;
  final bool showLiveDot;
  final IconData? leadingIcon;
  final Color? accentColor;
  final List<Widget> actions;

  const AppTabAppBar({
    super.key,
    required this.title,
    required this.subtitle,
    this.showBrandLogo = false,
    this.showLiveDot = false,
    this.leadingIcon,
    this.accentColor,
    this.actions = const [],
  });

  @override
  Size get preferredSize => const Size.fromHeight(62);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final inkPrimary = isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;
    final badgeAccent = accentColor ?? AppColors.emeraldText(isDark);

    return AppBar(
      toolbarHeight: 62,
      titleSpacing: 16,
      title: Row(
        children: [
          if (showBrandLogo)
            Container(
              width: 38,
              height: 38,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.emeraldPrimary.withValues(alpha: 0.45),
                    AppColors.goldLight.withValues(alpha: 0.45),
                  ],
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(AppAssets.logo, fit: BoxFit.cover),
              ),
            )
          else if (leadingIcon != null)
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: badgeAccent.withValues(alpha: isDark ? 0.16 : 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: badgeAccent.withValues(alpha: isDark ? 0.34 : 0.24),
                ),
              ),
              child: Icon(leadingIcon, size: 20, color: badgeAccent),
            ),
          if (showBrandLogo || leadingIcon != null) const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.25,
                    color: inkPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    if (showLiveDot) ...[
                      Container(
                        width: 6.5,
                        height: 6.5,
                        decoration: const BoxDecoration(
                          color: AppColors.emeraldLight,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          color: inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      actions: actions.isEmpty
          ? null
          : [
              ...actions,
              const SizedBox(width: 14),
            ],
    );
  }
}

/// Consistent circular bordered action button for [AppTabAppBar].
class AppBarCircleAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const AppBarCircleAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Material(
      color: surface,
      shape: CircleBorder(side: BorderSide(color: border)),
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 19),
        tooltip: tooltip,
        constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
        padding: EdgeInsets.zero,
      ),
    );
  }
}
