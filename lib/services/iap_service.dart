import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'dart:io' show Platform;

class IAPService {
  static final IAPService _instance = IAPService._internal();

  factory IAPService() {
    return _instance;
  }

  IAPService._internal();

  bool _initialized = false;

  /// Initialize RevenueCat
  Future<void> init() async {
    if (_initialized) return;

    try {
      await Purchases.setLogLevel(LogLevel.debug);

      PurchasesConfiguration? configuration;

      if (Platform.isIOS) {
        // TODO: Replace with your actual RevenueCat API Key for iOS
        configuration = PurchasesConfiguration("appl_...");
      } else if (Platform.isAndroid) {
        // TODO: Add Android key if needed later
        // configuration = PurchasesConfiguration("goog_...");
      }

      if (configuration != null) {
        await Purchases.configure(configuration);
        _initialized = true;
      }
    } catch (e) {
      print("Failed to init RevenueCat: $e");
    }
  }

  /// Get current offerings
  Future<Offerings?> fetchOfferings() async {
    try {
      final offerings = await Purchases.getOfferings();
      return offerings;
    } on PlatformException catch (e) {
      print("Error fetching offerings: $e");
      return null;
    }
  }

  /// Purchase a package
  Future<dynamic> purchasePackage(Package package) async {
    try {
      var result = await Purchases.purchasePackage(package);
      return result;
    } on PlatformException catch (e) {
      var errorCode = PurchasesErrorHelper.getErrorCode(e);
      if (errorCode != PurchasesErrorCode.purchaseCancelledError) {
        print("Error purchasing package: $e");
      }
      return null;
    }
  }

  /// Restore purchases
  Future<CustomerInfo?> restorePurchases() async {
    try {
      CustomerInfo customerInfo = await Purchases.restorePurchases();
      return customerInfo;
    } on PlatformException catch (e) {
      print("Error restoring purchases: $e");
      return null;
    }
  }

  /// Listen to customer info updates
  void addCustomerInfoUpdateListener(Function(CustomerInfo) listener) {
    Purchases.addCustomerInfoUpdateListener(listener);
  }
}
