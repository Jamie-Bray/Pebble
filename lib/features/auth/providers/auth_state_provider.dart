import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import 'package:pebble_routines/data/repositories/routine_repository.dart';
import 'package:pebble_routines/features/auth/data/auth_repository.dart';
import 'package:pebble_routines/features/subscription/data/purchase_repository.dart';
import 'package:pebble_routines/features/subscription/data/models/cloud_access_state.dart';
import 'package:pebble_routines/features/subscription/data/models/subscription_account_state.dart';
import 'package:pebble_routines/features/subscription/domain/user_tier.dart';
import 'package:pebble_routines/features/subscription/providers/cloud_backup_consent_provider.dart';
import 'package:pebble_routines/features/subscription/providers/subscription_provider.dart';
import 'package:pebble_routines/features/sync/cloud_restore_coordinator.dart';
import 'package:pebble_routines/features/sync/cloud_sync_coordinator.dart';
import 'package:pebble_routines/features/sync/local_data_ownership_guard.dart';

enum AuthStatus {
  signedOut,
  pendingSignIn,
  authenticating,
  signedIn,
  authError,
}

class AuthState {
  final AuthStatus status;
  final String? activeUserId;
  final String? activeEmail;
  final String? activeProvider;
  final String? emailDraft;
  final String? errorMessage;

  const AuthState({
    required this.status,
    required this.activeUserId,
    required this.activeEmail,
    required this.activeProvider,
    required this.emailDraft,
    required this.errorMessage,
  });

  const AuthState.initial()
    : status = AuthStatus.signedOut,
      activeUserId = null,
      activeEmail = null,
      activeProvider = null,
      emailDraft = null,
      errorMessage = null;

  AuthState copyWith({
    AuthStatus? status,
    String? activeUserId,
    bool clearActiveUserId = false,
    String? activeEmail,
    bool clearActiveEmail = false,
    String? activeProvider,
    bool clearActiveProvider = false,
    String? emailDraft,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      activeUserId: clearActiveUserId
          ? null
          : activeUserId ?? this.activeUserId,
      activeEmail: clearActiveEmail ? null : activeEmail ?? this.activeEmail,
      activeProvider: clearActiveProvider
          ? null
          : activeProvider ?? this.activeProvider,
      emailDraft: emailDraft ?? this.emailDraft,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }
}

class AuthSessionSummary {
  const AuthSessionSummary({
    required this.isSignedIn,
    required this.userId,
    required this.email,
    required this.provider,
  });

  final bool isSignedIn;
  final String? userId;
  final String? email;
  final String? provider;

  // Value equality, so an unchanged sign-in (every app resume refreshes the
  // auth state) does not count as a change for everything that watches it.
  @override
  bool operator ==(Object other) =>
      other is AuthSessionSummary &&
      other.isSignedIn == isSignedIn &&
      other.userId == userId &&
      other.email == email &&
      other.provider == provider;

