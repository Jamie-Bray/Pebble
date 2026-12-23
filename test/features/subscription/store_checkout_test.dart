import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pebble_routines/core/database/local_db.dart';
import 'package:pebble_routines/data/remote/supabase_client_provider.dart';
import 'package:pebble_routines/features/auth/providers/auth_state_provider.dart';
import 'package:pebble_routines/features/subscription/data/models/cloud_access_state.dart';
import 'package:pebble_routines/features/subscription/data/purchase_repository.dart';
import 'package:pebble_routines/features/subscription/data/revenuecat_runtime_config.dart';
import 'package:pebble_routines/features/subscription/domain/user_tier.dart';
import 'package:pebble_routines/features/subscription/providers/cloud_access_provider.dart';
import 'package:pebble_routines/features/subscription/providers/subscription_provider.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

// Fake only the native store boundary. RevenueCat decodes its normal payloads,
// Pebble applies the result to a real in-memory account, then backup checks it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('purchases_flutter');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Store store;
  late ProviderContainer container;
  late PurchaseRepository purchases;
  final session = StateProvider<AuthSessionSummary>(
    (ref) => const AuthSessionSummary(
      isSignedIn: false,
      userId: null,
      email: null,
      provider: null,
    ),
  );

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    store = _Store();
    messenger.setMockMethodCallHandler(channel, store.handle);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final db = LocalDb.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        supabaseClientProvider.overrideWithValue(null),
        revenueCatRuntimeConfigProvider.overrideWithValue(
          const RevenueCatRuntimeConfig(androidApiKey: 'mock', iosApiKey: ''),
        ),
        authSessionProvider.overrideWith((ref) => ref.watch(session)),
        subscriptionAccountControllerProvider.overrideWith(
          (ref) => SubscriptionAccountController(db, loadOnInit: false),
        ),
      ],
    );
    addTearDown(container.dispose);
    purchases = container.read(purchaseRepositoryProvider);
    await pumpEventQueue();
    expect(purchases.isPurchaseAvailable, isTrue);
    expect(store.actions, ['getCustomerInfo']);
    expect(container.read(subscriptionProvider), UserTier.personalFree);
    store.actions.clear();
  });

  void expectLocalPremium() {
    final account = container.read(subscriptionAccountControllerProvider);
    expect(account.entitlementTier, UserTier.personalPremium);
    expect(account.entitlementSource, EntitlementSource.revenueCat);
    expect(account.userId, isNull);
    expect(
      container.read(personalCloudAccessProvider).status,
      PersonalCloudAccessStatus.pausedSignedOut,
    );
    final access = container.read(cloudAccessPolicyProvider);
    expect(access.personalCloudEnabled, isFalse);
    expect(access.canQueuePersonalSync, isFalse);
  }

  test('a signed-out purchase unlocks local Premium without backup', () async {
    final result = await purchases.purchasePersonalPremium(BillingPlan.monthly);
    expect(result.requiresSignIn, isFalse);
    expect(store.actions, ['purchasePackage']);
    expectLocalPremium();
  });

  test('a signed-out restore never charges or starts backup', () async {
    store.active = true;
    final result = await purchases.restorePurchases();
    expect(result.requiresSignIn, isFalse);
    expect(store.actions, ['restorePurchases']);
    expectLocalPremium();

    // A temporary empty result must not take away an unexpired purchase.
    store.active = false;
    await expectLater(purchases.restorePurchases(), throwsStateError);
    expectLocalPremium();
  });

  test(
    'an already-owned plan is restored once, without another checkout',
    () async {
      store.active = true;
      store.error = rc.PurchasesErrorCode.productAlreadyPurchasedError;
      await purchases.purchasePersonalPremium(BillingPlan.monthly);
      expect(store.actions, ['purchasePackage', 'restorePurchases']);
      expectLocalPremium();
    },
  );

  test(
    'Android reconciles a signed-out purchase after sign-in, then logs out',
    () async {
      await purchases.purchasePersonalPremium(BillingPlan.monthly);
      final account = container.read(
        subscriptionAccountControllerProvider.notifier,
      );
      await account.cacheAuthenticatedIdentity(
        userId: 'test-account',
        email: null,
        authProvider: 'google',
      );
      container.read(session.notifier).state = const AuthSessionSummary(
        isSignedIn: true,
        userId: 'test-account',
        email: null,
        provider: 'google',
      );
      // The new store identity initially has no purchase. Android recovers
      // the original receipt, but server verification is still unavailable.
      await purchases.syncPurchasesSilently();
      expect(store.actions, [
        'purchasePackage',
        'logIn',
        'getCustomerInfo',
        'restorePurchases',
      ]);
      expect(store.identity, 'test-account');
      expect(container.read(subscriptionProvider), UserTier.personalPremium);
      expect(
        container.read(cloudAccessPolicyProvider).canUploadCloudChanges,
        isFalse,
      );
      await purchases.logOut();
      await account.signOutIdentity();
      container.invalidate(session);
      expect(store.actions.last, 'logOut');
      expect(store.identity, 'anonymous');
      expectLocalPremium();
    },
  );

  test(
    'a cancelled checkout leaves the phone Free and does not restore',
    () async {
      store.error = rc.PurchasesErrorCode.purchaseCancelledError;
      await expectLater(
        purchases.purchasePersonalPremium(BillingPlan.monthly),
        throwsA(isA<PurchaseCancelledException>()),
      );
      expect(store.actions, ['purchasePackage']);
      expect(container.read(subscriptionProvider), UserTier.personalFree);
    },
  );

  test(
    'pending payment waits for store confirmation without a second purchase',
    () async {
      store.error = rc.PurchasesErrorCode.paymentPendingError;
      await expectLater(
        purchases.purchasePersonalPremium(BillingPlan.monthly),
        throwsA(isA<PurchasePendingException>()),
      );
      await purchases.syncPurchasesSilently();
      expect(container.read(subscriptionProvider), UserTier.personalFree);
      store.active = true;
      await purchases.syncPurchasesSilently();
      expect(store.actions, [
        'purchasePackage',
        'getCustomerInfo',
        'getCustomerInfo',
      ]);
      expectLocalPremium();
    },
  );
}

