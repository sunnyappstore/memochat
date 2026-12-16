import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:purchases_ui_flutter/purchases_ui_flutter.dart';
import '../config/app_branding.dart';

/// Clean wrapper around RevenueCat (`purchases_flutter` + `purchases_ui_flutter`)
/// for Google Play & App Store in-app subscriptions.
class RevenueCatService {
  bool _initialized = false;

  bool get isSupportedPlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> initialize() async {
    if (_initialized || !isSupportedPlatform) return;
    try {
      final apiKey = Platform.isIOS
          ? AppBranding.revenueCatIosApiKey
          : AppBranding.revenueCatAndroidApiKey;
      if (apiKey.isEmpty) return;

      await Purchases.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.warn);
      await Purchases.configure(PurchasesConfiguration(apiKey));
      _initialized = true;
    } catch (e) {
      debugPrint('[RevenueCatService] init skipped: $e');
    }
  }

  Future<void> logInUser(String userId) async {
    if (!_initialized || !isSupportedPlatform || userId.isEmpty) return;
    try {
      await Purchases.logIn(userId);
    } catch (e) {
      debugPrint('[RevenueCatService] logIn failed: $e');
    }
  }

  Future<void> logOutUser() async {
    if (!_initialized || !isSupportedPlatform) return;
    try {
      final isAnon = await Purchases.isAnonymous;
      if (!isAnon) {
        await Purchases.logOut();
      }
    } catch (e) {
      debugPrint('[RevenueCatService] logOut failed: $e');
    }
  }

  bool _hasActivePro(CustomerInfo info) {
    if (info.entitlements.active.containsKey(AppBranding.revenueCatEntitlementId)) {
      return true;
    }
    return info.entitlements.active.isNotEmpty || info.activeSubscriptions.isNotEmpty;
  }

  Future<bool> isProActive() async {
    if (!_initialized || !isSupportedPlatform) return false;
    try {
      final info = await Purchases.getCustomerInfo();
      return _hasActivePro(info);
    } catch (_) {
      return false;
    }
  }

  Future<List<Package>> fetchAvailablePackages() async {
    if (!_initialized || !isSupportedPlatform) return const [];
    try {
      final offerings = await Purchases.getOfferings();
      final current = offerings.current;
      if (current == null) return const [];
      return current.availablePackages;
    } catch (e) {
      debugPrint('[RevenueCatService] fetchAvailablePackages error: $e');
      return const [];
    }
  }

  Future<({bool unlocked, bool cancelled, String? error})> purchasePackage(
    Package package,
  ) async {
    if (!_initialized || !isSupportedPlatform) {
      return (
        unlocked: false,
        cancelled: false,
        error: 'In-app purchases are only supported on Android & iOS.',
      );
    }
    try {
      final result = await Purchases.purchase(PurchaseParams.package(package));
      final active = _hasActivePro(result.customerInfo);
      return (unlocked: active, cancelled: false, error: null);
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return (unlocked: false, cancelled: true, error: null);
      }
      return (
        unlocked: false,
        cancelled: false,
        error: e.message ?? 'Purchase could not be completed. Please try again.',
      );
    } catch (e) {
      return (
        unlocked: false,
        cancelled: false,
        error: 'Something went wrong while completing your purchase.',
      );
    }
  }

  Future<bool> presentPaywall() async {
    if (!_initialized || !isSupportedPlatform) return false;
    try {
      final result = await RevenueCatUI.presentPaywallIfNeeded(
        AppBranding.revenueCatEntitlementId,
      );
      return result == PaywallResult.purchased || result == PaywallResult.restored;
    } catch (e) {
      debugPrint('[RevenueCatService] paywall error: $e');
      return false;
    }
  }

  Future<bool> restorePurchases() async {
    if (!_initialized || !isSupportedPlatform) return false;
    try {
      final info = await Purchases.restorePurchases();
      return _hasActivePro(info);
    } catch (_) {
      return false;
    }
  }
}