  @override
  int get hashCode => Object.hash(isSignedIn, userId, email, provider);
}

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._ref, this._repository)
    : super(const AuthState.initial()) {
    Future.microtask(_hydrateAuthSession);
  }

  final Ref _ref;
  final AuthRepository _repository;

  static const _backupSetupNotReady =
      'Backup setup is not ready yet. Your routines are still available on '
      'this phone.';

  bool get isConfigured => _repository.isConfigured;

  // A store or backup request can finish after sign-out or a switch. Both
  // the live session and the local account must still belong to its caller.
  bool _ownsBackupSession(String userId) =>
      mounted &&
      state.activeUserId == userId &&
      _ref.read(subscriptionAccountControllerProvider).userId == userId;

  Future<void> beginPremiumUpgrade() async {
    await _ref
        .read(subscriptionAccountControllerProvider.notifier)
        .beginPremiumUpgradeIntent();
    state = state.copyWith(
      status: state.status == AuthStatus.signedIn
          ? AuthStatus.signedIn
          : AuthStatus.pendingSignIn,
      clearError: true,
    );
  }

  Future<void> cancelPremiumUpgrade() async {
    await _ref
        .read(subscriptionAccountControllerProvider.notifier)
        .cancelPendingUpgrade();
    state = state.copyWith(
      status: state.activeUserId != null
          ? AuthStatus.signedIn
          : AuthStatus.signedOut,
      clearError: true,
    );
  }

  Future<bool> requestEmailOtp(String email) async {
    state = state.copyWith(
      status: AuthStatus.authenticating,
      emailDraft: email,
      clearError: true,
    );
    try {
      await _repository.requestEmailOtp(email);
      state = state.copyWith(
        status: AuthStatus.pendingSignIn,
        emailDraft: email,
      );
      return true;
    } catch (error) {
      state = state.copyWith(
        status: AuthStatus.authError,
        errorMessage: _userFacingAuthError(error),
      );
      return false;
    }
  }

  Future<bool> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    return _completeSignIn(
      () => _repository.verifyEmailOtp(email: email, token: token),
    );
  }

  Future<void> signInWithGoogle() async {
    await _completeSignIn(_repository.signInWithGoogle);
  }

  Future<void> signInWithApple() async {
    await _completeSignIn(_repository.signInWithApple);
  }

  Future<void> signOut() async {
    debugPrint('[PremiumEntitlement] Sign-out requested.');
    try {
      await _repository.signOut();
    } catch (_) {
      // Supabase clears the local session before revoking it remotely.
      // A lost connection at that point must not leave backup signed in.
      if (await _repository.currentIdentity() != null) rethrow;
    }
    await _logOutPurchaseSession('sign-out');
    await _ref
        .read(subscriptionAccountControllerProvider.notifier)
        .signOutIdentity();
    state = state.copyWith(
      status: AuthStatus.signedOut,
      clearActiveUserId: true,
      clearActiveEmail: true,
      clearActiveProvider: true,
      clearError: true,
    );
  }

  Future<void> deleteAccount() async {
    final deletedUserId = state.activeUserId;
    final hadActiveUser = deletedUserId != null && deletedUserId.isNotEmpty;
    state = state.copyWith(status: AuthStatus.authenticating, clearError: true);
    try {
      await _repository.deleteAccount();
      if (hadActiveUser) {
        try {
          await LocalDataOwnershipGuard.releaseDeletedAccountData(
            database: _ref.read(localDbProvider),
            deletedUserId: deletedUserId,
          );
        } catch (error) {
          // The account is gone either way. Rows left labelled with it only
          // mean the next sign-in asks before linking them.
          debugPrint(
            'Releasing local data after account deletion failed: '
            '${error.runtimeType}',
          );
        }
      }
      await _logOutPurchaseSession('account deletion');
      await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .resetAfterAccountDeletion(preserveStoreEntitlement: true);
      state = const AuthState.initial();
      try {
        await _ref.read(purchaseRepositoryProvider).syncPurchasesSilently();
      } catch (_) {
        // Account deletion succeeded. Purchase refresh can be retried from
        // account restore without bringing back the deleted identity.
      }
    } catch (error) {
      state = state.copyWith(
        status: hadActiveUser ? AuthStatus.signedIn : AuthStatus.signedOut,
        errorMessage: _userFacingAuthError(error),
      );
      rethrow;
    }
  }

  /// Errors here surface directly in sign-in toasts, so strip the
  /// exception-type prefixes that make friendly messages look like stack
  /// traces ("Bad state: ...", "AuthApiException(...)").
  String _userFacingAuthError(Object error) {
    var message = error.toString().trim();
    if (message.startsWith('Bad state: ')) {
      message = message.substring('Bad state: '.length).trim();
    }
    if (error is AuthException) {
      final friendly = friendlyAuthApiError(error);
      if (friendly != null) return friendly;
      message = error.message.trim();
    }
    if (message.isEmpty ||
        message.startsWith('PlatformException') ||
        message.contains('Exception(')) {
      return "Sign-in didn't finish. Try again.";
    }
    return message;
  }

  Future<void> _logOutPurchaseSession(String context) async {
    try {
      await _ref.read(purchaseRepositoryProvider).logOut();
    } catch (error) {
      debugPrint(
        'Failed to clear RevenueCat session after $context: ${error.runtimeType}',
      );
    }
  }

  Future<bool> _completeSignIn(
    Future<AuthIdentity> Function() signInAction,
  ) async {
    final statusBeforeAttempt = state.activeUserId != null
        ? AuthStatus.signedIn
        : AuthStatus.signedOut;
    state = state.copyWith(status: AuthStatus.authenticating, clearError: true);
    final AuthIdentity identity;
    try {
      identity = await signInAction();
      try {
        await _repository.upsertProfile(identity: identity);
      } catch (error) {
        // Sign-in itself worked. The profile row is touched again on every
        // launch, so a failure here must not show "Sign-in didn't finish".
        debugPrint('Profile save after sign-in failed: ${error.runtimeType}');
      }
      await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .cacheAuthenticatedIdentity(
            userId: identity.userId,
            email: identity.email,
            authProvider: identity.provider,
          );
      state = state.copyWith(
        status: AuthStatus.authenticating,
        activeUserId: identity.userId,
        activeEmail: identity.email,
        activeProvider: identity.provider,
        clearError: true,
      );
    } on AuthCancelledException {
      // Backing out of the sign-in prompt is not an error; return quietly.
      state = state.copyWith(status: statusBeforeAttempt, clearError: true);
      return false;
    } catch (error) {
      // Only a real authentication failure may fail the sign-in. Backup work
      // below is best-effort and must never bounce a signed-in user back to
      // an error screen.
      state = state.copyWith(
        status: AuthStatus.authError,
        errorMessage: _userFacingAuthError(error),
      );
      return false;
    }

    try {
      await _refreshStoreEntitlement();
      debugPrint(
        '[PremiumEntitlement] Entitlement refreshed after account sign-in.',
      );
      // Sign-in alone never opts someone into backup. If the server has no
      // current consent, the backup screen offers the explicit choice.
      await _ensureCloudReady(identity.userId);
    } catch (error) {
      if (!_ownsBackupSession(identity.userId)) return false;
      debugPrint('Backup setup after sign-in failed: ${error.runtimeType}');
      await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .noteSyncFailure(_backupSetupNotReady);
    }
    if (!_ownsBackupSession(identity.userId)) return false;
    state = state.copyWith(status: AuthStatus.signedIn, clearError: true);
    return true;
  }

  Future<void> _completePendingBackupConsent(String userId) async {
    final store = _ref.read(cloudBackupConsentStoreProvider);
    if (!store.isEnablePending(userId)) return;
    final record = await store.fetchRecord(userId);
    if (!_ownsBackupSession(userId)) return;
    // Another phone may have paused backup while this one was offline.
    // A queued retry must never override that decision.
    if (store.isEnablePending(userId) &&
        record?.isCurrentAccepted != true &&
        record?.withdrawnAt == null &&
        record?.featureEnabled != false) {
      await store.acceptFor(userId);
    }
    await store.clearEnablePending(userId);
  }

  Future<void> refreshCloudAccessAfterEntitlementChange({
    bool refreshEntitlement = true,
  }) async {
    if (state.activeUserId == null || state.activeUserId!.isEmpty) {
      state = state.copyWith(status: AuthStatus.signedOut, clearError: true);
      return;
    }
    final userId = state.activeUserId!;
    if (refreshEntitlement) {
      await _refreshStoreEntitlement();
    }
    if (!_ownsBackupSession(userId)) return;
    await _completePendingBackupConsent(userId);
    if (!_ownsBackupSession(userId)) return;
    final consentController = _ref.read(
      cloudBackupConsentControllerProvider.notifier,
    );
    await consentController.load();
    if (!_ownsBackupSession(userId)) return;
    final consent = _ref.read(cloudBackupConsentControllerProvider);
    if (consent.lastError != null) {
      throw StateError(consent.lastError!);
    }
    await _ensureCloudReady(
      userId,
      remotelyConfirmedConsent: consent.canEnableCloudUpload
          ? consent.record
          : null,
      consentCheckCompleted: true,
    );
    if (!_ownsBackupSession(userId)) return;
    state = state.copyWith(status: AuthStatus.signedIn, clearError: true);
  }

  Future<void> _hydrateAuthSession() async {
    final identity = await _repository.currentIdentity();
    final accountState = _ref.read(subscriptionAccountControllerProvider);
    if (identity == null) {
      _syncWithStoredState(accountState);
      return;
    }

    try {
      await _repository.upsertProfile(identity: identity);
    } catch (error) {
      // Offline at launch: the stored session is still valid, so the profile
      // touch must not leave the app looking signed out.
      debugPrint(
        'Profile refresh after session restore failed: ${error.runtimeType}',
      );
    }
    await _ref
        .read(subscriptionAccountControllerProvider.notifier)
        .cacheAuthenticatedIdentity(
          userId: identity.userId,
          email: identity.email,
          authProvider: identity.provider,
        );
    state = state.copyWith(
      status: AuthStatus.signedIn,
      activeUserId: identity.userId,
      activeEmail: identity.email,
      activeProvider: identity.provider,
      clearError: true,
    );
    if (_hasPaidPersonalEntitlement(
      _ref.read(subscriptionAccountControllerProvider),
    )) {
      try {
        await _completePendingBackupConsent(identity.userId);
        if (!_ownsBackupSession(identity.userId)) return;
        final consentController = _ref.read(
          cloudBackupConsentControllerProvider.notifier,
        );
        await consentController.load();
        if (!_ownsBackupSession(identity.userId)) return;
        final consent = _ref.read(cloudBackupConsentControllerProvider);
        if (consent.lastError != null) {
          throw StateError(consent.lastError!);
        }
        await _ensureCloudReady(
          identity.userId,
          remotelyConfirmedConsent: consent.canEnableCloudUpload
              ? consent.record
              : null,
          consentCheckCompleted: true,
        );
      } catch (error) {
        if (!_ownsBackupSession(identity.userId)) return;
        debugPrint(
          'Backup setup after session restore failed: ${error.runtimeType}',
        );
        await _ref
            .read(subscriptionAccountControllerProvider.notifier)
            .noteSyncFailure(_backupSetupNotReady);
        // The session was already restored above. A backup error has no
        // bearing on whether the person is still signed in.
      }
    }
  }

  bool _hasPaidPersonalEntitlement(SubscriptionAccountState accountState) {
    return accountState.entitlementTier == UserTier.personalPremium ||
        accountState.entitlementTier == UserTier.pebbleHousehold;
  }

  Future<void> _ensureCloudReady(
    String userId, {
    CloudBackupConsentRecord? remotelyConfirmedConsent,
    bool consentCheckCompleted = false,
  }) async {
    if (!_ownsBackupSession(userId)) return;
    var account = _ref.read(subscriptionAccountControllerProvider);
    if (!_hasPaidPersonalEntitlement(account)) {
      return;
    }
    if (account.entitlementSource != EntitlementSource.serverVerified) {
      final refreshed = await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .refreshServerVerifiedEntitlement();
      if (!_ownsBackupSession(userId)) return;
      if (refreshed) {
        account = _ref.read(subscriptionAccountControllerProvider);
      }
    }
    if (account.entitlementSource != EntitlementSource.serverVerified) {
      await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .updateBootstrapStatus(BootstrapStatus.idle, clearError: true);
      return;
    }
    // During sign-in the auth-scoped controller still reports signed out.
    // Fetch directly then. A cached record alone cannot authorise upload.
    final store = _ref.read(cloudBackupConsentStoreProvider);
    final consentRecord = consentCheckCompleted
        ? remotelyConfirmedConsent
        : store.isRemoteAvailable
        ? await store.fetchRecord(userId)
        : null;
    if (!_ownsBackupSession(userId)) return;
    if (consentRecord?.userId != userId ||
        consentRecord?.isCurrentAccepted != true) {
      await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .updateBootstrapStatus(BootstrapStatus.idle, clearError: true);
      return;
    }

    var ownership = await LocalDataOwnershipGuard.inspect(
      database: _ref.read(localDbProvider),
      signedInUserId: userId,
    );
    if (!_ownsBackupSession(userId)) return;
    if (ownership.state == LocalDataOwnershipState.unownedOnly) {
      // Never-owned rows belong to no other account, and sign-in, verified
      // Premium, and current consent are all confirmed above, so the consent
      // choice covers linking. Only different-owner data needs manual review.
      ownership = await LocalDataOwnershipGuard.linkUnownedLocalData(
        database: _ref.read(localDbProvider),
        signedInUserId: userId,
      );
      if (!_ownsBackupSession(userId)) return;
    }
    if (ownership.blocksCloudSync) {
      await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .noteSyncFailure(ownership.userFacingMessage);
      return;
    }

    account = _ref.read(subscriptionAccountControllerProvider);
    if (account.bootstrapStatus == BootstrapStatus.ready &&
        account.userId == userId) {
      unawaited(_ref.read(cloudSyncCoordinatorProvider).kick());
      return;
    }

    await _ref
        .read(subscriptionAccountControllerProvider.notifier)
        .updateBootstrapStatus(BootstrapStatus.preparing, clearError: true);
    if (!_ownsBackupSession(userId)) return;
    try {
      await _ref
          .read(cloudRestoreCoordinatorProvider)
          .bootstrapAndMerge(userId);
    } catch (_) {
      if (!_ownsBackupSession(userId)) return;
      // Every caller either swallows or reports this, so leave a retryable
      // error here rather than a "preparing" state that never ends.
      await _ref
          .read(subscriptionAccountControllerProvider.notifier)
          .noteSyncFailure(_backupSetupNotReady);
      rethrow;
    }
    if (!_ownsBackupSession(userId)) return;
    await _ref
        .read(subscriptionAccountControllerProvider.notifier)
        .updateBootstrapStatus(BootstrapStatus.ready, clearError: true);
    if (!_ownsBackupSession(userId)) return;
    unawaited(_ref.read(cloudSyncCoordinatorProvider).kick());
  }

  Future<void> _refreshStoreEntitlement() async {
    try {
      debugPrint('[PremiumEntitlement] Refreshing store entitlement.');
      await _ref
          .read(purchaseRepositoryProvider)
          .syncPurchasesSilently(waitForServerMirror: true);
    } catch (error) {
      // No active store purchase, or RevenueCat is unreachable. The entitlement
      // layer keeps the last verified local state and exposes the check error.
      debugPrint(
        '[PremiumEntitlement] Store entitlement refresh failed: ${error.runtimeType}',
      );
    }
  }

  void _syncWithStoredState(SubscriptionAccountState accountState) {
    if (accountState.isPremiumPendingAuth) {
      state = state.copyWith(status: AuthStatus.pendingSignIn);
      return;
    }
    if (state.status == AuthStatus.authenticating) {
      return;
    }
    state = state.copyWith(status: AuthStatus.signedOut);
  }
}

