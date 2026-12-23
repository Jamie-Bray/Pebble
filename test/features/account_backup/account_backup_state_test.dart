import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import 'package:pebble_routines/core/database/local_db.dart';
import 'package:pebble_routines/data/remote/remote_routine_data_source.dart';
import 'package:pebble_routines/data/remote/remote_routine_reminder_data_source.dart';
import 'package:pebble_routines/data/remote/remote_routine_run_data_source.dart';
import 'package:pebble_routines/data/remote/remote_routine_session_data_source.dart';
import 'package:pebble_routines/data/repositories/routine_repository.dart';
import 'package:pebble_routines/features/account_backup/providers/account_profile_presentation_provider.dart';
import 'package:pebble_routines/features/account_backup/providers/account_status_mapper.dart';
import 'package:pebble_routines/features/account_backup/providers/account_backup_ui_provider.dart';
import 'package:pebble_routines/features/account_backup/providers/backup_dashboard_presentation_provider.dart';
import 'package:pebble_routines/features/account_backup/ui/account_hub_screen.dart';
import 'package:pebble_routines/features/account_backup/ui/cloud_backup_screen.dart';
import 'package:pebble_routines/features/auth/providers/auth_state_provider.dart';
import 'package:pebble_routines/features/routines/execution/data/models/routine_session.dart';
import 'package:pebble_routines/features/routines/execution/data/services/routine_session_proof_storage.dart';
import 'package:pebble_routines/features/subscription/data/fair_use_policy.dart';
import 'package:pebble_routines/features/subscription/data/models/cloud_access_state.dart';
import 'package:pebble_routines/features/subscription/data/models/subscription_account_state.dart';
import 'package:pebble_routines/features/subscription/data/purchase_repository.dart';
import 'package:pebble_routines/features/subscription/providers/cloud_backup_consent_provider.dart';
import 'package:pebble_routines/features/subscription/domain/user_tier.dart';
import 'package:pebble_routines/features/subscription/providers/cloud_access_provider.dart';
import 'package:pebble_routines/features/subscription/providers/subscription_provider.dart';
import 'package:pebble_routines/features/settings/data/player_settings_provider.dart';
import 'package:pebble_routines/features/sync/cloud_restore_coordinator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pebble_routines/features/sync/cloud_sync_coordinator.dart';
import 'package:pebble_routines/features/sync/sync_outbox_repository.dart';

class _TestSubscriptionAccountController extends SubscriptionAccountController {
  _TestSubscriptionAccountController(
    super.db,
    SubscriptionAccountState initialState,
  ) : super(loadOnInit: false) {
    state = initialState;
  }
}

class _UiHarness {
  const _UiHarness({required this.container, required this.database});

  final ProviderContainer container;
  final LocalDb database;
}

class _ThrowingRestoreCoordinator implements CloudRestoreCoordinator {
  @override
  Future<void> bootstrapAndMerge(String ownerUserId) async {
    throw Exception('remote merge failed');
  }
}

class _ThrowingManualSync implements CloudSyncCoordinator {
  int attempts = 0;