class _Store {
  final actions = <String>[];
  bool active = false;
  bool receiptLinked = true;
  String identity = 'anonymous';
  rc.PurchasesErrorCode? error;

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'setupPurchases':
        return null;
      case 'getAppUserID':
        return identity;
      case 'logIn':
        actions.add(call.method);
        receiptLinked = false;
        identity =
            (call.arguments as Map<Object?, Object?>)['appUserID']! as String;
        return {'created': true, 'customerInfo': _customerInfo};
      case 'logOut':
        actions.add(call.method);
        receiptLinked = true;
        identity = 'anonymous';
        return _customerInfo;
      case 'getOfferings':
        return _offerings;
      case 'purchasePackage':
        actions.add(call.method);
        if (error != null) {
          throw PlatformException(code: error!.index.toString());
        }
        active = true;
        return {
          'customerInfo': _customerInfo,
          'transaction': {'productIdentifier': _product, 'purchaseDate': _date},
        };
      case 'restorePurchases':
        actions.add(call.method);
        receiptLinked = true;
        return _customerInfo;
      case 'getCustomerInfo':
        actions.add(call.method);
        return _customerInfo;
      default:
        actions.add(call.method);
        throw UnsupportedError(call.method);
    }
  }

  Map<String, Object> get _customerInfo {
    final linked = active && receiptLinked;
    final entitlements = {
      if (linked)
        'personal_premium': {
          'identifier': 'personal_premium',
          'isActive': true,
          'willRenew': true,
          'latestPurchaseDate': _date,
          'originalPurchaseDate': _date,
          'productIdentifier': _product,
          'expirationDate': DateTime.now()
              .toUtc()
              .add(const Duration(days: 28))
              .toIso8601String(),
          'isSandbox': true,
        },
    };
    return {
      'entitlements': {'active': entitlements, 'all': entitlements},
      'activeSubscriptions': [if (linked) _product],
      'allPurchasedProductIdentifiers': [if (linked) _product],
      'allPurchaseDates': {if (linked) _product: _date},
      'allExpirationDates': <String, String>{},
      'nonSubscriptionTransactions': <Object>[],
      'firstSeen': _date,
      'originalAppUserId': 'anonymous',
      'requestDate': _date,
    };
  }
}

const _date = '2026-01-01T00:00:00Z';
const _product = 'personal_premium:monthly';
const _offerings = {
  'all': <String, Object>{},
  'current': {
    'identifier': 'default',
    'serverDescription': 'Test',
    'metadata': <String, Object>{},
    'availablePackages': [
      {
        'identifier': r'$rc_monthly',
        'packageType': 'MONTHLY',
        'presentedOfferingContext': {'offeringIdentifier': 'default'},
        'product': {
          'identifier': _product,
          'title': 'Monthly',
          'description': 'Personal Premium',
          'price': 1.99,
          'priceString': '£1.99',
          'currencyCode': 'GBP',
        },
      },
    ],
  },
};