/// Plain wording for the Supabase errors people actually meet while
/// signing in with an email code. Anything else keeps Supabase's text.
String? friendlyAuthApiError(AuthException error) {
  final code = error.code ?? '';
  final message = error.message.toLowerCase();
  if (code == 'otp_expired' ||
      message.contains('token has expired') ||
      (message.contains('invalid') && message.contains('token'))) {
    return "That code didn't work. Check it, or send a new one.";
  }
  if (code.contains('rate_limit') ||
      error.statusCode == '429' ||
      message.contains('for security purposes') ||
      message.contains('rate limit')) {
    return 'Please wait a minute before asking for another code.';
  }
  if (code == 'email_address_invalid' ||
      message.contains('invalid format') ||
      message.contains('unable to validate email')) {
    return 'Enter a valid email address.';
  }
  if (message.contains('error sending')) {
    return "We couldn't send the email just now. Try again in a few "
        'minutes.';
  }
  return null;
}

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) {
    final repository = ref.watch(authRepositoryProvider);
    return AuthController(ref, repository);
  },
);

final authSessionProvider = Provider<AuthSessionSummary>((ref) {
  final authState = ref.watch(authControllerProvider);
  return AuthSessionSummary(
    isSignedIn: authState.status == AuthStatus.signedIn,
    userId: authState.activeUserId,
    email: authState.activeEmail,
    provider: authState.activeProvider,
  );
});
