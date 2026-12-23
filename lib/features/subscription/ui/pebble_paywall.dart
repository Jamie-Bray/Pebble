import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:pebble_routines/core/config/legal_links.dart';
import 'package:pebble_routines/core/theme/colors.dart';
import 'package:pebble_routines/core/theme/pebble_fonts.dart';
import 'package:pebble_routines/core/ui/pebble_buttons.dart';
import 'package:pebble_routines/core/ui/pebble_simple_sheet.dart';
import 'package:pebble_routines/core/ui/pebble_navigation.dart';
import 'package:pebble_routines/core/ui/readable_colors.dart';
import 'package:pebble_routines/core/ui/zen_notifications.dart';
import 'package:pebble_routines/features/auth/providers/auth_state_provider.dart';
import 'package:pebble_routines/features/subscription/data/models/cloud_access_state.dart';
import 'package:pebble_routines/features/subscription/data/fair_use_policy.dart';
import 'package:pebble_routines/features/subscription/data/purchase_repository.dart';
import 'package:pebble_routines/features/subscription/domain/routine_limit_policy.dart';
import 'package:pebble_routines/features/subscription/domain/subscription_lifecycle.dart';
import 'package:pebble_routines/features/subscription/providers/cloud_access_provider.dart';
import 'package:pebble_routines/features/subscription/providers/cloud_backup_consent_provider.dart';
import 'package:pebble_routines/features/subscription/providers/subscription_provider.dart';
import 'package:pebble_routines/features/subscription/ui/premium_landscape.dart';

enum PremiumEntrySource {
  general,
  premiumTheme,
  backup,
  routineLimit,
  stepLimit,
  guidanceAudio,
  proofPhotoLimit,
  aiBuilder,
}

extension PremiumEntrySourceParsing on PremiumEntrySource {
  String get queryValue {
    return switch (this) {
      PremiumEntrySource.general => 'general',
      PremiumEntrySource.premiumTheme => 'premium_theme',
      PremiumEntrySource.backup => 'backup',
      PremiumEntrySource.routineLimit => 'routine_limit',
      PremiumEntrySource.stepLimit => 'step_limit',
      PremiumEntrySource.guidanceAudio => 'guidance_audio',
      PremiumEntrySource.proofPhotoLimit => 'proof_photo_limit',
      PremiumEntrySource.aiBuilder => 'ai_builder',
    };
  }
}

String premiumRoute({PremiumEntrySource source = PremiumEntrySource.general}) {
  return source == PremiumEntrySource.general
      ? '/premium'
      : '/premium?source=${source.queryValue}';
}

enum PlanType { monthly, annual }

extension PlanTypeMapping on PlanType {
  BillingPlan get billingPlan {
    return switch (this) {
      PlanType.monthly => BillingPlan.monthly,
      PlanType.annual => BillingPlan.yearly,
    };
  }

  String get label {
    return switch (this) {
      PlanType.monthly => 'Monthly',
      PlanType.annual => 'Annual',
    };
  }

  String get ctaCadence {
    return switch (this) {
      PlanType.monthly => 'month',
      PlanType.annual => 'year',
    };
  }
}

final premiumPaywallPlanProvider = StateProvider.autoDispose<PlanType>(
  (ref) => PlanType.annual,
);

enum StorePlatform { googlePlay, appStore, other }

extension StorePlatformRuntime on StorePlatform {
  static StorePlatform get current {
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => StorePlatform.appStore,
      TargetPlatform.android => StorePlatform.googlePlay,
      _ => StorePlatform.other,
    };
  }
}

class PremiumPaywallCopy {
  const PremiumPaywallCopy._({
    required this.storeName,
    required this.storeNameInSentence,
    required this.renewalLine,
    required this.purchaseErrorLine,
    required this.consoleName,
  });

  final String storeName;

  /// [storeName] as it reads mid-sentence ("from the App Store").
  final String storeNameInSentence;
  final String renewalLine;
  final String purchaseErrorLine;
  final String consoleName;

  static PremiumPaywallCopy forPlatform(StorePlatform platform) {
    return switch (platform) {
      StorePlatform.appStore => const PremiumPaywallCopy._(
        storeName: 'App Store',
        storeNameInSentence: 'the App Store',
        renewalLine:
            'Renews automatically unless cancelled at least 24 hours before the end of the current period. Payment is charged to your Apple ID when you confirm. Cancel anytime in the App Store subscription settings. Pebble also works free without Premium.',
        purchaseErrorLine: "The App Store couldn't finish that. Try again.",
        consoleName: 'App Store Connect',
      ),
      StorePlatform.googlePlay => const PremiumPaywallCopy._(
        storeName: 'Google Play',
        storeNameInSentence: 'Google Play',
        renewalLine:
            'Renews automatically until cancelled. Cancel anytime in Google Play subscription settings. Pebble also works free without Premium.',
        purchaseErrorLine: "Google Play couldn't finish that. Try again.",
        consoleName: 'Play Console',
      ),
      StorePlatform.other => const PremiumPaywallCopy._(
        storeName: 'the store',
        storeNameInSentence: 'the store',
        renewalLine:
            'Renews automatically until cancelled. Cancel anytime through your app store subscription settings. Pebble also works free without Premium.',
        purchaseErrorLine: "The store couldn't finish that. Try again.",
        consoleName: 'store console',
      ),
    };
  }
}

/// Where the paywall is with the store's product list.
enum PaywallStoreState {
  /// Products are still being requested.
  loading,

  /// At least one plan can be bought.
  ready,

