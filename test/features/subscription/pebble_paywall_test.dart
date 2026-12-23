import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pebble_routines/core/theme/colors.dart';
import 'package:pebble_routines/core/ui/readable_colors.dart';
import 'package:pebble_routines/features/auth/providers/auth_state_provider.dart';
import 'package:pebble_routines/features/subscription/data/purchase_repository.dart';
import 'package:pebble_routines/features/subscription/domain/user_tier.dart';
import 'package:pebble_routines/features/subscription/providers/cloud_backup_consent_provider.dart';
import 'package:pebble_routines/features/subscription/ui/pebble_paywall.dart';

void main() {
  testWidgets('UK launch prices match cards, CTA and renewal disclosure', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository([
            _premiumProduct(
              plan: BillingPlan.monthly,
              price: '£1.79',
              amount: 1.79,
              currency: 'GBP',
              offerToken: 'monthly-token',
            ),
            _premiumProduct(
              plan: BillingPlan.yearly,
              price: '£14.99',
              amount: 14.99,
              currency: 'GBP',
              perMonth: '£1.25',
              offerToken: 'yearly-token',
            ),
          ]),
        ),
      ],
    );

    expect(find.text('£1.79'), findsOneWidget);
    expect(find.text('£14.99'), findsOneWidget);
    expect(find.text('£1.25 a month'), findsOneWidget);
    expect(find.text('Continue with £14.99 a year'), findsOneWidget);
    expect(
      find.textContaining(
        'Personal Premium renews automatically at £14.99 per year until cancelled.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('small labels are readable and footer links are 44 high', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(),
        ),
      ],
    );
    final foundation = AppTheme.fromId(
      ThemeId.nordicNight,
    ).extension<PebbleDarkFoundation>()!;

    for (final label in ['Compare Free and Premium', 'Personal Premium']) {
      await _scrollUntilVisible(tester, find.text(label).first);
      final color = tester.widget<Text>(find.text(label).first).style!.color!;
      for (final bg in [foundation.bgBase, foundation.surfaceLow]) {
        expect(
          contrastRatio(color, bg),
          greaterThanOrEqualTo(kMinBodyTextContrast),
          reason: label,
        );
      }
    }

    for (final link in ['Restore purchase', 'Terms', 'Privacy']) {
      final finder = find.widgetWithText(TextButton, link);
      await _scrollUntilVisible(tester, finder);
      expect(
        tester.getSize(finder).height,
        greaterThanOrEqualTo(44),
        reason: link,
      );
    }
  });

  testWidgets('premium page renders the annual-first value screen', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(),
        ),
      ],
    );

    expect(find.byType(PageView), findsNothing);
    expect(find.text('Personal Premium'), findsOneWidget);
    expect(
      find.textContaining('Unlimited routines\nand steps.', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('See 21 days of history.'), findsOneWidget);
    expect(find.text('Compare Free and Premium'), findsOneWidget);
    expect(find.text('Routine builder'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Annual')).dy,
      lessThan(tester.getTopLeft(find.text('Monthly')).dy),
    );
    await _openComparison(tester);
    for (final label in [
      'Routines and steps',
      'Routine builder',
      'History',
      'Voice tips',
      'Photos per step',
      'Cloud backup',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(
      find.text("Say what it's for. Pebble writes the steps."),
      findsOneWidget,
    );

    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Annual'), findsOneWidget);
    expect(find.text('\$0.99'), findsWidgets);
    expect(find.text('\$6.99'), findsWidgets);

    expect(find.text('Continue with \$6.99 a year'), findsOneWidget);
    expect(find.textContaining('7-day free trial'), findsNothing);

    expect(find.text('Restore purchase'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    await _scrollUntilVisible(tester, find.text('Details'));
    final semantics = tester.ensureSemantics();
    for (final label in [
      'Subscription details',
      'Terms of Use',
      'Privacy Policy',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    semantics.dispose();
    expect(find.text('\u00c2\u00b7'), findsNothing);
    expect(
      find.text(
        'Personal Premium renews automatically at \$6.99 per year until cancelled.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Cancel anytime in Google Play'), findsNothing);
  });

  testWidgets('Subscription details opens the full disclosure', (tester) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(),
        ),
      ],
    );

    final link = find.text('Details');
    await _scrollUntilVisible(tester, link);
    await tester.tap(link);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Personal Premium Annual at \$6.99 per year.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Cancel anytime in Google Play'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Pebble also works free without Premium.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cancel anytime in Google Play'), findsNothing);
  });

  testWidgets('Free and Premium switch the values and the note', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(),
        ),
      ],
    );
    await _openComparison(tester);
    await _scrollUntilVisible(tester, find.text('Free'));
    const premiumNote = 'Backup starts after you sign in and turn it on.';
    const freeNote =
        'Pebble still works free. You can upgrade when you need more.';

    expect(find.text('Unlimited'), findsOneWidget);
    expect(find.text('AI writes it'), findsOneWidget);
    expect(find.text('21 days'), findsOneWidget);
    expect(find.text('Up to 4'), findsOneWidget);
    expect(find.text(premiumNote), findsOneWidget);
    expect(find.text('2 routines · 10 steps each'), findsNothing);

    await tester.tap(find.text('Free'));
    await tester.pumpAndSettle();
    expect(find.text('Unlimited'), findsNothing);
    expect(find.text('2 routines · 10 steps each'), findsOneWidget);
    expect(find.text('1 free build'), findsOneWidget);
    expect(find.text('48 hours'), findsOneWidget);
    expect(find.text(freeNote), findsOneWidget);
    expect(find.text(premiumNote), findsNothing);

    await tester.tap(find.text('Premium'));
    await tester.pumpAndSettle();
    expect(find.text('Unlimited'), findsOneWidget);
    expect(find.text(premiumNote), findsOneWidget);
    expect(find.text(freeNote), findsNothing);
  });

  testWidgets('premium CTA shows the monthly Google Play plan', (tester) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.monthly(),
        ),
      ],
    );

    expect(find.text('Continue with \$0.99 a month'), findsOneWidget);
  });

  testWidgets('premium CTA shows the yearly Google Play plan', (tester) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.yearly(),
        ),
      ],
    );

    expect(find.text('Continue with \$6.99 a year'), findsOneWidget);
    expect(find.text('BEST VALUE'), findsNothing);
  });

  testWidgets('uses the store equivalent and updates renewal on plan change', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository([
            _premiumProduct(
              plan: BillingPlan.monthly,
              price: '¥150',
              amount: 150,
              currency: 'JPY',
              offerToken: 'monthly-token',
            ),
            _premiumProduct(
              plan: BillingPlan.yearly,
              price: '¥1,200',
              amount: 1200,
              currency: 'JPY',
              perMonth: '¥100',
              offerToken: 'yearly-token',
            ),
          ]),
        ),
      ],
    );

    expect(find.text('¥100 a month'), findsOneWidget);
    expect(find.text('BEST VALUE'), findsNothing);
    expect(find.text('Continue with ¥1,200 a year'), findsOneWidget);
    final selectedPlan = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.inMutuallyExclusiveGroup == true &&
          widget.properties.selected == true,
    );
    expect(
      tester.widget<Semantics>(selectedPlan).properties.label,
      'Annual, ¥1,200 per year, equivalent to ¥100 a month',
    );
    final monthly = find.text('Monthly');
    await _scrollUntilVisible(tester, monthly);
    await tester.tap(monthly);
    await tester.pumpAndSettle();
    expect(find.text('Continue with ¥150 a month'), findsOneWidget);
    expect(
      tester.widget<Semantics>(selectedPlan).properties.label,
      'Monthly, ¥150 per month',
    );
    expect(
      find.textContaining(
        'Personal Premium renews automatically at ¥150 per month until cancelled.',
      ),
      findsOneWidget,
    );
  });

  for (final annual in [
    (amount: 12.0, currency: 'EUR', label: '12,00 €'),
    (amount: 13.0, currency: 'EUR', label: '13,00 €'),
    (amount: 9.0, currency: 'GBP', label: '£9.00'),
  ]) {
    testWidgets('no unverified saving or estimate for ${annual.label}', (
      tester,
    ) async {
      await _pumpPaywall(
        tester,
        overrides: [
          purchaseRepositoryProvider.overrideWith(
            (ref) => _PlanPurchaseRepository([
              _premiumProduct(
                plan: BillingPlan.monthly,
                price: '1,00 €',
                amount: 1,
                currency: 'EUR',
                offerToken: 'monthly-token',
              ),
              _premiumProduct(
                plan: BillingPlan.yearly,
                price: annual.label,
                amount: annual.amount,
                currency: annual.currency,
                offerToken: 'yearly-token',
              ),
            ]),
          ),
        ],
      );

      expect(find.text('BEST VALUE'), findsNothing);
      expect(find.text('/ year'), findsOneWidget);
      expect(find.textContaining('a month'), findsNothing);
      expect(find.text('Continue with ${annual.label} a year'), findsOneWidget);
    });
  }

  testWidgets('premium defaults to yearly when both base plans are available', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(),
        ),
      ],
    );

    expect(find.text('Continue with \$6.99 a year'), findsOneWidget);
  });

  testWidgets('a valid offer token cannot enable an unpriced annual plan', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository([
            _premiumProduct(
              plan: BillingPlan.yearly,
              price: ' ',
              offerToken: 'yearly-token',
            ),
          ]),
        ),
      ],
    );

    expect(find.textContaining('Continue with'), findsNothing);
    expect(
      find.textContaining('The annual plan is not available'),
      findsOneWidget,
    );
    expect(find.text('BEST VALUE'), findsNothing);
  });

  testWidgets('premium CTA disables when selected plan has no offer token', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.monthlyMissingOfferToken(),
        ),
      ],
    );

    final notice = find.textContaining(
      'The monthly plan is not available from Google Play right now.',
    );
    await _scrollUntilVisible(tester, notice);

    expect(notice, findsOneWidget);
    expect(find.textContaining('offer token'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('premium CTA disables when store products are unavailable', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        purchaseRepositoryProvider.overrideWith(
          (ref) => _UnavailablePurchaseRepository(),
        ),
      ],
    );

    await _scrollUntilVisible(tester, find.text('Store is not ready yet.'));

    expect(find.text('Prices unavailable'), findsOneWidget);
    expect(find.text('BEST VALUE'), findsNothing);
    expect(find.text('Store is not ready yet.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('Continue with'), findsNothing);
    expect(find.text('Loading'), findsNothing);
    // Restore, Terms and Privacy stay reachable even without prices.
    expect(find.text('Restore purchase'), findsOneWidget);
    expect(find.text('Terms'), findsOneWidget);
    expect(find.text('Privacy'), findsOneWidget);
  });

  testWidgets('Try again re-requests store products and shows the plans', (
    tester,
  ) async {
    final repository = _UnavailablePurchaseRepository(recoverOnRetry: true);
    await _pumpPaywall(
      tester,
      overrides: [purchaseRepositoryProvider.overrideWith((ref) => repository)],
    );

    final retry = find.text('Try again');
    await _scrollUntilVisible(tester, retry);
    await tester.tap(retry);
    await tester.pump();
    expect(repository.retryCount, 1);
    expect(find.text('Checking the store...'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Prices unavailable'), findsNothing);
    expect(find.text('Continue with \$6.99 a year'), findsOneWidget);
  });

  testWidgets('a store that never answers turns into Try again', (
    tester,
  ) async {
    final repository = _UnavailablePurchaseRepository(loading: true);
    await _pumpPaywall(
      tester,
      settle: false,
      overrides: [purchaseRepositoryProvider.overrideWith((ref) => repository)],
    );
    await tester.pump();
    expect(find.text('Checking the store...'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    await tester.pump(const Duration(seconds: 13));
    expect(find.text('Prices unavailable'), findsOneWidget);
    expect(find.textContaining('taking longer than usual'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  for (final size in const [Size(390, 844), Size(360, 640)]) {
    testWidgets('paywall at 2x text keeps the CTA, price and legal links visible '
        '(${size.width.toInt()}x${size.height.toInt()})', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await _pumpPaywall(
          tester,
          overrides: [
            purchaseRepositoryProvider.overrideWith(
              (ref) => _PlanPurchaseRepository.both(),
            ),
          ],
        );
        expect(tester.takeException(), isNull);

        final cta = find.text('Continue with\n\$6.99 a year');
        await _scrollUntilVisible(tester, cta);
        expect(tester.takeException(), isNull);
        final ctaRect = tester.getRect(cta);
        expect(ctaRect.top, greaterThanOrEqualTo(0));
        expect(ctaRect.bottom, lessThanOrEqualTo(size.height));
        // The label is not clipped by a fixed-height button.
        final button = find.ancestor(
          of: cta,
          matching: find.byType(FilledButton),
        );
        expect(
          tester.getRect(button.first).bottom,
          greaterThanOrEqualTo(ctaRect.bottom),
        );

        // Price, plan length and renewal terms sit with the button.
        expect(find.text('\$6.99'), findsWidgets);
        expect(
          find.textContaining(
            'Personal Premium renews automatically at \$6.99 per year until cancelled.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('renews automatically'), findsOneWidget);
        final restore = find.text('Restore purchase');
        await _scrollUntilVisible(tester, restore);
        for (final (label, price) in [
          ('Annual', '\$6.99'),
          ('Monthly', '\$0.99'),
        ]) {
          expect(
            tester.getTopLeft(find.text(price)).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(find.text(label)).dy),
          );
        }
        expect(
          tester.getCenter(find.text('Terms')).dy,
          tester.getCenter(find.text('Privacy')).dy,
        );
        await _openComparison(tester);
        await _scrollUntilVisible(tester, find.text('Free'));
        await tester.tap(find.text('Free'));
        await tester.pumpAndSettle();
        expect(find.text('48 hours'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('purchase cancellation quietly returns to the paywall', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        authSessionProvider.overrideWithValue(
          const AuthSessionSummary(
            isSignedIn: true,
            userId: '11111111-1111-1111-1111-111111111111',
            email: 'jamie@example.com',
            provider: 'google',
          ),
        ),
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(cancelPurchase: true),
        ),
      ],
    );

    final startButton = find.text('Continue with \$6.99 a year');
    await _scrollUntilVisible(tester, startButton);
    await tester.tap(startButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Personal Premium'), findsOneWidget);
  });

  testWidgets('purchase success while signed out explains local Premium', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        authSessionProvider.overrideWithValue(
          const AuthSessionSummary(
            isSignedIn: false,
            userId: null,
            email: null,
            provider: null,
          ),
        ),
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(),
        ),
      ],
    );

    final startButton = find.text('Continue with \$6.99 a year');
    await _scrollUntilVisible(tester, startButton);
    await tester.tap(startButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Premium activated'), findsOneWidget);
    expect(find.textContaining('Sign in to\nturn on backup.'), findsOneWidget);
    expect(
      find.text(
        'Back up your routines and photos so you can get them back on a new phone.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sign in to back up'), findsOneWidget);
    expect(find.text('Continue without sign-in'), findsOneWidget);
    expect(find.textContaining('PlatformException'), findsNothing);
  });

  testWidgets('purchase success while signed in offers one-tap backup', (
    tester,
  ) async {
    await _pumpPaywall(
      tester,
      overrides: [
        authSessionProvider.overrideWithValue(
          const AuthSessionSummary(
            isSignedIn: true,
            userId: '11111111-1111-1111-1111-111111111111',
            email: 'jamie@example.com',
            provider: 'google',
          ),
        ),
        cloudBackupConsentStateProvider.overrideWithValue(
          const CloudBackupConsentState(
            isLoading: false,
            record: null,
            lastError: null,
          ),
        ),
        purchaseRepositoryProvider.overrideWith(
          (ref) => _PlanPurchaseRepository.both(),
        ),
      ],
    );

    final startButton = find.text('Continue with \$6.99 a year');
    await _scrollUntilVisible(tester, startButton);
    await tester.tap(startButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Premium activated'), findsOneWidget);
    expect(find.text('Turn on backup'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    // The recorded statement is shown word for word above the button.
    expect(find.text(cloudBackupConsentText), findsOneWidget);
  });

  testWidgets('premium page dynamically displays App Store references on iOS', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _pumpPaywall(
        tester,
        overrides: [
          purchaseRepositoryProvider.overrideWith(
            (ref) => _PlanPurchaseRepository.monthlyMissingOfferToken(),
          ),
        ],
      );

      final notice = find.textContaining(
        'not available from the App Store right now',
      );
      await _scrollUntilVisible(tester, notice);

      expect(notice, findsOneWidget);
      expect(find.textContaining('App Store Connect'), findsNothing);
      expect(
        find.text('Renews automatically until cancelled.'),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Future<void> _pumpPaywall(
  WidgetTester tester, {
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.fromId(ThemeId.nordicNight),
        home: const PebblePaywall(),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Future<void> _openComparison(WidgetTester tester) async {
  final comparison = find.text('Compare Free and Premium');
  await _scrollUntilVisible(tester, comparison);
  await tester.tap(comparison);
  await tester.pumpAndSettle();
}

Future<void> _scrollUntilVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

class _UnavailablePurchaseRepository extends ChangeNotifier
    implements PurchaseRepository {
  _UnavailablePurchaseRepository({
    this.loading = false,
    this.recoverOnRetry = false,
  });

  bool loading;
  final bool recoverOnRetry;
  int retryCount = 0;
  bool _recovered = false;

  @override
  bool get isLoadingProducts => loading;

  @override
  Future<void> retryLoadProducts() async {
    retryCount += 1;
    loading = true;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    loading = false;
    _recovered = recoverOnRetry;
    notifyListeners();
  }

  @override
  bool get isPurchaseAvailable => _recovered;

  @override
  bool get billingAvailable => _recovered;

  @override
  DateTime? get lastPurchaseCheckAt => null;

  @override
  Set<String> get loadedProductIds => const <String>{};

  @override
  String? get manageSubscriptionsUrl => null;

  @override
  List<PremiumProduct> get personalPremiumProducts => _recovered
      ? [
          _premiumProduct(
            plan: BillingPlan.yearly,
            price: '\$6.99',
            offerToken: 'yearly-token',
          ),
          _premiumProduct(
            plan: BillingPlan.monthly,
            price: '\$0.99',
            offerToken: 'monthly-token',
          ),
        ]
      : getPlaceholderPremiumCatalog(isPurchasable: false);

  @override
  String? get unavailableReason => _recovered
      ? null
      : loading
      ? 'Loading store products...'
      : 'Store is not ready yet.';

  @override
  Future<PurchaseResult> purchasePersonalPremium(BillingPlan plan) {
    throw StateError('Store is not ready yet.');
  }

  @override
  Future<PurchaseResult> restorePurchases() {
    throw StateError('Store is not ready yet.');
  }

  @override
  Future<void> syncPurchasesSilently({
    bool waitForServerMirror = false,
  }) async {}

  @override
  Future<void> logOut() async {}
}

class _PlanPurchaseRepository extends ChangeNotifier
    implements PurchaseRepository {
  @override
  bool get isLoadingProducts => false;

  @override
  Future<void> retryLoadProducts() async {}
  _PlanPurchaseRepository(this._products, {this.cancelPurchase = false});

  factory _PlanPurchaseRepository.monthly() {
    return _PlanPurchaseRepository([
      _premiumProduct(
        plan: BillingPlan.monthly,
        price: '\$0.99',
        offerToken: 'monthly-token',
      ),
    ]);
  }

  factory _PlanPurchaseRepository.yearly() {
    return _PlanPurchaseRepository([
      _premiumProduct(
        plan: BillingPlan.yearly,
        price: '\$6.99',
        offerToken: 'yearly-token',
      ),
    ]);
  }

  factory _PlanPurchaseRepository.both({bool cancelPurchase = false}) {
    return _PlanPurchaseRepository([
      _premiumProduct(
        plan: BillingPlan.yearly,
        price: '\$6.99',
        offerToken: 'yearly-token',
      ),
      _premiumProduct(
        plan: BillingPlan.monthly,
        price: '\$0.99',
        offerToken: 'monthly-token',
      ),
    ], cancelPurchase: cancelPurchase);
  }

  factory _PlanPurchaseRepository.monthlyMissingOfferToken() {
    return _PlanPurchaseRepository([
      _premiumProduct(plan: BillingPlan.monthly, price: '\$0.99'),
    ]);
  }

  final List<PremiumProduct> _products;
  final bool cancelPurchase;

  @override
  bool get isPurchaseAvailable =>
      _products.any((product) => product.hasValidOfferToken);

  @override
  bool get billingAvailable => true;

  @override
  DateTime? get lastPurchaseCheckAt => DateTime.utc(2026, 5, 18);

  @override
  Set<String> get loadedProductIds => {PebbleProductIds.personalPremium};

  @override
  String? get manageSubscriptionsUrl =>
      'https://play.google.com/store/account/subscriptions';

  @override
  List<PremiumProduct> get personalPremiumProducts => _products;

  @override
  String? get unavailableReason => null;

  @override
  Future<PurchaseResult> purchasePersonalPremium(BillingPlan plan) async {
    if (cancelPurchase) {
      throw const PurchaseCancelledException();
    }
    return const PurchaseResult(
      tier: UserTier.personalPremium,
      plan: BillingPlan.monthly,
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
      message: 'Personal Premium restored from RevenueCat.',
    );
  }

  @override
  Future<void> syncPurchasesSilently({
    bool waitForServerMirror = false,
  }) async {}

  @override
  Future<void> logOut() async {}
}

PremiumProduct _premiumProduct({
  required BillingPlan plan,
  required String price,
  double? amount,
  String? currency,
  String? perMonth,
  String? offerToken,
}) {
  final isYearly = plan == BillingPlan.yearly;
  return PremiumProduct(
    productId: PebbleProductIds.personalPremium,
    basePlanId: isYearly ? PebbleBasePlanIds.yearly : PebbleBasePlanIds.monthly,
    plan: plan,
    title: isYearly ? 'Yearly' : 'Monthly',
    priceLabel: price,
    price: amount,
    currencyCode: currency,
    pricePerMonthLabel: perMonth,
    detailLabel: isYearly
        ? 'per year. Best value.'
        : 'per month. Cancel anytime.',
    offerToken: offerToken,
    isPurchasable: true,
  );
}
