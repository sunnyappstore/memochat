import 'package:flutter/material.dart';

/// Centralized responsive breakpoints & adaptive layout helpers
/// for Phones (Android/iOS), Tablets/Foldables, Laptops, and Desktops.
abstract final class Responsive {
  static const double tabletBreakpoint = 720;
  static const double desktopBreakpoint = 1100;

  static double widthOf(BuildContext context) => MediaQuery.sizeOf(context).width;

  static bool isPhone(BuildContext context) => widthOf(context) < tabletBreakpoint;

  static bool isTablet(BuildContext context) {
    final w = widthOf(context);
    return w >= tabletBreakpoint && w < desktopBreakpoint;
  }

  static bool isDesktop(BuildContext context) => widthOf(context) >= desktopBreakpoint;

  static bool useSideNavigation(BuildContext context) => widthOf(context) >= tabletBreakpoint;

  static double horizontalPadding(BuildContext context) {
    final w = widthOf(context);
    if (w >= desktopBreakpoint) return 28;
    if (w >= tabletBreakpoint) return 22;
    return 16;
  }
}

/// Centers content cleanly on Tablets, Laptops & Desktops while staying full-width on Phones.
class ResponsiveContent extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsiveContent({
    super.key,
    required this.child,
    this.maxWidth = 860,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
