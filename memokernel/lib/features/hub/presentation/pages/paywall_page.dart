import 'package:flutter/material.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_branding.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/revenuecat_service.dart';
import '../../../../core/theme/app_colors.dart';

class PaywallPage extends StatefulWidget {
  const PaywallPage({super.key});

  @override
  State<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends State<PaywallPage> {
  final RevenueCatService _revenueCat = sl<RevenueCatService>();

  List<Package> _packages = const [];
  Package? _selectedPackage;
  bool _isLoading = true;
  bool _isPurchasing = false;
  bool _isRestoring = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadOfferings();
  }

  Future<void> _loadOfferings() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    final packages = await _revenueCat.fetchAvailablePackages();
    if (!mounted) return;

    Package? preferred;
    for (final p in packages) {
      if (p.packageType == PackageType.annual) {
        preferred = p;
        break;
      }
    }
    preferred ??= packages.isNotEmpty ? packages.first : null;

    setState(() {
      _packages = packages;
      _selectedPackage = preferred;
      _isLoading = false;
      if (packages.isEmpty) {
        _errorMessage = 'Subscription plans are currently unavailable. Please try again.';
      }
    });
  }

  Future<void> _purchaseSelected() async {
    final pkg = _selectedPackage;
    if (pkg == null || _isPurchasing || _isRestoring) return;

    setState(() {
      _isPurchasing = true;
      _errorMessage = null;
    });

    final result = await _revenueCat.purchasePackage(pkg);
    if (!mounted) return;

    setState(() => _isPurchasing = false);

    if (result.unlocked) {
      Navigator.of(context).pop(true);
    } else if (!result.cancelled && result.error != null) {
      setState(() => _errorMessage = result.error);
    }
  }

  Future<void> _restorePurchases() async {
    if (_isPurchasing || _isRestoring) return;
    setState(() {
      _isRestoring = true;
      _errorMessage = null;
    });

    final restored = await _revenueCat.restorePurchases();
    if (!mounted) return;

    setState(() => _isRestoring = false);

    if (restored) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No previous active subscription found.')),
      );
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _planTitle(Package pkg) {
    return switch (pkg.packageType) {
      PackageType.annual => 'Annual Pro',
      PackageType.monthly => 'Monthly Pro',
      PackageType.weekly => 'Weekly Pro',
      PackageType.lifetime => 'Lifetime Pro',
      _ => pkg.storeProduct.title.isNotEmpty ? pkg.storeProduct.title : pkg.identifier,
    };
  }

  String _planSubtitle(Package pkg) {
    final price = pkg.storeProduct.priceString;
    return switch (pkg.packageType) {
      PackageType.annual => '$price / year · Best value for daily use',
      PackageType.monthly => '$price / month · Flexible monthly billing',
      PackageType.weekly => '$price / week',
      PackageType.lifetime => '$price one-time payment',
      _ => price,
    };
  }

  String _priceCaption(Package pkg) {
    return switch (pkg.packageType) {
      PackageType.annual => '/yr',
      PackageType.monthly => '/mo',
      PackageType.weekly => '/wk',
      PackageType.lifetime => 'once',
      _ => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final inkSecondary = isDark ? AppColors.darkInkSecondary : AppColors.lightInkSecondary;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    const benefits = [
      (Icons.psychology_rounded, 'Unlimited persistent memories & Knowledge Graph'),
      (Icons.notifications_active_rounded, 'Proactive reminders via App & Telegram sync'),
      (Icons.cloud_done_rounded, '10 GB encrypted Cloud Vault storage'),
      (Icons.auto_awesome_rounded, 'Priority Gemini AI reasoning & 2-way Calendar'),
    ];

    return Scaffold(
      body: Stack(
        children: [
          // Ambient Emerald & Gold Glow
          Positioned(
            top: -100,
            right: -80,
            child: IgnorePointer(
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.emeraldPrimary.withValues(alpha: isDark ? 0.28 : 0.16),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -110,
            left: -90,
            child: IgnorePointer(
              child: Container(
                width: 290,
                height: 290,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.goldLight.withValues(alpha: isDark ? 0.16 : 0.17),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // Top Bar with PRO Badge & Close Button
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 16, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [AppColors.emeraldDeep, AppColors.emeraldPrimary],
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.workspace_premium_rounded,
                              size: 14,
                              color: Color(0xFFFDE68A),
                            ),
                            SizedBox(width: 5),
                            Text(
                              'MEMOKERNEL PRO',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Material(
                        color: surface,
                        shape: CircleBorder(side: BorderSide(color: border)),
                        child: IconButton(
                          onPressed: _isPurchasing ? null : () => Navigator.of(context).pop(false),
                          icon: const Icon(Icons.close_rounded, size: 20),
                          tooltip: 'Close',
                          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Hero Logo & Headline
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(22),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    AppColors.emeraldPrimary.withValues(alpha: 0.4),
                                    AppColors.goldLight.withValues(alpha: 0.5),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.emeraldPrimary.withValues(
                                      alpha: isDark ? 0.3 : 0.18,
                                    ),
                                    blurRadius: 24,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: Image.asset(
                                  AppAssets.logo,
                                  width: 68,
                                  height: 68,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            context.l10n('paywall_title'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Remove every limit and keep your memories, files, and reminders in perfect sync.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: inkSecondary,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 20),

                          // Pro Features Checklist Card
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: border),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < benefits.length; i++) ...[
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? AppColors.emeraldSoftDark
                                              : AppColors.emeraldSoft,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Icon(
                                          benefits[i].$1,
                                          size: 17,
                                          color: isDark
                                              ? AppColors.emeraldLight
                                              : AppColors.emeraldPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          benefits[i].$2,
                                          style: theme.textTheme.bodyMedium?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? AppColors.darkInkPrimary
                                                : AppColors.lightInkPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (i < benefits.length - 1) const SizedBox(height: 12),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // Package Selector Section
                          if (_isLoading)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 28),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (_packages.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: border),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    _errorMessage ?? 'No plans available right now.',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    onPressed: _loadOfferings,
                                    icon: const Icon(Icons.refresh_rounded, size: 16),
                                    label: const Text('Retry'),
                                  ),
                                ],
                              ),
                            )
                          else
                            Column(
                              children: _packages.map((pkg) {
                                final selected = _selectedPackage?.identifier == pkg.identifier;
                                final isAnnual = pkg.packageType == PackageType.annual;

                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: GestureDetector(
                                    onTap: _isPurchasing
                                        ? null
                                        : () => setState(() => _selectedPackage = pkg),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 180),
                                      padding: const EdgeInsets.all(15),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? (isDark
                                                ? AppColors.emeraldSoftDark
                                                : AppColors.emeraldSoft)
                                            : surface,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: selected
                                              ? (isDark
                                                  ? AppColors.emeraldLight
                                                  : AppColors.emeraldPrimary)
                                              : border,
                                          width: selected ? 2 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          // Custom Radio Indicator
                                          Container(
                                            width: 22,
                                            height: 22,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: selected
                                                  ? AppColors.emeraldPrimary
                                                  : Colors.transparent,
                                              border: Border.all(
                                                color: selected
                                                    ? AppColors.emeraldPrimary
                                                    : inkMuted,
                                                width: 1.8,
                                              ),
                                            ),
                                            child: selected
                                                ? const Icon(
                                                    Icons.check_rounded,
                                                    size: 14,
                                                    color: Colors.white,
                                                  )
                                                : null,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Text(
                                                      _planTitle(pkg),
                                                      style: theme.textTheme.titleMedium?.copyWith(
                                                        fontWeight: FontWeight.w800,
                                                      ),
                                                    ),
                                                    if (isAnnual) ...[
                                                      const SizedBox(width: 8),
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(
                                                          horizontal: 7,
                                                          vertical: 2.5,
                                                        ),
                                                        decoration: BoxDecoration(
                                                          color: AppColors.goldLight.withValues(
                                                            alpha: isDark ? 0.22 : 0.18,
                                                          ),
                                                          borderRadius: BorderRadius.circular(999),
                                                          border: Border.all(
                                                            color: AppColors.goldPrimary
                                                                .withValues(alpha: 0.35),
                                                          ),
                                                        ),
                                                        child: Text(
                                                          'BEST VALUE',
                                                          style: TextStyle(
                                                            fontSize: 9.5,
                                                            fontWeight: FontWeight.w800,
                                                            color: isDark
                                                                ? AppColors.goldLight
                                                                : AppColors.goldPrimary,
                                                            letterSpacing: 0.4,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  _planSubtitle(pkg),
                                                  style: theme.textTheme.bodySmall?.copyWith(
                                                    color: inkSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                pkg.storeProduct.priceString,
                                                style: theme.textTheme.titleMedium?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                  color: selected
                                                      ? (isDark
                                                          ? AppColors.emeraldLight
                                                          : AppColors.emeraldDark)
                                                      : null,
                                                ),
                                              ),
                                              Text(
                                                _priceCaption(pkg),
                                                style: theme.textTheme.bodySmall?.copyWith(
                                                  fontSize: 11,
                                                  color: inkMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),

                          // Inline Error Banner
                          if (_errorMessage != null && _packages.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.danger.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColors.danger.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.danger,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),

                          // Gradient CTA Button
                          Container(
                            height: 54,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: (_selectedPackage == null || _isPurchasing)
                                    ? [
                                        AppColors.emeraldPrimary.withValues(alpha: 0.55),
                                        AppColors.emeraldDark.withValues(alpha: 0.55),
                                      ]
                                    : const [
                                        AppColors.emeraldPrimary,
                                        AppColors.emeraldDark,
                                      ],
                              ),
                              boxShadow: (_selectedPackage == null || _isPurchasing)
                                  ? null
                                  : [
                                      BoxShadow(
                                        color: AppColors.emeraldPrimary.withValues(alpha: 0.32),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: (_selectedPackage == null || _isPurchasing)
                                    ? null
                                    : _purchaseSelected,
                                child: Center(
                                  child: _isPurchasing
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              context.l10n('paywall_cta'),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            const Icon(
                                              Icons.arrow_forward_rounded,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 12),

                          // Auto-Renewal Disclosure + Restore + Legal (Google Play Subscriptions Policy)
                          Text(
                            'Subscription automatically renews unless cancelled at least 24 hours before the end of the current period. Cancel anytime in Google Play or App Store settings.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: inkMuted,
                              fontSize: 11.5,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              TextButton(
                                onPressed: _isRestoring ? null : _restorePurchases,
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  _isRestoring ? '...' : context.l10n('paywall_restore'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? AppColors.emeraldLight
                                        : AppColors.emeraldPrimary,
                                  ),
                                ),
                              ),
                              Text(' · ', style: TextStyle(color: inkMuted)),
                              GestureDetector(
                                onTap: () => _openUrl(AppBranding.privacyPolicyUrl),
                                child: Text(
                                  'Privacy',
                                  style: theme.textTheme.bodySmall?.copyWith(color: inkMuted),
                                ),
                              ),
                              Text(' · ', style: TextStyle(color: inkMuted)),
                              GestureDetector(
                                onTap: () => _openUrl(AppBranding.termsOfServiceUrl),
                                child: Text(
                                  'Terms',
                                  style: theme.textTheme.bodySmall?.copyWith(color: inkMuted),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