  @override
  Future<ManualSyncResult> runManualSync() async {
    attempts++;
    throw StateError('private path');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProofStorage implements RoutineSessionProofStorage {
  @override
  Future<void> enforceRetentionPolicy({required bool isPremium}) async {}

  @override
  Future<void> deleteSessionProofs(String sessionId) async {}

  @override
  Future<void> deleteStoredProof(String storedPath) async {}

  @override
  Future<void> deleteProofAsset(RoutineSessionProofAsset asset) async {}

  @override
  Future<RoutineSessionProofAsset> persistCapturedProof({
    required String sessionId,
    required String sourcePath,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<File?> resolveStoredFile(String storedPath) async => null;

  @override
  Future<File?> resolveProofAssetFile(RoutineSessionProofAsset asset) async =>
      null;

  @override
  Future<String> resolveStoredPath(String storedPath) async => storedPath;

  @override
  Future<RoutineSessionProofAsset> uploadProofAsset({
    required RoutineSessionProofAsset asset,
    required String ownerUserId,
    required String entityType,
    required String entityId,
  }) async {
    return asset;
  }
}

class _OfflineRoutineDataSource extends RemoteRoutineDataSource {
  _OfflineRoutineDataSource() : super(null);

  @override
  Future<void> upsert(Map<String, dynamic> payload) {
    throw const SocketException('offline');
  }
}

class _RejectedRoutineDataSource extends RemoteRoutineDataSource {
  _RejectedRoutineDataSource() : super(null);

  @override
  Future<void> upsert(Map<String, dynamic> payload) {
    throw StateError('new row violates row-level security policy');
  }
}

class _CapturingRoutineDataSource extends RemoteRoutineDataSource {
  _CapturingRoutineDataSource() : super(null);

  final List<Map<String, dynamic>> upserts = [];

  @override
  Future<void> upsert(Map<String, dynamic> payload) async {
    upserts.add(Map<String, dynamic>.from(payload));
  }
}

class _CapturingReminderDataSource extends RemoteRoutineReminderDataSource {
  _CapturingReminderDataSource() : super(null);

  final List<Map<String, dynamic>> upserts = [];

  @override
  Future<void> upsert(Map<String, dynamic> payload) async {
    upserts.add(Map<String, dynamic>.from(payload));
  }
}

class _CapturingRunDataSource extends RemoteRoutineRunDataSource {
  _CapturingRunDataSource() : super(null);

  final List<Map<String, dynamic>> upserts = [];

  @override
  Future<void> upsert(Map<String, dynamic> payload) async {
    upserts.add(Map<String, dynamic>.from(payload));
  }
}

class _AccountTestPurchaseRepository extends ChangeNotifier
    implements PurchaseRepository {
  @override
  bool get isLoadingProducts => false;

  @override
  Future<void> retryLoadProducts() async {}
  @override
  bool get isPurchaseAvailable => true;

  @override
  bool get billingAvailable => true;

  @override
  DateTime? get lastPurchaseCheckAt => DateTime.utc(2026, 5, 26);

  @override
  Set<String> get loadedProductIds => {PebbleProductIds.personalPremium};

  @override
  String? get manageSubscriptionsUrl =>
      'https://play.google.com/store/account/subscriptions';

  @override
  List<PremiumProduct> get personalPremiumProducts =>
      getPlaceholderPremiumCatalog(isPurchasable: true);

  @override
  String? get unavailableReason => null;

  @override
  Future<PurchaseResult> purchasePersonalPremium(BillingPlan plan) async {
    return PurchaseResult(
      tier: UserTier.personalPremium,
      plan: plan,
      requiresSignIn: false,
      message: 'Welcome to Personal Premium.',
    );
  }

  @override
  Future<PurchaseResult> restorePurchases() async {
    return const PurchaseResult(
      tier: UserTier.personalPremium,
      plan: BillingPlan.monthly,
      requiresSignIn: false,
      message: 'Premium restored.',
    );
  }

  @override
  Future<void> syncPurchasesSilently({
    bool waitForServerMirror = false,
  }) async {}

  @override
  Future<void> logOut() async {}
}

class _UnavailableAccountTestPurchaseRepository
    extends _AccountTestPurchaseRepository {
  @override
  bool get isPurchaseAvailable => false;

  @override
  bool get billingAvailable => false;

  @override
  List<PremiumProduct> get personalPremiumProducts =>
      getPlaceholderPremiumCatalog(isPurchasable: false);

  @override
  String? get unavailableReason => 'Store is not ready yet.';
}

_UiHarness _buildUiContainer({
  required AuthSessionSummary auth,
  StateProvider<AuthSessionSummary>? liveSession,
  required EntitlementState entitlement,
  required PersonalCloudAccessState cloudAccess,
  required SubscriptionAccountState account,
  required int pendingCount,
  PurchaseRepository? purchaseRepository,
  CloudSyncRuntimeState runtime = const CloudSyncRuntimeState.idle(),
  ProofMediaFairUseState fairUseState = const ProofMediaFairUseState(
    activeCloudBytes: 0,
    storageLimitBytes: ProofMediaFairUsePolicy.storageLimitBytes,
    uploadsThisPeriod: 0,
    monthlyUploadLimit: ProofMediaFairUsePolicy.monthlyUploadLimit,
  ),
  List<Override> extraOverrides = const [],
}) {
  final database = LocalDb.forTesting(NativeDatabase.memory());
  return _UiHarness(
    database: database,
    container: ProviderContainer(
      overrides: [
        localDbProvider.overrideWithValue(database),
        if (liveSession == null)
          authSessionProvider.overrideWithValue(auth)
        else
          authSessionProvider.overrideWith((ref) => ref.watch(liveSession)),
        entitlementStateProvider.overrideWithValue(entitlement),
        personalCloudAccessProvider.overrideWithValue(cloudAccess),
        cloudBackupConsentStateProvider.overrideWithValue(
          const CloudBackupConsentState(
            isLoading: false,
            record: null,
            lastError: null,
            isRemoteConfirmed: false,
          ),
        ),
        subscriptionAccountControllerProvider.overrideWith(
          (ref) => _TestSubscriptionAccountController(database, account),
        ),
        syncOutboxCountProvider.overrideWith(
          (ref) => Stream.value(pendingCount),
        ),
        cloudSyncRuntimeStateProvider.overrideWith((ref) => runtime),
        proofMediaFairUseStateProvider.overrideWith(
          (ref) async => fairUseState,
        ),
        purchaseRepositoryProvider.overrideWith(
          (ref) => purchaseRepository ?? _AccountTestPurchaseRepository(),
        ),
        ...extraOverrides,
      ],
    ),
  );
}

Routine _buildRoutine({String? ownerUserId}) {
  return Routine(
    id: 1,
    title: 'Close down',
    stepsJson: jsonEncode(const []),
    createdAt: DateTime(2026, 1, 1),
    emoji: null,
    colorHex: null,
    isPinned: false,
    pinnedAt: null,
    reminderDay: null,
    reminderTime: null,
    version: 1,
    updatedAt: DateTime(2026, 1, 1),
    cloudId: null,
    ownerUserId: ownerUserId,
    syncStatus: 'localOnly',
    lastSyncedAt: null,
  );
}

Future<void> _primeUiState(ProviderContainer container) async {
  await container.read(syncOutboxCountProvider.future);
  await container.read(proofMediaFairUseStateProvider.future);
}

List<String> _chipValues(AccountStatusPresentation presentation) {
  return presentation.limitChips.map((chip) => chip.value).toList();
}

Future<void> _pumpAccountWidget(
  WidgetTester tester,
  _UiHarness harness,
  Widget child,
) async {
  tester.view.physicalSize = const Size(430, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: MaterialApp(theme: ThemeData(useMaterial3: true), home: child),
    ),
  );
  await tester.pumpAndSettle();
}

Future<GoRouter> _pumpAccountRouter(
  WidgetTester tester,
  _UiHarness harness, {
  required String initialLocation,
}) async {
  tester.view.physicalSize = const Size(430, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/account-hub',
        builder: (context, state) => const AccountHubScreen(),
      ),
      GoRoute(
        path: '/cloud-backup',
        builder: (context, state) => const CloudBackupScreen(),
      ),
      GoRoute(
        path: '/sign-in',
        builder: (context, state) => const Scaffold(body: Text('Sign in')),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: MaterialApp.router(
        theme: ThemeData(useMaterial3: true),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Account & Backup derived state', () {
    test('free signed out stays quiet and local-only', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: false,
          userId: null,
          email: null,
          provider: null,
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalFree,
          source: EntitlementSource.localCache,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.offFree,
          label: 'Cloud backup is off',
          detail: 'Local only.',
        ),
        account: const SubscriptionAccountState.initial(),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final chip = harness.container.read(accountBackupChipStateProvider);
      final ui = harness.container.read(accountBackupUiStateProvider);

      expect(chip.show, isTrue);
      expect(chip.label, 'Backup off');
      expect(chip.tone, AccountBackupChipTone.neutral);
      expect(
        ui.backupSummary,
        'Pebble works without an account. Your routines are saved on this phone.',
      );
      expect(ui.accountActionLabel, 'Restore Premium');
      expect(ui.planActionLabel, 'Upgrade');
    });

    test('account card shows free plan facts without sign-in CTA', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: false,
          userId: null,
          email: null,
          provider: null,
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalFree,
          source: EntitlementSource.localCache,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.offFree,
          label: 'Cloud backup is off',
          detail: 'Local only.',
        ),
        account: const SubscriptionAccountState.initial(),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final presentation = harness.container.read(
        accountStatusPresentationProvider,
      );

      expect(presentation.planLabel, 'Free plan');
      expect(_chipValues(presentation), ['48h', '2', '10']);
      expect(presentation.primaryAction, AccountStatusAction.startPremium);
      expect(presentation.secondaryAction, AccountStatusAction.restorePurchase);
    });

    test(
      'signed-out store unavailable state explains missing Premium',
      () async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: false,
            userId: null,
            email: null,
            provider: null,
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalFree,
            source: EntitlementSource.localCache,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.offFree,
            label: 'Cloud backup is off',
            detail: 'Local only.',
          ),
          account: const SubscriptionAccountState.initial(),
          pendingCount: 0,
          purchaseRepository: _UnavailableAccountTestPurchaseRepository(),
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        final presentation = harness.container.read(
          accountStatusPresentationProvider,
        );

        expect(presentation.title, 'Premium isn\'t available yet');
        expect(presentation.body, 'Store is not ready yet.');
        expect(presentation.primaryAction, AccountStatusAction.none);
        expect(presentation.secondaryAction, AccountStatusAction.none);
      },
    );

    test('account card shows paid signed-out plan facts', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: false,
          userId: null,
          email: null,
          provider: null,
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.revenueCat,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.pausedSignedOut,
          label: 'Backup is paused',
          detail: 'Sign in again.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.revenueCat,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final presentation = harness.container.read(
        accountStatusPresentationProvider,
      );

      expect(presentation.planLabel, 'Premium active');
      expect(presentation.title, 'Premium is on this phone');
      expect(_chipValues(presentation), ['21 days', 'Unlimited', 'Unlimited']);
      expect(presentation.primaryAction, AccountStatusAction.signIn);
    });

    test('paid signed in healthy stays quiet with active backup', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.googlePlay,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementSource: EntitlementSource.googlePlay,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final chip = harness.container.read(accountBackupChipStateProvider);
      final ui = harness.container.read(accountBackupUiStateProvider);

      expect(chip.show, isTrue);
      expect(chip.label, 'Backup on');
      expect(chip.tone, AccountBackupChipTone.positive);
      expect(ui.backupSummary, 'Your routines are backed up.');
      expect(ui.backupDetail, 'All caught up');
      expect(ui.backupPrimaryActionLabel, 'Refresh status');
    });

    test('account card shows fully active Premium plan facts', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final presentation = harness.container.read(
        accountStatusPresentationProvider,
      );

      expect(presentation.planLabel, 'Premium active');
      expect(presentation.title, 'Backup is on');
      expect(_chipValues(presentation), ['21 days', 'Unlimited', 'Unlimited']);
      expect(presentation.secondaryAction, AccountStatusAction.managePlan);
    });

    test('account profile provider maps signed-in Premium account', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: DateTime.now().subtract(const Duration(minutes: 10)),
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final profile = harness.container.read(
        accountProfilePresentationProvider,
      );

      expect(profile.identityLabel, 'jamie@example.com');
      expect(profile.providerLabel, 'Google');
      expect(profile.planName, 'Personal Premium');
      expect(profile.canManagePlan, isTrue);
    });

    test(
      'backup dashboard maps consent-required state to enable action',
      () async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-1',
            email: 'jamie@example.com',
            provider: 'google',
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalPremium,
            source: EntitlementSource.serverVerified,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
            status: EntitlementStatus.personalPremium,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.consentRequired,
            label: 'Review cloud backup',
            detail: 'Consent needed.',
          ),
          account: const SubscriptionAccountState(
            entitlementTier: UserTier.personalPremium,
            entitlementStatus: EntitlementStatus.personalPremium,
            entitlementSource: EntitlementSource.serverVerified,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.idle,
            userId: 'user-1',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: null,
          ),
          pendingCount: 0,
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        final dashboard = harness.container.read(
          backupDashboardPresentationProvider,
        );

        expect(dashboard.statusLabel, 'Ready to turn on');
        expect(dashboard.primaryAction, BackupDashboardAction.turnOnBackup);
        expect(dashboard.primaryActionLabel, 'Turn on backup');
        expect(dashboard.backupSwitchValue, isFalse);
        expect(dashboard.needsAttention, isTrue);
        expect(dashboard.setupSteps.map((step) => step.label), [
          'Get Premium',
          'Sign in',
          'Turn on backup',
        ]);
        expect(dashboard.setupSteps.map((step) => step.state), [
          BackupSetupStepState.done,
          BackupSetupStepState.done,
          BackupSetupStepState.current,
        ]);
      },
    );

    test('backup dashboard maps active backup to manual sync action', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final dashboard = harness.container.read(
        backupDashboardPresentationProvider,
      );

      expect(dashboard.statusLabel, 'Backup is on');
      expect(dashboard.primaryAction, BackupDashboardAction.backUpNow);
      expect(dashboard.primaryActionLabel, 'Back up now');
      expect(dashboard.showManualSync, isTrue);
      expect(dashboard.manualSyncEnabled, isTrue);
      expect(dashboard.backupSwitchValue, isTrue);
      expect(dashboard.needsAttention, isFalse);
    });

    test('backup dashboard maps verification failure to retry path', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.revenueCat,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.verificationFailed,
          label: 'Backup setup failed',
          detail: 'Could not verify.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.revenueCat,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.idle,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
          entitlementError: 'Couldn\'t finish backup setup',
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final dashboard = harness.container.read(
        backupDashboardPresentationProvider,
      );

      expect(dashboard.statusLabel, 'Couldn\'t finish backup setup');
      expect(dashboard.primaryAction, BackupDashboardAction.tryAgain);
      expect(dashboard.primaryActionLabel, 'Try again');
      expect(dashboard.needsAttention, isTrue);
    });

    test('backup dashboard maps ownership block to explicit choices', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-2',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.accountSwitchBlocked,
          label: 'Backup blocked',
          detail: 'Review needed.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.error,
          userId: 'user-2',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: 'Some Pebble data belongs to another account.',
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final dashboard = harness.container.read(
        backupDashboardPresentationProvider,
      );

      expect(dashboard.showOwnershipMismatch, isTrue);
      expect(dashboard.primaryAction, BackupDashboardAction.useCurrentAccount);
      expect(dashboard.primaryActionLabel, 'Use this account');
      expect(dashboard.secondaryAction, BackupDashboardAction.keepBackupOff);
      expect(dashboard.secondaryActionLabel, 'Keep backup off');
    });

    test('paid signed in requires consent before cloud upload', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.googlePlay,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.consentRequired,
          label: 'Review cloud backup',
          detail: 'Consent needed.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementSource: EntitlementSource.googlePlay,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.idle,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final chip = harness.container.read(accountBackupChipStateProvider);
      final ui = harness.container.read(accountBackupUiStateProvider);

      expect(chip.show, isTrue);
      expect(chip.label, 'Set up backup');
      expect(chip.tone, AccountBackupChipTone.attention);
      expect(ui.backupSummary, 'Backup is ready to turn on.');
      expect(ui.backupPrimaryActionLabel, 'Review and enable');
    });

    test('paid signed out shows paused state without implying loss', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: false,
          userId: null,
          email: null,
          provider: null,
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.googlePlay,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.pausedSignedOut,
          label: 'Backup is paused',
          detail: 'Sign in again.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementSource: EntitlementSource.googlePlay,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final chip = harness.container.read(accountBackupChipStateProvider);
      final ui = harness.container.read(accountBackupUiStateProvider);

      expect(chip.show, isTrue);
      expect(chip.label, 'Sign in to back up');
      expect(chip.tone, AccountBackupChipTone.neutral);
      expect(ui.backupSummary, 'Sign in again and backup will carry on.');
      expect(ui.backupDetail, 'Sign in again and backup will carry on.');
    });

    test(
      'offline pending explains that backup exists but sync is waiting',
      () async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-1',
            email: 'jamie@example.com',
            provider: 'google',
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalPremium,
            source: EntitlementSource.googlePlay,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.available,
            label: 'Backup is up to date',
            detail: 'Ready.',
          ),
          account: const SubscriptionAccountState(
            entitlementTier: UserTier.personalPremium,
            entitlementSource: EntitlementSource.googlePlay,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.error,
            userId: 'user-1',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: 'offline',
          ),
          pendingCount: 3,
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        final chip = harness.container.read(accountBackupChipStateProvider);
        final ui = harness.container.read(accountBackupUiStateProvider);

        expect(chip.show, isTrue);
        expect(chip.label, '3 waiting');
        expect(chip.tone, AccountBackupChipTone.neutral);
        expect(ui.backupSummary, 'Waiting for internet');
        expect(ui.backupPrimaryActionLabel, 'Refresh status');
      },
    );

    test('active syncing shows syncing chip instead of retry CTA', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.googlePlay,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementSource: EntitlementSource.googlePlay,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 4,
        runtime: const CloudSyncRuntimeState(
          isRunning: true,
          pendingCount: 4,
          nextRetryAt: null,
        ),
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final chip = harness.container.read(accountBackupChipStateProvider);
      final ui = harness.container.read(accountBackupUiStateProvider);

      expect(chip.show, isTrue);
      expect(chip.label, 'Backing up...');
      expect(chip.tone, AccountBackupChipTone.positive);
      expect(ui.backupSummary, 'Saving your latest changes');
      expect(ui.backupDetail, '4 changes waiting to back up');
    });

    test('idle backup checks do not claim a backup job is running', () async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.googlePlay,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.syncing,
          label: 'Checking backup',
          detail:
              'Premium is active. Pebble is checking backup for this account.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementSource: EntitlementSource.googlePlay,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.idle,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
        runtime: const CloudSyncRuntimeState(
          isRunning: false,
          pendingCount: 0,
          nextRetryAt: null,
        ),
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      final dashboard = harness.container.read(
        backupDashboardPresentationProvider,
      );
      final chip = harness.container.read(accountBackupChipStateProvider);

      expect(dashboard.statusLabel, 'Checking backup');
      expect(dashboard.statusLabel, isNot('Backing up now'));
      expect(dashboard.tone, BackupDashboardTone.neutral);
      expect(chip.label, 'Checking backup');
      expect(chip.tone, AccountBackupChipTone.neutral);
    });

    test(
      'retry-scheduled error offers sync now without implying cancellation',
      () async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-1',
            email: 'jamie@example.com',
            provider: 'google',
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalPremium,
            source: EntitlementSource.googlePlay,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.error,
            label: 'Needs attention',
            detail: 'Sync problem.',
          ),
          account: const SubscriptionAccountState(
            entitlementTier: UserTier.personalPremium,
            entitlementSource: EntitlementSource.googlePlay,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.error,
            userId: 'user-1',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: 'server error',
          ),
          pendingCount: 2,
          runtime: CloudSyncRuntimeState(
            isRunning: false,
            pendingCount: 2,
            nextRetryAt: DateTime.now().add(const Duration(minutes: 1)),
          ),
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        final chip = harness.container.read(accountBackupChipStateProvider);
        final ui = harness.container.read(accountBackupUiStateProvider);

        expect(chip.show, isTrue);
        expect(chip.label, 'Needs attention');
        expect(chip.tone, AccountBackupChipTone.attention);
        expect(ui.backupSummary, 'The last backup didn\'t finish.');
        expect(
          ui.backupDetail,
          anyOf(
            '2 changes waiting to back up',
            'Pebble will try again soon. You can also try now.',
          ),
        );
      },
    );

    test(
      'full proof photo storage shows account attention without blocking routine sync',
      () async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-1',
            email: 'jamie@example.com',
            provider: 'google',
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalPremium,
            source: EntitlementSource.googlePlay,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.available,
            label: 'Backup is up to date',
            detail: 'Ready.',
          ),
          account: const SubscriptionAccountState(
            entitlementTier: UserTier.personalPremium,
            entitlementSource: EntitlementSource.googlePlay,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.ready,
            userId: 'user-1',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: null,
          ),
          pendingCount: 0,
          fairUseState: const ProofMediaFairUseState(
            activeCloudBytes: ProofMediaFairUsePolicy.storageLimitBytes,
            storageLimitBytes: ProofMediaFairUsePolicy.storageLimitBytes,
            uploadsThisPeriod: 50,
            monthlyUploadLimit: ProofMediaFairUsePolicy.monthlyUploadLimit,
          ),
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        final chip = harness.container.read(accountBackupChipStateProvider);
        final ui = harness.container.read(accountBackupUiStateProvider);

        expect(chip.show, isTrue);
        expect(chip.label, 'Photo storage full');
        expect(chip.tone, AccountBackupChipTone.attention);
        expect(
          ui.backupDetail,
          'Photo storage full. Routine backup still works.',
        );
      },
    );
  });

  group('Account and cloud backup screens', () {
    testWidgets('/account-hub shows identity, plan, and billing only', (
      tester,
    ) async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      await _pumpAccountWidget(tester, harness, const AccountHubScreen());

      expect(find.text('jamie@example.com'), findsOneWidget);
      expect(find.textContaining('Personal Premium'), findsOneWidget);
      // Backup lives on its own screen; the account page links to it with
      // its current status.
      expect(find.text('Backup'), findsOneWidget);
      expect(find.text('Sign in'), findsNothing);
      expect(find.text('Restore purchase'), findsOneWidget);
      expect(find.text('Manage subscription'), findsOneWidget);
      expect(find.text('Use this account'), findsNothing);
      expect(find.text(cloudBackupConsentText), findsNothing);
    });

    testWidgets('/account-hub signed out always offers Sign in', (
      tester,
    ) async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: false,
          userId: null,
          email: null,
          provider: null,
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalFree,
          source: EntitlementSource.localCache,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.offFree,
          label: 'Backup is off',
          detail: 'Saved on this phone.',
        ),
        account: const SubscriptionAccountState.initial(),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);
      final router = await _pumpAccountRouter(
        tester,
        harness,
        initialLocation: '/account-hub',
      );
      addTearDown(router.dispose);

      expect(tester.takeException(), isNull);
      expect(find.text('Free plan'), findsOneWidget);
      expect(find.text('Already have Premium?'), findsOneWidget);
      expect(find.text('Restore purchase'), findsOneWidget);
      expect(find.text('Backup'), findsOneWidget);

      final signIn = find.widgetWithText(OutlinedButton, 'Sign in');
      await tester.ensureVisible(signIn);
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Your account'), findsNothing);
    });

    testWidgets('/account-hub shows the Premium period end date', (
      tester,
    ) async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'apple',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'apple',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
          entitlementPeriodEndsAt: DateTime(2026, 10, 26, 12),
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      await _pumpAccountWidget(tester, harness, const AccountHubScreen());

      expect(find.text('Personal Premium'), findsOneWidget);
      expect(find.text('Signed in with Apple'), findsOneWidget);
      expect(
        find.textContaining('Current period ends 26 October 2026'),
        findsOneWidget,
      );
      expect(find.text('Manage subscription'), findsOneWidget);
      expect(find.text('Already have Premium?'), findsNothing);
    });

    testWidgets(
      '/account-hub after a lapse keeps sign-out, restore and delete, and '
      'says honestly what happens to history',
      (tester) async {
        final noticedAt = DateTime.now().subtract(const Duration(days: 2));
        const original = AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        );
        final session = StateProvider<AuthSessionSummary>((ref) => original);
        final harness = _buildUiContainer(
          auth: original,
          liveSession: session,
          entitlement: const EntitlementState(
            personalTier: UserTier.personalFree,
            source: EntitlementSource.revenueCat,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
            status: EntitlementStatus.expired,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.expiredGrace,
            label: 'Backup is off',
            detail: 'Premium ended.',
          ),
          account: SubscriptionAccountState(
            entitlementTier: UserTier.personalFree,
            entitlementStatus: EntitlementStatus.expired,
            entitlementSource: EntitlementSource.revenueCat,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.idle,
            userId: 'user-1',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: null,
            entitlementExpiredAt: noticedAt,
            entitlementLapseNoticedAt: noticedAt,
          ),
          pendingCount: 0,
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        await _pumpAccountWidget(tester, harness, const AccountHubScreen());

        expect(find.text('Renew Premium'), findsOneWidget);
        expect(find.textContaining('you can see all 21 days'), findsWidgets);
        expect(find.textContaining('is locked'), findsNothing);
        expect(
          find.textContaining(
            'Earlier checks stay on this phone for up to 21 days',
          ),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Delete account'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Restore purchase'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);

        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete account'));
        await tester.pumpAndSettle();
        expect(
          find.text('Local routines on this phone stay here.'),
          findsOneWidget,
        );
        expect(find.textContaining('this does not cancel it'), findsOneWidget);

        // A confirmation left open for the first account cannot delete another.
        harness.container
            .read(session.notifier)
            .state = const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-2',
          email: 'other@example.com',
          provider: 'google',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete account').last);
        await tester.pumpAndSettle();
        expect(find.text('Account changed'), findsOneWidget);
      },
    );

    testWidgets('/cloud-backup lets a signed-out free user sign in', (
      tester,
    ) async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: false,
          userId: null,
          email: null,
          provider: null,
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalFree,
          source: EntitlementSource.localCache,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.offFree,
          label: 'Backup is off',
          detail: 'Saved on this phone.',
        ),
        account: const SubscriptionAccountState.initial(),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);
      final router = await _pumpAccountRouter(
        tester,
        harness,
        initialLocation: '/cloud-backup',
      );
      addTearDown(router.dispose);

      expect(find.text('Get Premium first.'), findsNothing);
      expect(find.text('Get Premium'), findsWidgets);
      final signIn = find.text('Already have Premium? Sign in');
      expect(signIn, findsOneWidget);
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets(
      '/account-hub keeps ownership choices out of the account page',
      (tester) async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-2',
            email: 'jamie@example.com',
            provider: 'google',
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalPremium,
            source: EntitlementSource.serverVerified,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
            status: EntitlementStatus.personalPremium,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.accountSwitchBlocked,
            label: 'Backup blocked',
            detail: 'Review needed.',
          ),
          account: const SubscriptionAccountState(
            entitlementTier: UserTier.personalPremium,
            entitlementStatus: EntitlementStatus.personalPremium,
            entitlementSource: EntitlementSource.serverVerified,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.error,
            userId: 'user-2',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: 'Some Pebble data belongs to another account.',
          ),
          pendingCount: 0,
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        await _pumpAccountWidget(tester, harness, const AccountHubScreen());

        // Only a link row to the Backup screen, no ownership choices here.
        expect(find.text('Backup'), findsOneWidget);
        expect(find.text('Choose'), findsNothing);
        expect(find.text('Use this account'), findsNothing);
        expect(find.text('Keep backup off'), findsNothing);
        expect(find.text(cloudBackupConsentText), findsNothing);
      },
    );

    testWidgets(
      '/cloud-backup opens consent sheet from consent-required state',
      (tester) async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-1',
            email: 'jamie@example.com',
            provider: 'google',
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalPremium,
            source: EntitlementSource.serverVerified,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
            status: EntitlementStatus.personalPremium,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.consentRequired,
            label: 'Review cloud backup',
            detail: 'Consent needed.',
          ),
          account: const SubscriptionAccountState(
            entitlementTier: UserTier.personalPremium,
            entitlementStatus: EntitlementStatus.personalPremium,
            entitlementSource: EntitlementSource.serverVerified,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.idle,
            userId: 'user-1',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: null,
          ),
          pendingCount: 0,
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        await _pumpAccountWidget(tester, harness, const CloudBackupScreen());

        expect(find.text('Backup off'), findsOneWidget);
        expect(find.text('Turn on backup'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('backup_card_action')));
        await tester.pumpAndSettle();

        // One tap agrees: the recorded statement sits right above the button.
        expect(find.text(cloudBackupConsentText), findsOneWidget);
        expect(find.byType(Checkbox), findsNothing);
      },
    );

    testWidgets(
      '/cloud-backup offers the turn-on sheet by itself right after sign-in',
      (tester) async {
        final harness = _buildUiContainer(
          auth: const AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-1',
            email: 'jamie@example.com',
            provider: 'google',
          ),
          entitlement: const EntitlementState(
            personalTier: UserTier.personalPremium,
            source: EntitlementSource.serverVerified,
            lastCheckedAt: null,
            isRefreshing: false,
            lastError: null,
            status: EntitlementStatus.personalPremium,
          ),
          cloudAccess: const PersonalCloudAccessState(
            status: PersonalCloudAccessStatus.consentRequired,
            label: 'Review cloud backup',
            detail: 'Consent needed.',
          ),
          account: const SubscriptionAccountState(
            entitlementTier: UserTier.personalPremium,
            entitlementStatus: EntitlementStatus.personalPremium,
            entitlementSource: EntitlementSource.serverVerified,
            pendingTier: null,
            bootstrapStatus: BootstrapStatus.idle,
            userId: 'user-1',
            email: 'jamie@example.com',
            authProvider: 'google',
            lastBootstrapAt: null,
            lastSyncAt: null,
            lastSyncError: null,
          ),
          pendingCount: 0,
        );
        addTearDown(() async {
          harness.container.dispose();
          await harness.database.close();
        });
        await _primeUiState(harness.container);

        harness.container.read(backupTurnOnPromptProvider.notifier).state =
            true;
        await _pumpAccountWidget(tester, harness, const CloudBackupScreen());
        await tester.pumpAndSettle();

        // No tap needed: the sheet is already open, once.
        expect(find.text(cloudBackupConsentText), findsOneWidget);
        expect(harness.container.read(backupTurnOnPromptProvider), isFalse);
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(find.text(cloudBackupConsentText), findsNothing);
        expect(harness.container.read(backupTurnOnPromptProvider), isFalse);
        expect(
          harness.container.read(cloudBackupConsentStateProvider).isAccepted,
          isFalse,
        );

        // Premium alone does not mean this phone has an active backup.
        await _pumpAccountWidget(tester, harness, const AccountHubScreen());
        await tester.ensureVisible(find.text('Sign out'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Local routines stay on this phone.'),
          findsOneWidget,
        );
        expect(find.textContaining('Backup pauses until'), findsNothing);
      },
    );

    testWidgets('/cloud-backup keeps manual backup available after a failure', (
      tester,
    ) async {
      final sync = _ThrowingManualSync();
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
        extraOverrides: [cloudSyncCoordinatorProvider.overrideWithValue(sync)],
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      await _pumpAccountWidget(tester, harness, const CloudBackupScreen());

      expect(find.text('Backed up'), findsWidgets);
      expect(find.text('Back up now'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text("What's backed up"), findsOneWidget);

      for (var attempt = 1; attempt <= 2; attempt++) {
        await tester.tap(find.text('Back up now'));
        await tester.pumpAndSettle();
        expect(sync.attempts, attempt);
        expect(find.text("Couldn't finish backing up"), findsOneWidget);
        expect(find.textContaining('private path'), findsNothing);
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('/cloud-backup shows ownership mismatch choices only there', (
      tester,
    ) async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-2',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.accountSwitchBlocked,
          label: 'Backup blocked',
          detail: 'Review needed.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.error,
          userId: 'user-2',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: 'Some Pebble data belongs to another account.',
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);

      await _pumpAccountWidget(tester, harness, const CloudBackupScreen());

      expect(find.text('Which account should this phone use?'), findsOneWidget);
      expect(find.text('Use this account'), findsWidgets);
      expect(find.text('Keep backup off'), findsWidgets);
    });

    for (final changedAccount in [true, false]) {
      testWidgets(
        changedAccount
            ? 'changing accounts invalidates an open ownership confirmation'
            : 'failed bootstrap merge surfaces error state instead of stuck preparing',
        (tester) async {
          SharedPreferences.setMockInitialValues(const {});
          final prefs = await SharedPreferences.getInstance();
          const accountBeingReviewed = AuthSessionSummary(
            isSignedIn: true,
            userId: 'user-2',
            email: 'jamie@example.com',
            provider: 'google',
          );
          final session = StateProvider<AuthSessionSummary>(
            (ref) => accountBeingReviewed,
          );
          final harness = _buildUiContainer(
            auth: accountBeingReviewed,
            liveSession: session,
            entitlement: const EntitlementState(
              personalTier: UserTier.personalPremium,
              source: EntitlementSource.serverVerified,
              lastCheckedAt: null,
              isRefreshing: false,
              lastError: null,
              status: EntitlementStatus.personalPremium,
            ),
            cloudAccess: const PersonalCloudAccessState(
              status: PersonalCloudAccessStatus.accountSwitchBlocked,
              label: 'Backup blocked',
              detail: 'Review needed.',
            ),
            account: const SubscriptionAccountState(
              entitlementTier: UserTier.personalPremium,
              entitlementStatus: EntitlementStatus.personalPremium,
              entitlementSource: EntitlementSource.serverVerified,
              pendingTier: null,
              bootstrapStatus: BootstrapStatus.error,
              userId: 'user-2',
              email: 'jamie@example.com',
              authProvider: 'google',
              lastBootstrapAt: null,
              lastSyncAt: null,
              lastSyncError: 'Some Pebble data belongs to another account.',
            ),
            pendingCount: 0,
            extraOverrides: [
              cloudRestoreCoordinatorProvider.overrideWithValue(
                _ThrowingRestoreCoordinator(),
              ),
              sharedPreferencesProvider.overrideWithValue(prefs),
            ],
          );
          addTearDown(() async {
            harness.container.dispose();
            await harness.database.close();
          });
          await harness.database.routineDao.insertOrUpdateRoutine(
            _buildRoutine(ownerUserId: 'user-1'),
          );
          await _primeUiState(harness.container);

          await _pumpAccountWidget(tester, harness, const CloudBackupScreen());

          final mismatchButton = find.widgetWithText(
            FilledButton,
            'Use this account',
          );
          await tester.ensureVisible(mismatchButton.first);
          await tester.pumpAndSettle();
          await tester.tap(mismatchButton.first);
          await tester.pumpAndSettle();

          // Confirm in the ownership sheet.
          expect(find.text('Use this account for this phone?'), findsOneWidget);
          if (changedAccount) {
            harness.container
                .read(session.notifier)
                .state = const AuthSessionSummary(
              isSignedIn: true,
              userId: 'user-3',
              email: 'someone@example.com',
              provider: 'google',
            );
            await tester.pump();
          }
          await tester.tap(
            find.widgetWithText(FilledButton, 'Use this account').last,
          );
          await tester.pumpAndSettle();

          if (changedAccount) {
            final routines = await harness.database.routineDao.getAllRoutines();
            expect(routines.single.ownerUserId, 'user-1');
            expect(find.text('Account changed'), findsOneWidget);
            return;
          }
          final account = harness.container.read(
            subscriptionAccountControllerProvider,
          );
          expect(account.bootstrapStatus, BootstrapStatus.error);
          expect(account.lastSyncError, isNotNull);
          expect(find.text("Couldn't continue"), findsOneWidget);
        },
      );
    }

    testWidgets('cloud backup back button falls back to /account-hub', (
      tester,
    ) async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.consentRequired,
          label: 'Review cloud backup',
          detail: 'Consent needed.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.idle,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);
      final router = await _pumpAccountRouter(
        tester,
        harness,
        initialLocation: '/cloud-backup',
      );
      addTearDown(router.dispose);

      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Your account'), findsOneWidget);
      expect(find.textContaining('Personal Premium'), findsOneWidget);
    });

    testWidgets('cloud backup back button pops after normal navigation', (
      tester,
    ) async {
      final harness = _buildUiContainer(
        auth: const AuthSessionSummary(
          isSignedIn: true,
          userId: 'user-1',
          email: 'jamie@example.com',
          provider: 'google',
        ),
        entitlement: const EntitlementState(
          personalTier: UserTier.personalPremium,
          source: EntitlementSource.serverVerified,
          lastCheckedAt: null,
          isRefreshing: false,
          lastError: null,
          status: EntitlementStatus.personalPremium,
        ),
        cloudAccess: const PersonalCloudAccessState(
          status: PersonalCloudAccessStatus.available,
          label: 'Backup is up to date',
          detail: 'Ready.',
        ),
        account: const SubscriptionAccountState(
          entitlementTier: UserTier.personalPremium,
          entitlementStatus: EntitlementStatus.personalPremium,
          entitlementSource: EntitlementSource.serverVerified,
          pendingTier: null,
          bootstrapStatus: BootstrapStatus.ready,
          userId: 'user-1',
          email: 'jamie@example.com',
          authProvider: 'google',
          lastBootstrapAt: null,
          lastSyncAt: null,
          lastSyncError: null,
        ),
        pendingCount: 0,
      );
      addTearDown(() async {
        harness.container.dispose();
        await harness.database.close();
      });
      await _primeUiState(harness.container);
      final router = await _pumpAccountRouter(
        tester,
        harness,
        initialLocation: '/account-hub',
      );
      addTearDown(router.dispose);

      // Backup is reached from the Home chip these days, so navigate the
      // same way the chip does: a push onto the stack.
      unawaited(router.push('/cloud-backup'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('backup_status_card')), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Your account'), findsOneWidget);
      expect(find.textContaining('Personal Premium'), findsOneWidget);
    });
  });

  group('Manual sync results', () {
    late LocalDb database;
    late _FakeProofStorage proofStorage;
    late _CapturingRoutineDataSource routineDataSource;
    late _CapturingReminderDataSource reminderDataSource;
    late _CapturingRunDataSource runDataSource;

    setUp(() {
      database = LocalDb.forTesting(NativeDatabase.memory());
      proofStorage = _FakeProofStorage();
      routineDataSource = _CapturingRoutineDataSource();
      reminderDataSource = _CapturingReminderDataSource();
      runDataSource = _CapturingRunDataSource();
    });

    tearDown(() async {
      await database.close();
    });

    test('signed out manual sync explains the blocker', () async {
      final outbox = SyncOutboxRepositoryImpl(database);
      final container = ProviderContainer(
        overrides: [
          localDbProvider.overrideWithValue(database),
          syncOutboxRepositoryProvider.overrideWithValue(outbox),
          routineSessionProofStorageProvider.overrideWithValue(proofStorage),
          authSessionProvider.overrideWithValue(
            const AuthSessionSummary(
              isSignedIn: false,
              userId: null,
              email: null,
              provider: null,
            ),
          ),
          entitlementStateProvider.overrideWithValue(
            const EntitlementState(
              personalTier: UserTier.personalPremium,
              source: EntitlementSource.googlePlay,
              lastCheckedAt: null,
              isRefreshing: false,
              lastError: null,
            ),
          ),
          cloudAccessPolicyProvider.overrideWithValue(
            const CloudAccessPolicy(
              cachedOwnerUserId: 'user-1',
              personalCloudEnabled: false,
              canQueuePersonalSync: true,
              workspaceCloudEnabled: false,
              isSignedIn: false,
              isAccountSwitchBlocked: false,
            ),
          ),
          subscriptionAccountControllerProvider.overrideWith(
            (ref) => _TestSubscriptionAccountController(
              database,
              const SubscriptionAccountState(
                entitlementTier: UserTier.personalPremium,
                entitlementSource: EntitlementSource.googlePlay,
                pendingTier: null,
                bootstrapStatus: BootstrapStatus.ready,
                userId: 'user-1',
                email: 'jamie@example.com',
                authProvider: 'google',
                lastBootstrapAt: null,
                lastSyncAt: null,
                lastSyncError: null,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(cloudSyncCoordinatorProvider)
          .runManualSync();

      expect(result.type, ManualSyncResultType.blockedSignedOut);
      expect(result.message, 'Sign in again and backup will carry on.');
    });

    test('manual sync explains cloud backup consent blocker', () async {
      final outbox = SyncOutboxRepositoryImpl(database);
      final container = ProviderContainer(
        overrides: [
          localDbProvider.overrideWithValue(database),
          syncOutboxRepositoryProvider.overrideWithValue(outbox),
          routineSessionProofStorageProvider.overrideWithValue(proofStorage),
          authSessionProvider.overrideWithValue(
            const AuthSessionSummary(
              isSignedIn: true,
              userId: 'user-1',
              email: 'jamie@example.com',
              provider: 'google',
            ),
          ),
          entitlementStateProvider.overrideWithValue(
            const EntitlementState(
              personalTier: UserTier.personalPremium,
              source: EntitlementSource.googlePlay,
              lastCheckedAt: null,
              isRefreshing: false,
              lastError: null,
            ),
          ),
          personalCloudAccessProvider.overrideWithValue(
            const PersonalCloudAccessState(
              status: PersonalCloudAccessStatus.consentRequired,
              label: 'Review cloud backup',
              detail: 'Consent needed.',
            ),
          ),
          cloudAccessPolicyProvider.overrideWithValue(
            const CloudAccessPolicy(
              cachedOwnerUserId: 'user-1',
              personalCloudEnabled: false,
              canQueuePersonalSync: false,
              workspaceCloudEnabled: false,
              isSignedIn: true,
              isAccountSwitchBlocked: false,
            ),
          ),
          subscriptionAccountControllerProvider.overrideWith(
            (ref) => _TestSubscriptionAccountController(
              database,
              const SubscriptionAccountState(
                entitlementTier: UserTier.personalPremium,
                entitlementSource: EntitlementSource.googlePlay,
                pendingTier: null,
                bootstrapStatus: BootstrapStatus.idle,
                userId: 'user-1',
                email: 'jamie@example.com',
                authProvider: 'google',
                lastBootstrapAt: null,
                lastSyncAt: null,
                lastSyncError: null,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(cloudSyncCoordinatorProvider)
          .runManualSync();

      expect(result.type, ManualSyncResultType.blockedConsentRequired);
      expect(
        result.message,
        'Turn on backup before Pebble saves anything online.',
      );
    });

    test(
      'up-to-date manual sync reports success without generic error',
      () async {
        final outbox = SyncOutboxRepositoryImpl(database);
        final container = ProviderContainer(
          overrides: [
            localDbProvider.overrideWithValue(database),
            syncOutboxRepositoryProvider.overrideWithValue(outbox),
            routineSessionProofStorageProvider.overrideWithValue(proofStorage),
            authSessionProvider.overrideWithValue(
              const AuthSessionSummary(
                isSignedIn: true,
                userId: 'user-1',
                email: 'jamie@example.com',
                provider: 'google',
              ),
            ),
            entitlementStateProvider.overrideWithValue(
              const EntitlementState(
                personalTier: UserTier.personalPremium,
                source: EntitlementSource.googlePlay,
                lastCheckedAt: null,
                isRefreshing: false,
                lastError: null,
              ),
            ),
            cloudAccessPolicyProvider.overrideWithValue(
              const CloudAccessPolicy(
                cachedOwnerUserId: 'user-1',
                personalCloudEnabled: true,
                canQueuePersonalSync: true,
                workspaceCloudEnabled: false,
                isSignedIn: true,
                isAccountSwitchBlocked: false,
              ),
            ),
            subscriptionAccountControllerProvider.overrideWith(
              (ref) => _TestSubscriptionAccountController(
                database,
                const SubscriptionAccountState(
                  entitlementTier: UserTier.personalPremium,
                  entitlementSource: EntitlementSource.googlePlay,
                  pendingTier: null,
                  bootstrapStatus: BootstrapStatus.ready,
                  userId: 'user-1',
                  email: 'jamie@example.com',
                  authProvider: 'google',
                  lastBootstrapAt: null,
                  lastSyncAt: null,
                  lastSyncError: null,
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(cloudSyncCoordinatorProvider)
            .runManualSync();

        expect(result.type, ManualSyncResultType.noChanges);
        expect(result.message, 'Everything is up to date.');
      },
    );

    test(
      'manual sync catches up local routines that were never queued',
      () async {
        const ownerUserId = '11111111-1111-1111-1111-111111111111';
        // The id two devices would both have derived for "routine 1".
        final rowNumberDerivedId = const Uuid().v5(
          Namespace.url.value,
          'vix.pebble/$ownerUserId/routine/1',
        );
        await database.routineDao.insertOrUpdateRoutine(
          _buildRoutine(ownerUserId: ownerUserId),
        );

        final outbox = SyncOutboxRepositoryImpl(database);
        final container = ProviderContainer(
          overrides: [
            localDbProvider.overrideWithValue(database),
            syncOutboxRepositoryProvider.overrideWithValue(outbox),
            routineSessionProofStorageProvider.overrideWithValue(proofStorage),
            authSessionProvider.overrideWithValue(
              const AuthSessionSummary(
                isSignedIn: true,
                userId: ownerUserId,
                email: 'jamie@example.com',
                provider: 'google',
              ),
            ),
            entitlementStateProvider.overrideWithValue(
              const EntitlementState(
                personalTier: UserTier.personalPremium,
                source: EntitlementSource.googlePlay,
                lastCheckedAt: null,
                isRefreshing: false,
                lastError: null,
              ),
            ),
            cloudAccessPolicyProvider.overrideWithValue(
              const CloudAccessPolicy(
                cachedOwnerUserId: ownerUserId,
                personalCloudEnabled: true,
                canQueuePersonalSync: true,
                workspaceCloudEnabled: false,
                isSignedIn: true,
                isAccountSwitchBlocked: false,
              ),
            ),
            subscriptionAccountControllerProvider.overrideWith(
              (ref) => _TestSubscriptionAccountController(
                database,
                const SubscriptionAccountState(
                  entitlementTier: UserTier.personalPremium,
                  entitlementSource: EntitlementSource.googlePlay,
                  pendingTier: null,
                  bootstrapStatus: BootstrapStatus.ready,
                  userId: ownerUserId,
                  email: 'jamie@example.com',
                  authProvider: 'google',
                  lastBootstrapAt: null,
                  lastSyncAt: null,
                  lastSyncError: null,
                ),
              ),
            ),
            remoteRoutineDataSourceProvider.overrideWithValue(
              routineDataSource,
            ),
            remoteRoutineReminderDataSourceProvider.overrideWithValue(
              reminderDataSource,
            ),
            remoteRoutineRunDataSourceProvider.overrideWithValue(runDataSource),
            remoteRoutineSessionDataSourceProvider.overrideWithValue(
              RemoteRoutineSessionDataSource(null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(cloudSyncCoordinatorProvider)
            .runManualSync();

        final syncedRoutine = await database.routineDao.getRoutineById(1);
        expect(result.type, ManualSyncResultType.synced);
        expect(routineDataSource.upserts, hasLength(1));
        final uploadedId = routineDataSource.upserts.single['id'] as String;
        expect(Uuid.isValidUUID(fromString: uploadedId), isTrue);
        expect(uploadedId, isNot(rowNumberDerivedId));
        expect(routineDataSource.upserts.single['owner_user_id'], ownerUserId);
        expect(syncedRoutine?.syncStatus, 'synced');
        expect(syncedRoutine?.cloudId, uploadedId);
        expect(await outbox.pendingItems(), isEmpty);
      },
    );

    test(
      'manual sync links never-owned local data instead of blocking',
      () async {
        const ownerUserId = '11111111-1111-1111-1111-111111111111';
        await database.routineDao.insertOrUpdateRoutine(
          _buildRoutine(ownerUserId: null),
        );

        final outbox = SyncOutboxRepositoryImpl(database);
        final container = ProviderContainer(
          overrides: [
            localDbProvider.overrideWithValue(database),
            syncOutboxRepositoryProvider.overrideWithValue(outbox),
            routineSessionProofStorageProvider.overrideWithValue(proofStorage),
            authSessionProvider.overrideWithValue(
              const AuthSessionSummary(
                isSignedIn: true,
                userId: ownerUserId,
                email: 'jamie@example.com',
                provider: 'google',
              ),
            ),
            entitlementStateProvider.overrideWithValue(
              const EntitlementState(
                personalTier: UserTier.personalPremium,
                source: EntitlementSource.googlePlay,
                lastCheckedAt: null,
                isRefreshing: false,
                lastError: null,
              ),
            ),
            cloudAccessPolicyProvider.overrideWithValue(
              const CloudAccessPolicy(
                cachedOwnerUserId: ownerUserId,
                personalCloudEnabled: true,
                canQueuePersonalSync: true,
                workspaceCloudEnabled: false,
                isSignedIn: true,
                isAccountSwitchBlocked: false,
              ),
            ),
            subscriptionAccountControllerProvider.overrideWith(
              (ref) => _TestSubscriptionAccountController(
                database,
                const SubscriptionAccountState(
                  entitlementTier: UserTier.personalPremium,
                  entitlementSource: EntitlementSource.googlePlay,
                  pendingTier: null,
                  bootstrapStatus: BootstrapStatus.ready,
                  userId: ownerUserId,
                  email: 'jamie@example.com',
                  authProvider: 'google',
                  lastBootstrapAt: null,
                  lastSyncAt: null,
                  lastSyncError: null,
                ),
              ),
            ),
            remoteRoutineDataSourceProvider.overrideWithValue(
              routineDataSource,
            ),
            remoteRoutineReminderDataSourceProvider.overrideWithValue(
              reminderDataSource,
            ),
            remoteRoutineRunDataSourceProvider.overrideWithValue(runDataSource),
            remoteRoutineSessionDataSourceProvider.overrideWithValue(
              RemoteRoutineSessionDataSource(null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(cloudSyncCoordinatorProvider)
            .runManualSync();

        final linkedRoutine = await database.routineDao.getRoutineById(1);
        expect(result.type, isNot(ManualSyncResultType.blockedAccountSwitch));
        expect(result.type, ManualSyncResultType.synced);
        expect(linkedRoutine?.ownerUserId, ownerUserId);
        expect(linkedRoutine?.syncStatus, 'synced');
        expect(routineDataSource.upserts, hasLength(1));
        expect(routineDataSource.upserts.single['owner_user_id'], ownerUserId);
      },
    );

    test(
      'offline manual sync reports offline instead of a generic failure',
      () async {
        final outbox = SyncOutboxRepositoryImpl(database);
        await database.routineDao.insertOrUpdateRoutine(
          _buildRoutine(ownerUserId: 'user-1'),
        );
        await outbox.enqueue(
          entityType: SyncEntityType.routine,
          entityId: '1',
          operation: SyncOperation.upsert,
        );

        final container = ProviderContainer(
          overrides: [
            localDbProvider.overrideWithValue(database),
            syncOutboxRepositoryProvider.overrideWithValue(outbox),
            routineSessionProofStorageProvider.overrideWithValue(proofStorage),
            authSessionProvider.overrideWithValue(
              const AuthSessionSummary(
                isSignedIn: true,
                userId: 'user-1',
                email: 'jamie@example.com',
                provider: 'google',
              ),
            ),
            entitlementStateProvider.overrideWithValue(
              const EntitlementState(
                personalTier: UserTier.personalPremium,
                source: EntitlementSource.googlePlay,
                lastCheckedAt: null,
                isRefreshing: false,
                lastError: null,
              ),
            ),
            cloudAccessPolicyProvider.overrideWithValue(
              const CloudAccessPolicy(
                cachedOwnerUserId: 'user-1',
                personalCloudEnabled: true,
                canQueuePersonalSync: true,
                workspaceCloudEnabled: false,
                isSignedIn: true,
                isAccountSwitchBlocked: false,
              ),
            ),
            subscriptionAccountControllerProvider.overrideWith(
              (ref) => _TestSubscriptionAccountController(
                database,
                const SubscriptionAccountState(
                  entitlementTier: UserTier.personalPremium,
                  entitlementSource: EntitlementSource.googlePlay,
                  pendingTier: null,
                  bootstrapStatus: BootstrapStatus.ready,
                  userId: 'user-1',
                  email: 'jamie@example.com',
                  authProvider: 'google',
                  lastBootstrapAt: null,
                  lastSyncAt: null,
                  lastSyncError: null,
                ),
              ),
            ),
            remoteRoutineDataSourceProvider.overrideWithValue(
              _OfflineRoutineDataSource(),
            ),
            remoteRoutineReminderDataSourceProvider.overrideWithValue(
              RemoteRoutineReminderDataSource(null),
            ),
            remoteRoutineRunDataSourceProvider.overrideWithValue(
              RemoteRoutineRunDataSource(null),
            ),
            remoteRoutineSessionDataSourceProvider.overrideWithValue(
              RemoteRoutineSessionDataSource(null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(cloudSyncCoordinatorProvider)
            .runManualSync();

        expect(result.type, ManualSyncResultType.blockedOffline);
        expect(result.message, 'You\'re offline. Changes will back up later.');
      },
    );

    test('manual sync reports Supabase policy rejection details', () async {
      final outbox = SyncOutboxRepositoryImpl(database);
      await database.routineDao.insertOrUpdateRoutine(
        _buildRoutine(ownerUserId: 'user-1'),
      );
      await outbox.enqueue(
        entityType: SyncEntityType.routine,
        entityId: '1',
        operation: SyncOperation.upsert,
      );

      final container = ProviderContainer(
        overrides: [
          localDbProvider.overrideWithValue(database),
          syncOutboxRepositoryProvider.overrideWithValue(outbox),
          routineSessionProofStorageProvider.overrideWithValue(proofStorage),
          authSessionProvider.overrideWithValue(
            const AuthSessionSummary(
              isSignedIn: true,
              userId: 'user-1',
              email: 'jamie@example.com',
              provider: 'google',
            ),
          ),
          entitlementStateProvider.overrideWithValue(
            const EntitlementState(
              personalTier: UserTier.personalPremium,
              source: EntitlementSource.googlePlay,
              lastCheckedAt: null,
              isRefreshing: false,
              lastError: null,
            ),
          ),
          cloudAccessPolicyProvider.overrideWithValue(
            const CloudAccessPolicy(
              cachedOwnerUserId: 'user-1',
              personalCloudEnabled: true,
              canQueuePersonalSync: true,
              workspaceCloudEnabled: false,
              isSignedIn: true,
              isAccountSwitchBlocked: false,
            ),
          ),
          subscriptionAccountControllerProvider.overrideWith(
            (ref) => _TestSubscriptionAccountController(
              database,
              const SubscriptionAccountState(
                entitlementTier: UserTier.personalPremium,
                entitlementSource: EntitlementSource.googlePlay,
                pendingTier: null,
                bootstrapStatus: BootstrapStatus.ready,
                userId: 'user-1',
                email: 'jamie@example.com',
                authProvider: 'google',
                lastBootstrapAt: null,
                lastSyncAt: null,
                lastSyncError: null,
              ),
            ),
          ),
          remoteRoutineDataSourceProvider.overrideWithValue(
            _RejectedRoutineDataSource(),
          ),
          remoteRoutineReminderDataSourceProvider.overrideWithValue(
            RemoteRoutineReminderDataSource(null),
          ),
          remoteRoutineRunDataSourceProvider.overrideWithValue(
            RemoteRoutineRunDataSource(null),
          ),
          remoteRoutineSessionDataSourceProvider.overrideWithValue(
            RemoteRoutineSessionDataSource(null),
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(cloudSyncCoordinatorProvider)
          .runManualSync();
      final account = container.read(subscriptionAccountControllerProvider);

      expect(result.type, ManualSyncResultType.failed);
      expect(
        result.message,
        "Backup couldn't save your changes. Check backup is turned on for this account, then try again.",
      );
      // A rejected upload keeps its reason but is not a setup failure.
      expect(account.bootstrapStatus, BootstrapStatus.ready);
      expect(account.lastSyncError, result.message);
      expect(account.lastSyncAt, isNull);
    });

    test(
      'manual sync sanitizes legacy routine ids and signed color values before syncing reminders',
      () async {
        const legacyCloudId = '1761243449440';
        const legacyColor = 4292352864;
        const ownerUserId = '11111111-1111-1111-1111-111111111111';
        final expectedRoutineCloudId = const Uuid().v5(
          Namespace.url.value,
          'vix.pebble/$legacyCloudId',
        );

        await database.routineDao.insertOrUpdateRoutine(
          Routine(
            id: 1,
            title: 'Night reset',
            stepsJson: jsonEncode(const []),
            createdAt: DateTime(2026, 1, 1),
            emoji: null,
            colorHex: legacyColor,
            isPinned: false,
            pinnedAt: null,
            reminderDay: null,
            reminderTime: null,
            version: 1,
            updatedAt: DateTime(2026, 1, 1),
            cloudId: legacyCloudId,
            ownerUserId: ownerUserId,
            syncStatus: 'pendingUpload',
            lastSyncedAt: null,
          ),
        );
        final reminderId = await database.routineReminderDao.addReminder(
          RoutineRemindersCompanion.insert(
            routineId: 1,
            dayOfWeek: 1,
            time: '9:00 AM',
            ownerUserId: const drift.Value(ownerUserId),
          ),
        );
        await database.syncOutboxDao.enqueue(
          SyncOutboxRow(
            id: 'routine-sync',
            entityType: SyncEntityType.routine.name,
            entityId: '1',
            operation: SyncOperation.upsert.name,
            payloadJson: null,
            attemptCount: 0,
            lastErrorSummary: null,
            nextAttemptAt: null,
            createdAt: DateTime(2026, 1, 1, 10),
            updatedAt: DateTime(2026, 1, 1, 10),
          ),
        );
        await database.syncOutboxDao.enqueue(
          SyncOutboxRow(
            id: 'reminder-sync',
            entityType: SyncEntityType.reminder.name,
            entityId: reminderId.toString(),
            operation: SyncOperation.upsert.name,
            payloadJson: null,
            attemptCount: 0,
            lastErrorSummary: null,
            nextAttemptAt: null,
            createdAt: DateTime(2026, 1, 1, 10, 1),
            updatedAt: DateTime(2026, 1, 1, 10, 1),
          ),
        );

        final outbox = SyncOutboxRepositoryImpl(database);
        final container = ProviderContainer(
          overrides: [
            localDbProvider.overrideWithValue(database),
            syncOutboxRepositoryProvider.overrideWithValue(outbox),
            routineSessionProofStorageProvider.overrideWithValue(proofStorage),
            authSessionProvider.overrideWithValue(
              const AuthSessionSummary(
                isSignedIn: true,
                userId: ownerUserId,
                email: 'jamie@example.com',
                provider: 'google',
              ),
            ),
            entitlementStateProvider.overrideWithValue(
              const EntitlementState(
                personalTier: UserTier.personalPremium,
                source: EntitlementSource.googlePlay,
                lastCheckedAt: null,
                isRefreshing: false,
                lastError: null,
              ),
            ),
            cloudAccessPolicyProvider.overrideWithValue(
              const CloudAccessPolicy(
                cachedOwnerUserId: ownerUserId,
                personalCloudEnabled: true,
                canQueuePersonalSync: true,
                workspaceCloudEnabled: false,
                isSignedIn: true,
                isAccountSwitchBlocked: false,
              ),
            ),
            subscriptionAccountControllerProvider.overrideWith(
              (ref) => _TestSubscriptionAccountController(
                database,
                const SubscriptionAccountState(
                  entitlementTier: UserTier.personalPremium,
                  entitlementSource: EntitlementSource.googlePlay,
                  pendingTier: null,
                  bootstrapStatus: BootstrapStatus.ready,
                  userId: ownerUserId,
                  email: 'jamie@example.com',
                  authProvider: 'google',
                  lastBootstrapAt: null,
                  lastSyncAt: null,
                  lastSyncError: null,
                ),
              ),
            ),
            remoteRoutineDataSourceProvider.overrideWithValue(
              routineDataSource,
            ),
            remoteRoutineReminderDataSourceProvider.overrideWithValue(
              reminderDataSource,
            ),
            remoteRoutineRunDataSourceProvider.overrideWithValue(runDataSource),
            remoteRoutineSessionDataSourceProvider.overrideWithValue(
              RemoteRoutineSessionDataSource(null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(cloudSyncCoordinatorProvider)
            .runManualSync();

        expect(result.type, ManualSyncResultType.synced);
        expect(routineDataSource.upserts, hasLength(1));
        expect(routineDataSource.upserts.single['id'], expectedRoutineCloudId);
        expect(
          routineDataSource.upserts.single['color_hex'],
          legacyColor.toUnsigned(32).toSigned(32),
        );
        expect(reminderDataSource.upserts, hasLength(1));
        expect(
          reminderDataSource.upserts.single['routine_id'],
          expectedRoutineCloudId,
        );
        expect(await outbox.pendingItems(), isEmpty);
      },
    );

    test(
      'manual sync resolves run routine ids stored as local string ids',
      () async {
        const ownerUserId = '11111111-1111-1111-1111-111111111111';
        const routineCloudId = '22222222-2222-4222-8222-222222222222';

        await database.routineDao.insertOrUpdateRoutine(
          Routine(
            id: 1,
            title: 'Morning startup',
            stepsJson: jsonEncode(const []),
            createdAt: DateTime(2026, 1, 1),
            emoji: null,
            colorHex: null,
            isPinned: false,
            pinnedAt: null,
            reminderDay: null,
            reminderTime: null,
            version: 1,
            updatedAt: DateTime(2026, 1, 1),
            cloudId: routineCloudId,
            ownerUserId: ownerUserId,
            syncStatus: 'synced',
            lastSyncedAt: DateTime(2026, 1, 1),
          ),
        );
        await database.routineRunDao.insertOrUpdateRun(
          RoutineRun(
            id: '33333333-3333-4333-8333-333333333333',
            routineId: '1',
            routineTitle: 'Morning startup',
            finishedAt: DateTime(2026, 1, 2),
            stepCompletionData: jsonEncode({'steps': const []}),
            ownerUserId: ownerUserId,
            syncStatus: 'pendingUpload',
            lastSyncedAt: null,
            syncMetadataJson: null,
            updatedAt: DateTime(2026, 1, 2),
          ),
        );
        await database.syncOutboxDao.enqueue(
          SyncOutboxRow(
            id: 'run-sync',
            entityType: SyncEntityType.run.name,
            entityId: '33333333-3333-4333-8333-333333333333',
            operation: SyncOperation.upsert.name,
            payloadJson: null,
            attemptCount: 0,
            lastErrorSummary: null,
            nextAttemptAt: null,
            createdAt: DateTime(2026, 1, 2),
            updatedAt: DateTime(2026, 1, 2),
          ),
        );

        final outbox = SyncOutboxRepositoryImpl(database);
        final container = ProviderContainer(
          overrides: [
            localDbProvider.overrideWithValue(database),
            syncOutboxRepositoryProvider.overrideWithValue(outbox),
            routineSessionProofStorageProvider.overrideWithValue(proofStorage),
            authSessionProvider.overrideWithValue(
              const AuthSessionSummary(
                isSignedIn: true,
                userId: ownerUserId,
                email: 'jamie@example.com',
                provider: 'google',
              ),
            ),
            entitlementStateProvider.overrideWithValue(
              const EntitlementState(
                personalTier: UserTier.personalPremium,
                source: EntitlementSource.googlePlay,
                lastCheckedAt: null,
                isRefreshing: false,
                lastError: null,
              ),
            ),
            cloudAccessPolicyProvider.overrideWithValue(
              const CloudAccessPolicy(
                cachedOwnerUserId: ownerUserId,
                personalCloudEnabled: true,
                canQueuePersonalSync: true,
                workspaceCloudEnabled: false,
                isSignedIn: true,
                isAccountSwitchBlocked: false,
              ),
            ),
            subscriptionAccountControllerProvider.overrideWith(
              (ref) => _TestSubscriptionAccountController(
                database,
                const SubscriptionAccountState(
                  entitlementTier: UserTier.personalPremium,
                  entitlementSource: EntitlementSource.googlePlay,
                  pendingTier: null,
                  bootstrapStatus: BootstrapStatus.ready,
                  userId: ownerUserId,
                  email: 'jamie@example.com',
                  authProvider: 'google',
                  lastBootstrapAt: null,
                  lastSyncAt: null,
                  lastSyncError: null,
                ),
              ),
            ),
            remoteRoutineDataSourceProvider.overrideWithValue(
              routineDataSource,
            ),
            remoteRoutineReminderDataSourceProvider.overrideWithValue(
              reminderDataSource,
            ),
            remoteRoutineRunDataSourceProvider.overrideWithValue(runDataSource),
            remoteRoutineSessionDataSourceProvider.overrideWithValue(
              RemoteRoutineSessionDataSource(null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(cloudSyncCoordinatorProvider)
            .runManualSync();

        expect(result.type, ManualSyncResultType.synced);
        expect(runDataSource.upserts, hasLength(1));
        expect(runDataSource.upserts.single['routine_id'], routineCloudId);
        expect(await outbox.pendingItems(), isEmpty);
      },
    );

    test(
      'manual sync uploads runs even if the routine was deleted locally',
      () async {
        const ownerUserId = '11111111-1111-1111-1111-111111111111';

        await database.routineRunDao.insertOrUpdateRun(
          RoutineRun(
            id: '33333333-3333-4333-8333-333333333333',
            routineId: '1',
            routineTitle: 'Morning startup',
            finishedAt: DateTime(2026, 1, 2),
            stepCompletionData: jsonEncode({'steps': const []}),
            ownerUserId: ownerUserId,
            syncStatus: 'pendingUpload',
            lastSyncedAt: null,
            syncMetadataJson: null,
            updatedAt: DateTime(2026, 1, 2),
          ),
        );
        await database.syncOutboxDao.enqueue(
          SyncOutboxRow(
            id: 'run-sync',
            entityType: SyncEntityType.run.name,
            entityId: '33333333-3333-4333-8333-333333333333',
            operation: SyncOperation.upsert.name,
            payloadJson: null,
            attemptCount: 0,
            lastErrorSummary: null,
            nextAttemptAt: null,
            createdAt: DateTime(2026, 1, 2),
            updatedAt: DateTime(2026, 1, 2),
          ),
        );

        final outbox = SyncOutboxRepositoryImpl(database);
        final container = ProviderContainer(
          overrides: [
            localDbProvider.overrideWithValue(database),
            syncOutboxRepositoryProvider.overrideWithValue(outbox),
            routineSessionProofStorageProvider.overrideWithValue(proofStorage),
            authSessionProvider.overrideWithValue(
              const AuthSessionSummary(
                isSignedIn: true,
                userId: ownerUserId,
                email: 'jamie@example.com',
                provider: 'google',
              ),
            ),
            entitlementStateProvider.overrideWithValue(
              const EntitlementState(
                personalTier: UserTier.personalPremium,
                source: EntitlementSource.googlePlay,
                lastCheckedAt: null,
                isRefreshing: false,
                lastError: null,
              ),
            ),
            cloudAccessPolicyProvider.overrideWithValue(
              const CloudAccessPolicy(
                cachedOwnerUserId: ownerUserId,
                personalCloudEnabled: true,
                canQueuePersonalSync: true,
                workspaceCloudEnabled: false,
                isSignedIn: true,
                isAccountSwitchBlocked: false,
              ),
            ),
            subscriptionAccountControllerProvider.overrideWith(
              (ref) => _TestSubscriptionAccountController(
                database,
                const SubscriptionAccountState(
                  entitlementTier: UserTier.personalPremium,
                  entitlementSource: EntitlementSource.googlePlay,
                  pendingTier: null,
                  bootstrapStatus: BootstrapStatus.ready,
                  userId: ownerUserId,
                  email: 'jamie@example.com',
                  authProvider: 'google',
                  lastBootstrapAt: null,
                  lastSyncAt: null,
                  lastSyncError: null,
                ),
              ),
            ),
            remoteRoutineDataSourceProvider.overrideWithValue(
              routineDataSource,
            ),
            remoteRoutineReminderDataSourceProvider.overrideWithValue(
              reminderDataSource,
            ),
            remoteRoutineRunDataSourceProvider.overrideWithValue(runDataSource),
            remoteRoutineSessionDataSourceProvider.overrideWithValue(
              RemoteRoutineSessionDataSource(null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(cloudSyncCoordinatorProvider)
            .runManualSync();

        expect(result.type, ManualSyncResultType.synced);
        expect(runDataSource.upserts, hasLength(1));
        // A local row number means nothing once the routine is gone, so the
        // run keeps its title and no routine link.
        expect(runDataSource.upserts.single['routine_id'], isNull);
        expect(
          runDataSource.upserts.single['routine_title'],
          'Morning startup',
        );
        expect(await outbox.pendingItems(), isEmpty);
      },
    );
  });
}
