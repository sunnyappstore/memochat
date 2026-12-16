import 'dart:io';
import 'package:flutter/foundation.dart';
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

  Future<bool> isProActive() async {
    if (!_initialized || !isSupportedPlatform) return false;
    try {
      final info = await Purchases.getCustomerInfo();
      return info.entitlements.active.containsKey(AppBranding.revenueCatEntitlementId);
    } catch (_) {
      return false;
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
      return info.entitlements.active.containsKey(AppBranding.revenueCatEntitlementId);
    } catch (_) {
      return false;
    }
  }
}