  /// The store answered without usable products, failed, or is taking too
  /// long. The paywall says so and offers Try again.
  unavailable,
}

class PebblePaywall extends ConsumerStatefulWidget {
  const PebblePaywall({super.key});

  @override
  ConsumerState<PebblePaywall> createState() => _PebblePaywallState();
}

class _PebblePaywallState extends ConsumerState<PebblePaywall> {
  /// How long the paywall waits on the store before it stops saying
  /// "Checking" and offers Try again instead. Sandbox stores can stall.
  static const _slowStoreTimeout = Duration(seconds: 12);

  final ScrollController _scrollController = ScrollController();
  bool _busy = false;
  bool _retryingStore = false;
  bool _storeIsSlow = false;
  Timer? _slowStoreTimer;

  @override
  void initState() {
    super.initState();
    _startSlowStoreTimer();
  }

  @override
  void dispose() {
    _slowStoreTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _startSlowStoreTimer() {
    _slowStoreTimer?.cancel();
    _storeIsSlow = false;
    _slowStoreTimer = Timer(_slowStoreTimeout, () {
      if (mounted) setState(() => _storeIsSlow = true);
    });
  }

  Future<void> _retryStore() async {
    if (_retryingStore) return;
    setState(() {
      _retryingStore = true;
      _startSlowStoreTimer();
    });
    try {
      await ref.read(purchaseRepositoryProvider).retryLoadProducts();
    } catch (error) {
      debugPrint('Paywall store retry failed: ${error.runtimeType}');
    } finally {
      if (mounted) setState(() => _retryingStore = false);
    }
  }

  PaywallStoreState _storeState(PurchaseRepository repository) {
    if (repository.isPurchaseAvailable) return PaywallStoreState.ready;
    final loading = repository.isLoadingProducts || _retryingStore;
    if (loading && !_storeIsSlow) return PaywallStoreState.loading;
    return PaywallStoreState.unavailable;
  }

  String _storeUnavailableMessage(PurchaseRepository repository) {
    if (repository.isLoadingProducts || _retryingStore) {
      return '${_platformCopy.storeName} is taking longer than usual to '
          'answer. Check your connection and try again.';
    }
    final reason = repository.unavailableReason?.trim();
    if (reason != null && reason.isNotEmpty) return reason;
    return 'Prices could not be loaded from '
        '${_platformCopy.storeNameInSentence}. Check your connection and '
        'try again.';
  }

  PremiumPaywallCopy get _platformCopy =>
      PremiumPaywallCopy.forPlatform(StorePlatformRuntime.current);

  void _dismissPaywall() {
    // While a purchase is being verified, leaving would drop the
    // confirmation (and first-time backup consent) sheet on the floor.
    if (_busy) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    if (rootNavigator.canPop()) {
      rootNavigator.pop();
    }
  }

  Future<void> _startPremium() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final products = ref
          .read(purchaseRepositoryProvider)
          .personalPremiumProducts;
      final selectedPlan = _effectiveSelectedPlan(
        products,
        ref.read(premiumPaywallPlanProvider).billingPlan,
      );
      final result = await ref
          .read(purchaseRepositoryProvider)
          .purchasePersonalPremium(selectedPlan);
      await _continueAfterPurchase(result);
    } catch (error) {
      if (error is PurchaseCancelledException) return;
      if (error is PurchasePendingException ||
          (error is PurchaseFlowException && error.isPending)) {
        // Payment is in progress with the store: real news, not a failure.
        _showNotice(
          error is PurchasePendingException
              ? error.message
              : (error as PurchaseFlowException).message,
          title: 'Payment pending',
          type: NotificationType.info,
        );
        return;
      }
      _showNotice(
        _purchaseErrorMessage(error),
        title: 'Purchase not completed',
        type: NotificationType.error,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _restorePurchase() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(purchaseRepositoryProvider)
          .restorePurchases();
      await _continueAfterPurchase(result);
    } catch (error) {
      _showNotice(
        _purchaseErrorMessage(error),
        title: "Couldn't restore",
        type: NotificationType.error,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _continueAfterPurchase(PurchaseResult result) async {
    if (!mounted) return;
    // One confirmation per purchase: the sheet (or a single toast below) is
    // it. Stacking a "Premium is on" toast on top of the activation sheet
    // said the same thing twice.
    final auth = ref.read(authSessionProvider);
    if (!auth.isSignedIn) {
      await _showPostPurchaseSignInPrompt();
      return;
    }
    var consent = ref.read(cloudBackupConsentStateProvider);
    if (consent.isLoading) {
      await ref.read(cloudBackupConsentControllerProvider.notifier).load();
      if (!mounted) return;
      consent = ref.read(cloudBackupConsentStateProvider);
    }
    if (consent.isAccepted) {
      // Backup was already set up for this account (e.g. a resubscribe), so
      // there is nothing left to ask — but the moment still deserves a real
      // confirmation, not a toast that vanishes over the account screen.
      try {
        await ref
            .read(authControllerProvider.notifier)
            .refreshCloudAccessAfterEntitlementChange(
              refreshEntitlement: false,
            );
      } catch (_) {
        // Backup catches up on the next app resume; Premium itself is on.
      }
      if (!mounted) return;
      final backupIsOn =
          ref.read(personalCloudAccessProvider).status ==
          PersonalCloudAccessStatus.available;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        isScrollControlled: true,
        builder: (dialogContext) =>
            _PremiumResubscribedSheet(backupIsOn: backupIsOn),
      );
      if (mounted) {
        context.go('/account-hub');
      }
      return;
    }
    await _showPostPurchaseBackupPrompt();
  }

  Future<void> _showPostPurchaseBackupPrompt() async {
    await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      isScrollControlled: true,
      isDismissible: false,
      builder: (dialogContext) => const _PostPurchaseBackupSheet(),
    );
    if (!mounted) return;
    // No toast on top of the landing screen: the account hub shows the live
    // backup status, and the sheet was the confirmation moment.
    context.go('/account-hub');
  }

  Future<void> _showPostPurchaseSignInPrompt() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      isScrollControlled: true,
      builder: (dialogContext) => const _PremiumActivatedSheet(),
    );
    if (!mounted) return;
    if (result == true) {
      context.go('/sign-in');
      return;
    }
    context.go('/account-hub');
  }

  void _showNotice(
    String message, {
    required String title,
    required NotificationType type,
  }) {
    if (!mounted) return;
    switch (type) {
      case NotificationType.success:
        ZenNotifications.showSuccess(context, title: title, message: message);
      case NotificationType.info:
        ZenNotifications.showInfo(context, title: title, message: message);
      case NotificationType.warning:
        ZenNotifications.showWarning(context, title: title, message: message);
      case NotificationType.error:
        ZenNotifications.showError(context, title: title, message: message);
    }
  }

  Future<void> _openManageSubscriptions() async {
    final url = ref.read(purchaseRepositoryProvider).manageSubscriptionsUrl;
    if (url == null || url.isEmpty) {
      _showNotice(
        'Subscription management is not available on this phone.',
        title: 'Not available',
        type: NotificationType.warning,
      );
      return;
    }
    await _openLegalUrl(url);
  }

  Future<void> _openLegalUrl(String url) async {
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      _showNotice(
        "Couldn't open that page.",
        title: "Couldn't open",
        type: NotificationType.error,
      );
    }
  }

  String _purchaseErrorMessage(Object error) {
    if (error is PurchaseFlowException) {
      return error.message;
    }
    var message = error.toString().replaceFirst('Exception: ', '').trim();
    if (message.startsWith('PlatformException')) {
      return _platformCopy.purchaseErrorLine;
    }
    if (message.startsWith('Bad state: ')) {
      message = message.substring('Bad state: '.length).trim();
    } else if (message.startsWith('Bad state:')) {
      message = message.substring('Bad state:'.length).trim();
    }
    if (message.isNotEmpty) {
      return message;
    }
    return _platformCopy.purchaseErrorLine;
  }

  @override
  Widget build(BuildContext context) {
    final parentTheme = Theme.of(context);
    final foundation = context.darkFoundation;
    final paywallTheme = parentTheme.copyWith(
      scaffoldBackgroundColor: foundation.bgBase,
      colorScheme: parentTheme.colorScheme.copyWith(
        surface: foundation.bgBase,
        onSurface: foundation.textPrimary,
      ),
      textTheme: PebbleFonts.sansTextTheme(parentTheme.textTheme).apply(
        bodyColor: foundation.textPrimary,
        displayColor: foundation.textPrimary,
      ),
    );

    // An active subscriber should never be sold to. During a purchase the
    // busy flag keeps the normal layout up so the post-purchase sheets play
    // out over it rather than the screen swapping underneath them.
    final alreadyPremium =
        !_busy &&
        ref.watch(subscriptionLifecycleProvider).phase ==
            SubscriptionLifecyclePhase.activePremium;
    if (alreadyPremium) {
      return Theme(
        data: paywallTheme,
        child: Builder(
          builder: (context) => _AlreadyPremiumScreen(
            onDone: _dismissPaywall,
            onManagePlan: _openManageSubscriptions,
          ),
        ),
      );
    }

    return Theme(
      data: paywallTheme,
      child: Builder(
        builder: (context) {
          final purchaseRepository = ref.watch(purchaseRepositoryProvider);
          final storeState = _storeState(purchaseRepository);
          final products = purchaseRepository.personalPremiumProducts;
          final selectedPlan = _effectiveSelectedPlan(
            products,
            ref.watch(premiumPaywallPlanProvider).billingPlan,
          );
          final selectedProduct = _selectedProduct(products, selectedPlan);
          final selectedPlanPurchasable = _canBuy(selectedProduct);
          final purchasesEnabled =
              storeState == PaywallStoreState.ready && selectedPlanPurchasable;
          final String? storeNotice = switch (storeState) {
            PaywallStoreState.unavailable =>
              purchaseRepository.unavailableReason == null &&
                      !selectedPlanPurchasable &&
                      selectedProduct.priceLabel.trim().isNotEmpty
                  ? _planUnavailableMessage(selectedProduct.plan, _platformCopy)
                  : _storeUnavailableMessage(purchaseRepository),
            PaywallStoreState.ready when !selectedPlanPurchasable =>
              _planUnavailableMessage(selectedProduct.plan, _platformCopy),
            _ => null,
          };

          final pricing = _Pricing(
            products: products,
            selectedPlan: selectedPlan,
            storeState: storeState,
            storeNotice: storeNotice,
            retrying: _retryingStore,
            busy: _busy,
            purchasesEnabled: purchasesEnabled,
            platformCopy: _platformCopy,
            onStartPremium: _startPremium,
            onRetryStore: _retryStore,
            onRestorePurchase: _busy || storeState == PaywallStoreState.loading
                ? null
                : _restorePurchase,
            onOpenLegalUrl: _openLegalUrl,
          );

          // No backing out while the store sheet is mid-purchase.
          return PopScope(
            canPop: !_busy,
            child: Scaffold(
              backgroundColor: foundation.bgBase,
              body: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        10,
                        4,
                        20,
                        4,
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: MaterialLocalizations.of(
                              context,
                            ).backButtonTooltip,
                            onPressed: _busy ? null : _dismissPaywall,
                            icon: const Icon(Icons.arrow_back, size: 22),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                'Personal Premium',
                                style: TextStyle(
                                  color: foundation.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        padding: EdgeInsets.only(
                          bottom: 24 + MediaQuery.paddingOf(context).bottom,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 540),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const PremiumLandscape(),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const _PremiumPitch(),
                                      pricing,
                                      const SizedBox(height: 10),
                                      const _PlanComparison(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Post-purchase sheet for signed-in buyers: Premium is confirmed and backup
/// turns on with one tap, right here — no trip through account settings and
/// no separate consent checkbox screen.
class _PostPurchaseBackupSheet extends ConsumerStatefulWidget {
  const _PostPurchaseBackupSheet();

  @override
  ConsumerState<_PostPurchaseBackupSheet> createState() =>
      _PostPurchaseBackupSheetState();
}

class _PostPurchaseBackupSheetState
    extends ConsumerState<_PostPurchaseBackupSheet> {
  bool _busy = false;

  Future<void> _turnOnBackup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(cloudBackupConsentControllerProvider.notifier).accept();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ZenNotifications.showError(
        context,
        title: "Couldn't turn on backup",
        message:
            "Premium is on. Pebble will try backup again when you're online.",
      );
      Navigator.of(context).pop(false);
      return;
    }
    // The consent record is what matters; the first backup pass is
    // best-effort here and self-heals on the next app start or resume.
    try {
      await ref
          .read(authControllerProvider.notifier)
          .refreshCloudAccessAfterEntitlementChange(refreshEntitlement: false);
    } catch (_) {}
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final accent = _premiumGlow(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: foundation.surfaceLow,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: accent.withValues(alpha: 0.42), width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 26, 28, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PremiumActivatedIcon(accent: accent),
                const SizedBox(height: 20),
                Text(
                  'Premium activated',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: _premiumAccentText(context),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.25,
                  ),
                ),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(
                    style: _serifStyle(context, fontSize: 28, height: 1.14),
                    children: [
                      const TextSpan(text: 'Turn on backup\nfor '),
                      TextSpan(
                        text: 'this account?',
                        style: TextStyle(
                          color: _premiumAccentText(context),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                // The statement recorded by accept(), word for word, right
                // above the button that agrees to it.
                const PebbleStatementBox(text: cloudBackupConsentText),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton(
                    onPressed: _busy ? null : _turnOnBackup,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      shape: const StadiumBorder(),
                    ),
                    child: _busy
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2.4,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Theme.of(context).colorScheme.onPrimary,
                              ),
                            ),
                          )
                        : const Text(
                            'Turn on backup',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: foundation.textSecondary,
                      side: BorderSide(
                        color: foundation.borderSubtle.withValues(alpha: 0.86),
                      ),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Not now'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PremiumActivatedSheet extends StatelessWidget {
  const _PremiumActivatedSheet();

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final accent = _premiumGlow(context);
    final mediaQuery = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mediaQuery.viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: foundation.surfaceLow,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(color: accent.withValues(alpha: 0.42), width: 1),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.34),
                blurRadius: 34,
                offset: const Offset(0, -12),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 14, 28, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: foundation.surfaceHigh,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 28),
                  _PremiumActivatedIcon(accent: accent),
                  const SizedBox(height: 24),
                  Text(
                    'Premium activated',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: _premiumAccentText(context),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.25,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text.rich(
                    TextSpan(
                      style: _serifStyle(context, fontSize: 30, height: 1.12),
                      children: [
                        const TextSpan(text: 'Sign in to\n'),
                        TextSpan(
                          text: 'turn on backup.',
                          style: TextStyle(
                            color: _premiumAccentText(context),
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    "Back up your routines and photos so you can get them back on a new phone.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: foundation.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w300,
                      height: 1.62,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onPrimary,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text(
                        'Sign in to back up',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: foundation.textSecondary,
                        side: BorderSide(
                          color: foundation.borderSubtle.withValues(
                            alpha: 0.86,
                          ),
                        ),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Continue without sign-in'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'You can sign in later from Your account.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.readableSecondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w300,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Replaces the sales layout when the account already has active Premium:
/// confirmation of what is on, a route to plan management, and a way out.
class _AlreadyPremiumScreen extends StatelessWidget {
  const _AlreadyPremiumScreen({
    required this.onDone,
    required this.onManagePlan,
  });

  final VoidCallback onDone;
  final VoidCallback onManagePlan;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final accent = _premiumGlow(context);
    return Scaffold(
      backgroundColor: foundation.bgBase,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 72, 28, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _PremiumActivatedIcon(accent: accent),
                      const SizedBox(height: 24),
                      Text(
                        'Personal Premium',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: accent,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.25,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text.rich(
                        TextSpan(
                          style: _serifStyle(
                            context,
                            fontSize: 30,
                            height: 1.12,
                          ),
                          children: [
                            const TextSpan(text: 'You already\nhave '),
                            TextSpan(
                              text: 'Premium.',
                              style: TextStyle(
                                color: accent,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Everything in Premium is already on for this phone. To '
                        'change or cancel your plan, use your app store\'s '
                        'subscription settings.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: foundation.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w300,
                          height: 1.62,
                        ),
                      ),
                      const SizedBox(height: 22),
                      const Row(
                        children: [
                          Expanded(
                            child: _PremiumActivatedPill(
                              value: '21 days',
                              label: 'History',
                            ),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: _PremiumActivatedPill(
                              value: 'Cloud',
                              label: 'Backup',
                            ),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: _PremiumActivatedPill(
                              value: 'Unlimited',
                              label: 'Routines',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: FilledButton(
                          onPressed: onDone,
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.onPrimary,
                            shape: const StadiumBorder(),
                          ),
                          child: const Text(
                            'Done',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: OutlinedButton(
                          onPressed: onManagePlan,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: foundation.textSecondary,
                            side: BorderSide(
                              color: foundation.borderSubtle.withValues(
                                alpha: 0.86,
                              ),
                            ),
                            shape: const StadiumBorder(),
                          ),
                          child: const Text('Manage plan'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: PebbleBackButton(
                onPressed: onDone,
                backgroundColor: foundation.textPrimary.withValues(alpha: 0.12),
                iconColor: foundation.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Post-purchase sheet for a resubscribe: sign-in and backup consent are
/// already in place, so this is pure confirmation — what turned on, and one
/// button out.
class _PremiumResubscribedSheet extends StatelessWidget {
  const _PremiumResubscribedSheet({required this.backupIsOn});

  final bool backupIsOn;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final accent = _premiumGlow(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: foundation.surfaceLow,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: accent.withValues(alpha: 0.42), width: 1),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.34),
              blurRadius: 34,
              offset: const Offset(0, -12),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 14, 28, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: foundation.surfaceHigh,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 28),
                _PremiumActivatedIcon(accent: accent),
                const SizedBox(height: 24),
                Text(
                  'Premium activated',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.25,
                  ),
                ),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(
                    style: _serifStyle(context, fontSize: 30, height: 1.12),
                    children: [
                      const TextSpan(text: 'Premium is\n'),
                      TextSpan(
                        text: 'active again.',
                        style: TextStyle(
                          color: accent,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                Text(
                  backupIsOn
                      ? 'Backup is already on for this account, so your '
                            'routines, history and proof photos will carry on '
                            'backing up.'
                      : 'Backup is set up for this account. Pebble will '
                            'reconnect it in the background.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: foundation.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w300,
                    height: 1.62,
                  ),
                ),
                const SizedBox(height: 22),
                const Row(
                  children: [
                    Expanded(
                      child: _PremiumActivatedPill(
                        value: '21 days',
                        label: 'History',
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: _PremiumActivatedPill(
                        value: 'Cloud',
                        label: 'Backup',
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: _PremiumActivatedPill(
                        value: 'Unlimited',
                        label: 'Routines',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Divider(
                  height: 1,
                  color: foundation.borderSubtle.withValues(alpha: 0.72),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Done',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PremiumActivatedIcon extends StatelessWidget {
  const _PremiumActivatedIcon({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      alignment: Alignment.center,
      child: Icon(LucideIcons.shieldCheck, color: accent, size: 34),
    );
  }
}

class _PremiumActivatedPill extends StatelessWidget {
  const _PremiumActivatedPill({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: foundation.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: foundation.borderSubtle.withValues(alpha: 0.62),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: _serifStyle(context, fontSize: 18, height: 1),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foundation.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PremiumPitch extends StatelessWidget {
  const _PremiumPitch();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                style: _serifStyle(context, fontSize: 32, height: 1.08),
                children: [
                  const TextSpan(text: 'Unlimited routines\nand steps'),
                  TextSpan(
                    text: '.',
                    style: TextStyle(
                      color: context.readableAccentText(
                        const Color(0xffab4d30),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'See ${ProofMediaFairUsePolicy.cloudRetentionDays} days of history. '
            'Back up your routines and photos if you choose.',
            style: TextStyle(
              color: context.readableSecondaryText,
              fontSize: 15,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compare the two tiers separately from the choice of billing period.
class _PlanComparison extends StatefulWidget {
  const _PlanComparison();

  @override
  State<_PlanComparison> createState() => _PlanComparisonState();
}

class _PlanComparisonState extends State<_PlanComparison> {
  bool _showFree = false;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final shape = Border.symmetric(
      horizontal: BorderSide(color: foundation.borderSubtle),
    );
    return ExpansionTile(
      shape: shape,
      collapsedShape: shape,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 16),
      title: Text(
        'Compare Free and Premium',
        style: TextStyle(
          color: foundation.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      children: [
        _TierSwitch(
          showFree: _showFree,
          onChanged: (value) => setState(() => _showFree = value),
        ),
        const SizedBox(height: 12),
        for (final row in _comparisonRows)
          _ComparisonRowView(row: row, showFree: _showFree),
        const SizedBox(height: 8),
        Text(
          _showFree
              ? 'Pebble still works free. You can upgrade when you need more.'
              : 'Backup starts after you sign in and turn it on.',
          style: TextStyle(
            color: context.readableSecondaryText,
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

/// Small two-option pill: Premium | Free. Each option keeps a 44px target.
class _TierSwitch extends StatelessWidget {
  const _TierSwitch({required this.showFree, required this.onChanged});

  final bool showFree;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    return Semantics(
      container: true,
      label: 'Compare plans',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: foundation.textPrimary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: foundation.borderSubtle.withValues(alpha: 0.7),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            children: [
              Expanded(
                child: _TierOption(
                  'Premium',
                  selected: !showFree,
                  onTap: () => onChanged(false),
                ),
              ),
              Expanded(
                child: _TierOption(
                  'Free',
                  selected: showFree,
                  onTap: () => onChanged(true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TierOption extends StatelessWidget {
  const _TierOption(this.label, {required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = _premiumGlow(context);
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: label,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          constraints: const BoxConstraints(minWidth: 67, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.16) : null,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? _premiumAccentText(context)
                  : context.readableSecondaryText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ComparisonRow {
  const _ComparisonRow(this.label, this.premium, this.free, {this.hint});

  final String label;
  final String premium;
  final String free;

  /// Quiet second line under the label.
  final String? hint;
}

/// Free limits come from the same constants the rest of the app enforces.
const _freeLimits = RoutineLimitPolicy(
  hasPremiumRoutineAccess: false,
  isInGrace: false,
);

final _comparisonRows = [
  _ComparisonRow(
    'Routines and steps',
    'Unlimited',
    '${_freeLimits.freeRoutineLimit} routines · '
        '${_freeLimits.freeStepLimit} steps each',
  ),
  const _ComparisonRow(
    'Routine builder',
    'AI writes it',
    // Free gets one AI build (RoutineAiStatus.freeBuildUsed).
    '1 free build',
    hint: "Say what it's for. Pebble writes the steps.",
  ),
  const _ComparisonRow(
    'History',
    '${ProofMediaFairUsePolicy.cloudRetentionDays} days',
    '${ProofMediaFairUsePolicy.localRetentionHours} hours',
  ),
  const _ComparisonRow('Voice tips', 'Included', 'Not included'),
  const _ComparisonRow('Photos per step', 'Up to 4', '1'),
  const _ComparisonRow('Cloud backup', 'Optional', 'Not included'),
];

class _ComparisonRowView extends StatelessWidget {
  const _ComparisonRowView({required this.row, required this.showFree});

  final _ComparisonRow row;
  final bool showFree;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: foundation.borderSubtle)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(row.label, style: const TextStyle(fontSize: 14)),
                Text(
                  showFree ? row.free : row.premium,
                  style: TextStyle(
                    color: _premiumAccentText(context),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (row.hint != null) ...[
            const SizedBox(height: 4),
            Text(
              row.hint!,
              style: TextStyle(
                color: context.readableSecondaryText,
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Pricing extends StatelessWidget {
  const _Pricing({
    required this.products,
    required this.selectedPlan,
    required this.storeState,
    required this.storeNotice,
    required this.retrying,
    required this.busy,
    required this.purchasesEnabled,
    required this.platformCopy,
    required this.onStartPremium,
    required this.onRetryStore,
    required this.onRestorePurchase,
    required this.onOpenLegalUrl,
  });

  final List<PremiumProduct> products;
  final BillingPlan selectedPlan;
  final PaywallStoreState storeState;
  final String? storeNotice;
  final bool retrying;
  final bool busy;
  final bool purchasesEnabled;
  final PremiumPaywallCopy platformCopy;

  final VoidCallback onStartPremium;
  final VoidCallback onRetryStore;
  final VoidCallback? onRestorePurchase;
  final ValueChanged<String> onOpenLegalUrl;

  @override
  Widget build(BuildContext context) {
    final selectedProduct = _selectedProduct(products, selectedPlan);
    final storeUnavailable = storeState == PaywallStoreState.unavailable;
    // The plan the button buys, once its price is known. Its name, length and
    // price lead the disclosure (App Store guideline 3.1.2).
    final plan = _planTypeForBillingPlan(selectedProduct.plan);
    final charge = purchasesEnabled
        ? '${selectedProduct.priceLabel} per ${plan.ctaCadence}'
        : null;
    final summary = charge == null
        ? ''
        : 'Personal Premium ${plan.label} at $charge. ';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PlanToggle(
          busy: busy,
          products: products,
          selectedPlan: selectedPlan,
          storeState: storeState,
        ),
        if (storeNotice != null) ...[
          const SizedBox(height: 12),
          _UnavailableNotice(
            title: storeUnavailable ? 'Prices unavailable' : null,
            message: storeNotice!,
          ),
        ],
        const SizedBox(height: 16),
        if (storeUnavailable)
          _PremiumActionButton(
            key: const ValueKey('paywall-retry-store'),
            busy: retrying,
            enabled: true,
            icon: LucideIcons.refreshCw,
            label: 'Try again',
            semanticsLabel: 'Try loading prices again',
            onPressed: onRetryStore,
          )
        else
          _PremiumActionButton(
            busy: busy,
            enabled: purchasesEnabled,
            showSpinnerLabel: storeState == PaywallStoreState.loading,
            label: storeState == PaywallStoreState.loading
                ? 'Checking the store...'
                : _ctaLabel(context, selectedProduct),
            onPressed: onStartPremium,
          ),
        const SizedBox(height: 11),
        _FinePrint(charge: charge),
        const SizedBox(height: 4),
        _FooterLinks(
          onRestorePurchase: onRestorePurchase,
          onShowDetails: () => showPebbleSimpleSheet<void>(
            context: context,
            builder: (sheetContext) => PebbleSimpleSheet(
              title: 'Subscription details',
              body: '$summary${platformCopy.renewalLine}',
              primaryLabel: 'Done',
              onPrimary: () => Navigator.of(sheetContext).pop(),
              secondaryLabel: null,
            ),
          ),
          onOpenLegalUrl: onOpenLegalUrl,
        ),
      ],
    );
  }
}

class _PlanToggle extends ConsumerWidget {
  const _PlanToggle({
    required this.products,
    required this.selectedPlan,
    required this.storeState,
    required this.busy,
  });

  final List<PremiumProduct> products;
  final BillingPlan selectedPlan;
  final PaywallStoreState storeState;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Presentation order only. Leave the store's fallback selection alone.
    final rows = _sortedProducts(products).reversed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final product in rows)
          _PlanOption(
            product: product,
            storeState: storeState,
            selected: product.plan == selectedPlan,
            onTap:
                busy ||
                    storeState != PaywallStoreState.ready ||
                    !_canBuy(product)
                ? null
                : () {
                    ref.read(premiumPaywallPlanProvider.notifier).state =
                        _planTypeForBillingPlan(product.plan);
                  },
          ),
      ],
    );
  }
}

class _PlanOption extends StatelessWidget {
  const _PlanOption({
    required this.product,
    required this.storeState,
    required this.selected,
    required this.onTap,
  });

  final PremiumProduct product;
  final PaywallStoreState storeState;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final accent = _premiumAccentText(context);
    final plan = _planTypeForBillingPlan(product.plan);
    final available = storeState == PaywallStoreState.ready && _canBuy(product);
    final equivalent = available && plan == PlanType.annual
        ? product.pricePerMonthLabel?.trim()
        : null;
    final price = available
        ? product.priceLabel
        : storeState == PaywallStoreState.loading
        ? 'Checking price'
        : 'Price unavailable';
    final showTick = selected && available;
    final radius = BorderRadius.circular(16);
    final paper = showTick
        ? Color.alphaBlend(accent.withValues(alpha: .08), foundation.bgBase)
        : foundation.bgBase;
    final secondary = ensureContrast(
      context.readableSecondaryText,
      backgrounds: [paper],
      strongest: foundation.textPrimary,
    );
    final details = <Widget>[
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            plan.label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: foundation.textPrimary,
            ),
          ),
          if (equivalent != null && equivalent.isNotEmpty)
            Text(
              '$equivalent a month',
              style: TextStyle(fontSize: 13, color: secondary),
            ),
        ],
      ),
      Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            price,
            style: TextStyle(
              color: available ? foundation.textPrimary : secondary,
              fontSize: available ? 18 : 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (available)
            Text(
              '/ ${plan.ctaCadence}',
              style: TextStyle(fontSize: 14, color: foundation.textPrimary),
            ),
        ],
      ),
    ];
    final largeType = MediaQuery.textScalerOf(context).scale(15) >= 21;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: showTick,
      inMutuallyExclusiveGroup: true,
      excludeSemantics: true,
      label: [
        plan.label,
        if (available)
          '${product.priceLabel} per ${plan.ctaCadence}'
        else
          price,
        if (equivalent != null && equivalent.isNotEmpty)
          'equivalent to $equivalent a month',
      ].join(', '),
      onTap: onTap,
      child: Material(
        color: paper,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: showTick
                ? accent
                : foundation.textPrimary.withValues(alpha: .28),
            width: showTick ? 2 : 1,
          ),
          borderRadius: radius,
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 66),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
            child: Row(
              children: [
                Container(
                  height: 21,
                  width: 21,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: showTick ? accent : null,
                    border: Border.all(color: showTick ? accent : secondary),
                  ),
                  child: showTick
                      ? Icon(
                          LucideIcons.check,
                          size: 15,
                          color: foundation.bgBase,
                        )
                      : null,
                ),
                const SizedBox(width: 11),
                // Move the entire price below the name for large type and
                // longer currencies. Never shrink or ellipsise store prices.
                Expanded(
                  child: largeType
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: details,
                        )
                      : Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 4,
                          children: details,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PremiumActionButton extends StatelessWidget {
  const _PremiumActionButton({
    super.key,
    required this.busy,
    required this.enabled,
    required this.label,
    required this.onPressed,
    this.icon,
    this.semanticsLabel,
    this.showSpinnerLabel = false,
  });

  final bool busy;
  final bool enabled;
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final String? semanticsLabel;

  /// Shows a small spinner beside [label] (store still loading).
  final bool showSpinnerLabel;

  @override
  Widget build(BuildContext context) {
    // The app's one primary button: same colour, shape and type as every
    // other screen's main action.
    return PebbleButton.primary(
      label: label,
      icon: icon,
      busy: busy || showSpinnerLabel,
      semanticsLabel: semanticsLabel,
      onPressed: enabled ? onPressed : null,
    );
  }
}

class _FinePrint extends StatelessWidget {
  const _FinePrint({required this.charge});

  /// The actual recurring charge, never the estimated monthly equivalent.
  final String? charge;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Text(
        charge == null
            ? 'Renews automatically until cancelled.'
            : 'Personal Premium renews automatically at $charge until cancelled.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.readableSecondaryText,
          fontSize: 13,
          height: 1.45,
        ),
      ),
    );
  }
}

class _FooterLinks extends StatelessWidget {
  const _FooterLinks({
    required this.onRestorePurchase,
    required this.onShowDetails,
    required this.onOpenLegalUrl,
  });

  final VoidCallback? onRestorePurchase;
  final VoidCallback onShowDetails;
  final ValueChanged<String> onOpenLegalUrl;

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
      foregroundColor: _premiumAccentText(context),
      minimumSize: const Size(44, 44),
      padding: EdgeInsets.zero,
      textStyle: PebbleFonts.sans(fontSize: 12.5, fontWeight: FontWeight.w500),
    );

    Widget link(String text, String label, VoidCallback? onPressed) {
      return TextButton(
        onPressed: onPressed,
        style: style,
        child: Text(text, semanticsLabel: label, textAlign: TextAlign.center),
      );
    }

    // Wrap related actions as pairs so Privacy never trails a row of three.
    final linkGap = MediaQuery.textScalerOf(context).scale(12.5) > 16
        ? 24.0
        : 12.0;
    return Wrap(
      alignment: WrapAlignment.spaceAround,
      spacing: 16,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: linkGap,
          children: [
            link('Restore purchase', 'Restore purchase', onRestorePurchase),
            link('Details', 'Subscription details', onShowDetails),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: linkGap,
          children: [
            link('Terms', 'Terms of Use', () => onOpenLegalUrl(pebbleTermsUrl)),
            link(
              'Privacy',
              'Privacy Policy',
              () => onOpenLegalUrl(pebblePrivacyPolicyUrl),
            ),
          ],
        ),
      ],
    );
  }
}

class _UnavailableNotice extends StatelessWidget {
  const _UnavailableNotice({required this.message, this.title});

  final String? title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final accent = _premiumGlow(context);
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: foundation.surfaceLow.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.32)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  title == null ? LucideIcons.info : LucideIcons.cloudOff,
                  color: accent,
                  size: 17,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null) ...[
                      Text(
                        title!,
                        style: TextStyle(
                          color: foundation.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                    ],
                    Text(
                      message,
                      style: TextStyle(
                        color: foundation.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _serifStyle(
  BuildContext context, {
  required double fontSize,
  double height = 1,
}) {
  final foundation = context.darkFoundation;
  return PebbleFonts.serif(
    color: foundation.textPrimary,
    fontSize: fontSize,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: height,
  );
}

/// The paywall's accent is the app's own action colour (the theme primary),
/// not a re-saturated variant, so the CTA matches every other screen.
Color _premiumGlow(BuildContext context) =>
    Theme.of(context).colorScheme.primary;

/// [_premiumGlow] for small accent text: firmed up toward the text colour
/// only where the theme's primary is too faint to read (never saturated).
Color _premiumAccentText(BuildContext context) =>
    context.readableAccentText(_premiumGlow(context));

List<PremiumProduct> _sortedProducts(List<PremiumProduct> products) {
  return [
    ...products.where((product) => product.plan == BillingPlan.monthly),
    ...products.where((product) => product.plan == BillingPlan.yearly),
  ];
}

PremiumProduct _selectedProduct(
  List<PremiumProduct> products,
  BillingPlan selectedPlan,
) {
  return products.firstWhere(
    (product) => product.plan == selectedPlan,
    orElse: () {
      final sorted = _sortedProducts(products);
      if (sorted.isNotEmpty) return sorted.first;
      return selectedPlan == BillingPlan.yearly
          ? _fallbackYearlyProduct
          : _fallbackMonthlyProduct;
    },
  );
}

BillingPlan _effectiveSelectedPlan(
  List<PremiumProduct> products,
  BillingPlan selectedPlan,
) {
  final hasSelectedPlan = products.any(
    (product) => product.plan == selectedPlan && _canBuy(product),
  );
  if (hasSelectedPlan) {
    return selectedPlan;
  }
  final purchasableProducts = _sortedProducts(products.where(_canBuy).toList());
  if (purchasableProducts.isNotEmpty) {
    return purchasableProducts.first.plan;
  }
  final hasSelectedProduct = products.any(
    (product) => product.plan == selectedPlan,
  );
  if (hasSelectedProduct) {
    return selectedPlan;
  }
  return products.isEmpty ? selectedPlan : _sortedProducts(products).first.plan;
}

PlanType _planTypeForBillingPlan(BillingPlan plan) {
  return switch (plan) {
    BillingPlan.monthly => PlanType.monthly,
    BillingPlan.yearly => PlanType.annual,
  };
}

bool _hasPrice(PremiumProduct product) =>
    product.isPurchasable && product.priceLabel.trim().isNotEmpty;

bool _canBuy(PremiumProduct product) =>
    _hasPrice(product) && product.hasValidOfferToken;

String _ctaLabel(BuildContext context, PremiumProduct product) {
  if (!_hasPrice(product)) {
    return 'Price unavailable';
  }
  final plan = _planTypeForBillingPlan(product.plan);
  // Avoid leaving just “year” or “month” on the second line.
  final separator = MediaQuery.textScalerOf(context).scale(17) >= 22
      ? '\n'
      : ' ';
  return 'Continue with$separator${product.priceLabel} a ${plan.ctaCadence}';
}

String _planUnavailableMessage(BillingPlan plan, PremiumPaywallCopy copy) {
  final cadence = plan == BillingPlan.yearly ? 'Annual' : 'Monthly';
  final lowerCadence = plan == BillingPlan.yearly ? 'annual' : 'monthly';
  // The cause is a store setup issue; say so in the logs, not to customers.
  debugPrint(
    '[Paywall] $cadence plan has no purchasable offer. Check the '
    '$lowerCadence base plan offer token in ${copy.consoleName}.',
  );
  return 'The $lowerCadence plan is not available from '
      '${copy.storeNameInSentence} right now. Try again in a moment.';
}

const _fallbackMonthlyProduct = PremiumProduct(
  productId: PebbleProductIds.personalPremium,
  basePlanId: PebbleBasePlanIds.monthly,
  plan: BillingPlan.monthly,
  title: 'Monthly',
  priceLabel: '',
  detailLabel: 'per month',
  isPurchasable: false,
);

const _fallbackYearlyProduct = PremiumProduct(
  productId: PebbleProductIds.personalPremium,
  basePlanId: PebbleBasePlanIds.yearly,
  plan: BillingPlan.yearly,
  title: 'Annual',
  priceLabel: '',
  detailLabel: 'per year',
  badgeLabel: 'Best value',
  isPurchasable: false,
);
