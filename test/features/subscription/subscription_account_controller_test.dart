import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pebble_routines/core/database/local_db.dart';
import 'package:pebble_routines/features/subscription/data/models/cloud_access_state.dart';
import 'package:pebble_routines/features/subscription/data/models/subscription_account_state.dart';
import 'package:pebble_routines/features/subscription/domain/user_tier.dart';
import 'package:pebble_routines/features/subscription/providers/subscription_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('same account keeps a completed backup bootstrap', () async {
    final database = LocalDb.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final bootstrappedAt = DateTime.utc(2026, 7, 15, 10);
    final syncedAt = DateTime.utc(2026, 7, 15, 11);
    final controller = _TestSubscriptionAccountController(
      database,
      _accountState(
        userId: 'account-a',
        bootstrappedAt: bootstrappedAt,
        syncedAt: syncedAt,
      ),
    );
    addTearDown(controller.dispose);

    await controller.cacheAuthenticatedIdentity(
      userId: 'account-a',
      email: 'new@example.com',
      authProvider: 'google',
    );

    expect(controller.state.bootstrapStatus, BootstrapStatus.ready);
    expect(
      controller.state.entitlementSource,
      EntitlementSource.serverVerified,
    );
    expect(controller.state.lastBootstrapAt, bootstrappedAt);
    expect(controller.state.lastSyncAt, syncedAt);
  });

  test('different account clears the previous backup bootstrap', () async {
    final database = LocalDb.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final controller = _TestSubscriptionAccountController(
      database,
      _accountState(
        userId: 'account-a',
        bootstrappedAt: DateTime.utc(2026, 7, 15, 10),
        syncedAt: DateTime.utc(2026, 7, 15, 11),
      ),
    );
    addTearDown(controller.dispose);

    await controller.cacheAuthenticatedIdentity(
      userId: 'account-b',
      email: 'b@example.com',
      authProvider: 'google',
    );

    expect(controller.state.userId, 'account-b');
    expect(controller.state.entitlementTier, UserTier.personalPremium);
    expect(controller.state.entitlementSource, EntitlementSource.cachedServer);
    expect(controller.state.bootstrapStatus, BootstrapStatus.idle);
    expect(controller.state.lastBootstrapAt, isNull);
    expect(controller.state.lastSyncAt, isNull);
  });

  for (final transition in ['switch', 'sign out', 'delete account']) {
    test(
      '$transition preserves local Premium but requires new cloud verification after restart',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final database = LocalDb.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        SubscriptionAccountController open() => SubscriptionAccountController(
          database,
          prefs: prefs,
          isProduction: true,
        );
        final original = open();
        await original.cacheAuthenticatedIdentity(
          userId: 'account-a',
          email: null,
          authProvider: 'google',
        );
        final renewal = DateTime.now().toUtc().add(const Duration(days: 10));
        await original.applyServerVerifiedEntitlement(
          UserTier.personalPremium,
          userId: 'account-a',
          periodEndsAt: renewal,
        );
        if (transition == 'sign out') {
          await original.signOutIdentity();
        } else if (transition == 'delete account') {
          await original.resetAfterAccountDeletion(
            preserveStoreEntitlement: true,
          );
        }
        await original.cacheAuthenticatedIdentity(
          userId: 'account-b',
          email: null,
          authProvider: 'google',
        );
        expect(
          original.state.entitlementSource,
          EntitlementSource.cachedServer,
        );
        original.dispose();

        final restarted = open();
        addTearDown(restarted.dispose);
        await restarted.whenLoaded;
        // Simulate an unavailable server, then a late reply from A. Neither
        // result may unlock B's backup or remove local access and history.
        expect(await restarted.refreshServerVerifiedEntitlement(), isFalse);
        expect(
          await restarted.applyServerVerifiedEntitlement(
            UserTier.personalPremium,
            userId: 'account-a',
          ),
          isFalse,
        );
        expect(restarted.state.userId, 'account-b');
        expect(restarted.state.entitlementTier, UserTier.personalPremium);
        expect(
          restarted.state.entitlementStatus,
          EntitlementStatus.personalPremium,
        );
        expect(restarted.state.entitlementPeriodEndsAt, renewal);
        expect(
          restarted.state.entitlementSource,
          EntitlementSource.cachedServer,
        );
        expect(
          await restarted.applyServerVerifiedEntitlement(
            UserTier.personalPremium,
            userId: 'account-b',
            periodEndsAt: renewal,
          ),
          isTrue,
        );
        expect(
          restarted.state.entitlementSource,
          EntitlementSource.serverVerified,
        );
      },
    );
  }
}

SubscriptionAccountState _accountState({
  required String userId,
  required DateTime bootstrappedAt,
  required DateTime syncedAt,
}) {
  return SubscriptionAccountState(
    entitlementTier: UserTier.personalPremium,
    pendingTier: null,
    bootstrapStatus: BootstrapStatus.ready,
    userId: userId,
    email: '$userId@example.com',
    authProvider: 'google',
    lastBootstrapAt: bootstrappedAt,
    lastSyncAt: syncedAt,
    lastSyncError: null,
    entitlementStatus: EntitlementStatus.personalPremium,
    entitlementSource: EntitlementSource.serverVerified,
  );
}

class _TestSubscriptionAccountController extends SubscriptionAccountController {
  _TestSubscriptionAccountController(
    super.db,
    SubscriptionAccountState initialState,
  ) : super(loadOnInit: false) {
    state = initialState;
  }
}
