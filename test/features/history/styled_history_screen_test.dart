import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pebble_routines/core/database/local_db.dart';
import 'package:pebble_routines/features/account_backup/providers/account_status_mapper.dart';
import 'package:pebble_routines/features/history/providers/routine_history_vm.dart';
import 'package:pebble_routines/features/history/ui/styled_history_screen.dart';
import 'package:pebble_routines/features/routines/execution/data/services/routine_session_proof_storage.dart';
import 'package:pebble_routines/features/routines/list/providers/routine_list_provider.dart';
import 'package:pebble_routines/features/subscription/providers/premium_feature_policy_provider.dart';

class _SignedOut extends Fake implements AccountStatusPresentation {
  @override
  bool get showRunSyncState => false;
}

class _LocalPremium extends Fake implements PremiumFeaturePolicy {
  @override
  bool get hasPremiumHistoryRetention => true;
}

class _NoPhotos extends Fake implements RoutineSessionProofStorage {}

RoutineRun _run(String name, DateTime at) => RoutineRun(
  id: name,
  routineId: name,
  routineTitle: name,
  finishedAt: at,
  updatedAt: at,
  stepCompletionData: '{"steps":[{"completed":true},{"skipped":true}]}',
  ownerUserId: null,
  syncStatus: 'localOnly',
  lastSyncedAt: null,
  syncMetadataJson: null,
);

Future<void> _pump(
  WidgetTester tester,
  List<RoutineRun> runs, {
  int hidden = 0,
}) async {
  tester.view.physicalSize = const Size(360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        routineListProvider.overrideWith((ref) => Stream.value(<Routine>[])),
        routineHistoryVmProvider.overrideWithValue(AsyncData(runs)),
        hiddenHistoryRunCountProvider.overrideWithValue(hidden),
        premiumFeaturePolicyProvider.overrideWithValue(_LocalPremium()),
        accountStatusPresentationProvider.overrideWithValue(_SignedOut()),
        routineSessionProofStorageProvider.overrideWithValue(_NoPhotos()),
      ],
      child: const MaterialApp(home: Scaffold(body: StyledHistoryScreen())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('History separates the visible count from older hidden runs', (
    tester,
  ) async {
    await _pump(tester, [_run('Keys', DateTime.now())], hidden: 3);
    expect(find.textContaining('1 run shown'), findsOneWidget);
    expect(find.text('3 older runs hidden'), findsOneWidget);
  });

  testWidgets(
    'History sorts a copy, groups local dates and preserves skipped steps',
    (tester) async {
      final today = DateUtils.dateOnly(DateTime.now());
      final yesterday = DateUtils.addDaysToDate(today, -1);
      final runs = List<RoutineRun>.unmodifiable([
        _run('Bedtime', yesterday.toUtc()),
        _run('Front door', today.toUtc()),
      ]);
      await _pump(tester, runs);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Front door')).dy,
        lessThan(tester.getTopLeft(find.text('Bedtime')).dy),
      );
      expect(find.textContaining('1 skipped'), findsNWidgets(2));
      expect(find.textContaining('Free shows'), findsNothing);
      expect(runs.first.routineTitle, 'Bedtime');
    },
  );

  testWidgets('A search from Home shows its query and can be cleared', (
    tester,
  ) async {
    await _pump(tester, [_run('Keys', DateTime.now())]);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(StyledHistoryScreen)),
    );
    container.read(historySearchQueryProvider.notifier).state = 'Absent';
    await tester.pumpAndSettle();
    expect(find.text('Absent'), findsOneWidget);
    expect(find.text('No matching routines'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(find.text('Keys'), findsOneWidget);
    expect(find.text('No matching routines'), findsNothing);
  });
}
