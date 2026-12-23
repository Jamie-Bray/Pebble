import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:pebble_routines/core/theme/pebble_fonts.dart';
import 'package:pebble_routines/core/theme/routine_palette.dart';
import 'package:pebble_routines/features/routines/data/models/routine_icon_catalog.dart';
import 'package:pebble_routines/core/database/local_db.dart';
import 'package:pebble_routines/core/ui/adaptive_layout.dart';
import 'package:pebble_routines/core/ui/pebble_stones.dart';
import 'package:pebble_routines/core/ui/readable_colors.dart';
import 'package:pebble_routines/core/ui/pebble_confirmation_sheet.dart';
import 'package:pebble_routines/core/ui/pebble_photo_gallery_viewer.dart';
import 'package:pebble_routines/features/account_backup/providers/account_status_mapper.dart';
import 'package:pebble_routines/features/history/domain/run_step_tally.dart';
import 'package:pebble_routines/features/history/ui/routine_run_detail_screen.dart';
import 'package:pebble_routines/features/history/providers/routine_history_vm.dart';
import 'package:pebble_routines/features/routines/list/providers/routine_list_provider.dart';
import 'package:pebble_routines/features/routines/execution/data/models/routine_session.dart';
import 'package:pebble_routines/features/routines/execution/data/services/routine_session_proof_storage.dart';
import 'package:pebble_routines/features/subscription/providers/premium_feature_policy_provider.dart';
import 'package:pebble_routines/features/subscription/ui/pebble_paywall.dart';
import 'package:pebble_routines/core/theme/colors.dart';
import 'package:pebble_routines/core/ui/zen_error_view.dart';
import 'package:pebble_routines/core/ui/pebble_navigation.dart';
import 'package:pebble_routines/core/ui/pebble_time.dart';

// History View Modes
enum HistoryViewMode { timeline, vault }

final historyViewModeProvider = StateProvider<HistoryViewMode>(
  (ref) => HistoryViewMode.timeline,
);

final historySearchQueryProvider = StateProvider<String?>((ref) => null);
final isSearchVisibleProvider = StateProvider<bool>((ref) => false);

class StyledHistoryScreen extends ConsumerStatefulWidget {
  const StyledHistoryScreen({super.key});

  @override
  ConsumerState<StyledHistoryScreen> createState() =>
      _StyledHistoryScreenState();
}

class _StyledHistoryScreenState extends ConsumerState<StyledHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runsAsync = ref.watch(routineHistoryVmProvider);
    final routinesAsync = ref.watch(routineListProvider);
    final incomingQuery = ref.watch(historySearchQueryProvider);
    final viewMode = ref.watch(historyViewModeProvider);
    final isSearchVisible = ref.watch(isSearchVisibleProvider);
    final proofStorage = ref.watch(routineSessionProofStorageProvider);
    final premiumPolicy = ref.watch(premiumFeaturePolicyProvider);
    final backupStatus = ref.watch(accountStatusPresentationProvider);
    final hiddenCount = ref.watch(hiddenHistoryRunCountProvider);

    return runsAsync.when(
      loading: () => const _ThemeScaffold(
        child: Center(child: CircularProgressIndicator.adaptive()),
      ),
      error: (e, _) => const _ThemeScaffold(
        child: ZenErrorView(
          title: "Couldn't load your history",
          message: 'Close Pebble and open it again.',
        ),
      ),
      data: (runs) {
        return routinesAsync.when(
          loading: () => const _ThemeScaffold(
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
          error: (e, _) => const _ThemeScaffold(
            child: ZenErrorView(
              title: "Couldn't load your routines",
              message: 'Close Pebble and open it again.',
            ),
          ),
          data: (routines) {
            final byId = <String, Routine>{
              for (final r in routines) r.id.toString(): r,
              for (final r in routines)
                if (r.cloudId != null && r.cloudId!.isNotEmpty) r.cloudId!: r,
            };

            if (incomingQuery != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted ||
                    ref.read(historySearchQueryProvider) != incomingQuery) {
                  return;
                }
                _searchController.text = incomingQuery;
                ref.read(isSearchVisibleProvider.notifier).state = true;
                ref.read(historySearchQueryProvider.notifier).state = null;
              });
            }

            final query = _searchController.text.trim().toLowerCase();
            // Keep the provider's list untouched when sorting or filtering.
            final filtered =
                runs
                    .where(
                      (run) =>
                          query.isEmpty ||
                          run.routineTitle.toLowerCase().contains(query),
                    )
                    .toList()
                  ..sort((a, b) => b.finishedAt.compareTo(a.finishedAt));

            return _ThemeScaffold(
              child: Column(
                children: [
                  _buildUnifiedHeader(
                    context,
                    ref,
                    isSearchVisible,
                    filtered.length,
                    storedOnPhone: filtered.any(
                      (run) =>
                          _syncStateForRun(run) == _HistorySyncState.localOnly,
                    ),
                  ),

                  Expanded(
                    child: query.isNotEmpty && filtered.isEmpty
                        ? const _HistoryEmpty(
                            title: 'No matching routines',
                            message: 'Try another name or clear your search.',
                          )
                        : viewMode == HistoryViewMode.timeline
                        ? _buildTimelineView(
                            filtered,
                            byId,
                            proofStorage,
                            premiumPolicy,
                            backupStatus,
                            hiddenCount: query.isEmpty ? hiddenCount : 0,
                          )
                        : _buildVaultView(filtered, byId, proofStorage),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildUnifiedHeader(
    BuildContext context,
    WidgetRef ref,
    bool isSearchVisible,
    int count, {
    required bool storedOnPhone,
  }) {
    return SafeArea(
      bottom: false,
      child: AdaptiveContentWidth(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: isSearchVisible
                        ? _SlimSearchField(
                            controller: _searchController,
                            focusNode: _searchFocusNode,
                            onChanged: (_) => setState(() {}),
                          )
                        : Text(
                            'History',
                            semanticsLabel: 'History',
                            style: PebbleFonts.serif(
                              fontSize: 34,
                              height: 1.12,
                              color: context.darkFoundation.textPrimary,
                            ),
                          ),
                  ),
                  IconButton(
                    tooltip: isSearchVisible ? 'Close search' : 'Search',
                    onPressed: () {
                      ref.read(isSearchVisibleProvider.notifier).state =
                          !isSearchVisible;
                      if (isSearchVisible) {
                        _searchController.clear();
                      } else {
                        _searchFocusNode.requestFocus();
                      }
                    },
                    icon: Icon(
                      isSearchVisible ? LucideIcons.x : LucideIcons.search,
                      color: context.darkFoundation.textPrimary,
                    ),
                  ),
                ],
              ),
              if (!isSearchVisible && count > 0)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    _historySubtitle(
                      count: count,
                      storedOnPhone: storedOnPhone,
                    ),
                    style: TextStyle(
                      fontSize: 14,
                      color: context.readableSecondaryText,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              _buildHistoryTabs(ref),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryTabs(WidgetRef ref) {
    final mode = ref.watch(historyViewModeProvider);
    final foundation = context.darkFoundation;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: foundation.borderSubtle)),
      ),
      child: Row(
        children: [
          _HistoryTab(
            label: 'Timeline',
            isSelected: mode == HistoryViewMode.timeline,
            onTap: () {
              ref.read(historyViewModeProvider.notifier).state =
                  HistoryViewMode.timeline;
            },
          ),
          _HistoryTab(
            label: 'Photos',
            isSelected: mode == HistoryViewMode.vault,
            onTap: () {
              ref.read(historyViewModeProvider.notifier).state =
                  HistoryViewMode.vault;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineView(
    List<RoutineRun> filtered,
    Map<String, Routine> byId,
    RoutineSessionProofStorage proofStorage,
    PremiumFeaturePolicy premiumPolicy,
    AccountStatusPresentation backupStatus, {
    required int hiddenCount,
  }) {
    if (filtered.isEmpty) {
      if (hiddenCount > 0) {
        return _buildHiddenOnlyState(context, hiddenCount);
      }
      return const _HistoryEmpty(
        title: 'Nothing here yet',
        message: 'When you finish a routine, it shows up here with the time.',
      );
    }

    // Group by local calendar day instead of subtracting 24-hour intervals.
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = DateUtils.addDaysToDate(today, -1);
    final grouped = <DateTime, List<RoutineRun>>{};
    for (final run in filtered) {
      final day = DateUtils.dateOnly(run.finishedAt.toLocal());
      (grouped[day] ??= []).add(run);
    }
    final days = grouped.keys.toList();
    final showFooter =
        hiddenCount > 0 ||
        (!premiumPolicy.hasPremiumHistoryRetention &&
            !premiumPolicy.isStoreLoading &&
            !premiumPolicy.isStoreUnavailable &&
            _searchController.text.trim().isEmpty);
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(storedRoutineRunsProvider),
      child: AdaptiveContentWidth(
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 108),
          itemCount: days.length + (showFooter ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == days.length) {
              return _HistoryBackupFooter(hiddenCount: hiddenCount);
            }
            final day = days[index];
            final runs = grouped[day]!;
            final label = day == today
                ? 'Today'
                : day == yesterday
                ? 'Yesterday'
                : DateFormat.EEEE().format(day);
            final date = day.year == today.year
                ? DateFormat.MMMd().format(day)
                : DateFormat.yMMMd().format(day);
            final foundation = context.darkFoundation;
            return Padding(
              padding: EdgeInsets.only(
                bottom: index == days.length - 1 ? 8 : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Semantics(
                      header: true,
                      child: Wrap(
                        spacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            label,
                            style: PebbleFonts.serif(
                              fontSize: 24,
                              color: foundation.textPrimary,
                            ),
                          ),
                          Text(
                            date,
                            style: TextStyle(
                              fontSize: 14,
                              color: context.readableSecondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (final (i, run) in runs.indexed)
                    _TimelineEntry(
                      key: ValueKey(run.id),
                      run: run,
                      routine: byId[run.routineId],
                      first: i == 0,
                      last: i == runs.length - 1,
                      proofStorage: proofStorage,
                      showSyncState: backupStatus.showRunSyncState,
                      onDismiss: () => _confirmDismissRun(context, ref, run),
                      onManage: () =>
                          _showManageRunSheet(context, ref, run, proofStorage),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildVaultView(
    List<RoutineRun> runs,
    Map<String, Routine> byId,
    RoutineSessionProofStorage proofStorage,
  ) {
    return FutureBuilder<List<_VaultPhoto>>(
      future: _collectAvailableVaultPhotos(runs, byId, proofStorage),
      builder: (context, snapshot) {
        final allPhotos = snapshot.data ?? const <_VaultPhoto>[];
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        if (allPhotos.isEmpty) return _buildVaultEmptyState();

        return LayoutBuilder(
          builder: (context, constraints) {
            // Phones keep 2 columns; wider screens step up so photo
            // thumbnails stay a sensible size instead of growing huge.
            final columns = adaptiveGridColumns(constraints.maxWidth);
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 110),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                childAspectRatio: 1,
              ),
              itemCount: allPhotos.length,
              itemBuilder: (context, index) {
                return _VaultGridItem(
                  photo: allPhotos[index],
                  photos: allPhotos,
                  photoIndex: index,
                  proofStorage: proofStorage,
                );
              },
            );
          },
        );
      },
    );
  }

  Future<List<_VaultPhoto>> _collectAvailableVaultPhotos(
    List<RoutineRun> runs,
    Map<String, Routine> byId,
    RoutineSessionProofStorage proofStorage,
  ) async {
    final allPhotos = <_VaultPhoto>[];
    for (final run in runs) {
      if (run.stepCompletionData == null) continue;
      try {
        final data =
            jsonDecode(run.stepCompletionData!) as Map<String, dynamic>;
        final steps = data['steps'] as List<dynamic>? ?? [];
        for (var i = 0; i < steps.length; i++) {
          final step = steps[i] as Map<String, dynamic>;
          final completedAtStr = step['completedAt'] as String?;
          final completedAt = completedAtStr != null
              ? DateTime.parse(completedAtStr)
              : run.finishedAt;

          var stepLabel = 'Step ${i + 1}';
          if (step['label'] != null && (step['label'] as String).isNotEmpty) {
            stepLabel = step['label'] as String;
          } else {
            final r = byId[run.routineId];
            if (r != null) {
              try {
                final rSteps = jsonDecode(r.stepsJson) as List<dynamic>;
                if (i < rSteps.length) {
                  final rStep = rSteps[i] as Map<String, dynamic>;
                  stepLabel = (rStep['label'] as String?) ?? 'Step ${i + 1}';
                }
              } catch (_) {}
            }
          }

          final proofAssets = step['proofAssets'] as List<dynamic>? ?? [];
          if (proofAssets.isNotEmpty) {
            for (final rawAsset in proofAssets) {
              if (rawAsset is! Map) continue;
              final asset = RoutineSessionProofAsset.fromJson(
                Map<String, dynamic>.from(rawAsset),
              );
              if (asset.localRelativePath.isEmpty) continue;
              if (!await _proofExists(
                proofStorage,
                asset.localRelativePath,
                asset,
              )) {
                continue;
              }
              allPhotos.add(
                _VaultPhoto(
                  path: asset.localRelativePath,
                  asset: asset,
                  timestamp: asset.capturedAt,
                  label: stepLabel,
                  run: run,
                ),
              );
            }
            continue;
          }

          final photos = step['photos'] as List<dynamic>? ?? [];
          for (final photoPath in photos) {
            final path = photoPath.toString();
            if (!await _proofExists(proofStorage, path, null)) continue;
            allPhotos.add(
              _VaultPhoto(
                path: path,
                asset: null,
                timestamp: completedAt,
                label: stepLabel,
                run: run,
              ),
            );
          }
        }
      } catch (_) {
        // Skip malformed run data.
      }
    }

    allPhotos.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return allPhotos;
  }

  Future<bool> _proofExists(
    RoutineSessionProofStorage proofStorage,
    String storedPath,
    RoutineSessionProofAsset? asset,
  ) async {
    final file = asset == null
        ? await proofStorage.resolveStoredFile(storedPath)
        : await proofStorage.resolveProofAssetFile(asset);
    return file != null && file.existsSync();
  }

  Widget _buildVaultEmptyState() => const _HistoryEmpty(
    title: 'No photos yet',
    message: 'Photos you take during a routine show up here.',
  );

  Widget _buildHiddenOnlyState(
    BuildContext context,
    int hiddenCount,
  ) => _HistoryEmpty(
    title: 'Nothing in the last 48 hours',
    message:
        '${_olderRunsSaved(hiddenCount)}. Personal Premium shows your full 21 days.',
    action: TextButton(
      onPressed: () =>
          context.push(premiumRoute(source: PremiumEntrySource.backup)),
      child: const Text('See all 21 days'),
    ),
  );

  String _historySubtitle({required int count, required bool storedOnPhone}) {
    final noun = count == 1 ? 'run' : 'runs';
    return '$count $noun shown${storedOnPhone ? ' · Saved on this phone' : ''}';
  }

  Future<void> _showManageRunSheet(
    BuildContext context,
    WidgetRef ref,
    RoutineRun run,
    RoutineSessionProofStorage proofStorage,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.darkFoundation.surfaceLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        final foundation = sheetContext.darkFoundation;
        final photoRefs = _collectRunPhotoRefs(run);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: foundation.borderSubtle,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  run.routineTitle.isEmpty ? 'Routine run' : run.routineTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: foundation.textPrimary,
                  ),
                ),
                const SizedBox(height: 18),
                _HistorySheetAction(
                  icon: LucideIcons.history,
                  label: 'View run',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RoutineRunDetailScreen(run: run),
                      ),
                    );
                  },
                ),
                if (photoRefs.isNotEmpty)
                  _HistorySheetAction(
                    icon: LucideIcons.images,
                    label: 'View photos',
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      await _openRunPhotoGallery(
                        context,
                        run,
                        proofStorage,
                        photoRefs,
                      );
                    },
                  ),
                _HistorySheetAction(
                  icon: LucideIcons.trash2,
                  label: 'Delete this run',
                  isDestructive: true,
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await _showDeleteRunConfirmation(context, ref, run);
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showDeleteRunConfirmation(
    BuildContext context,
    WidgetRef ref,
    RoutineRun run,
  ) async {
    final confirmed = await _confirmDeleteRun(context, run);
    if (confirmed) {
      await deleteSingleRun(ref, run.id);
    }
  }

  Future<bool> _confirmDeleteRun(BuildContext context, RoutineRun run) async {
    final confirmed = await showPebbleConfirmationSheet(
      context: context,
      title: 'Delete this run?',
      body: "It'll be removed from your history. You can't undo this.",
      confirmLabel: 'Delete run',
      isDestructive: true,
    );
    return confirmed == true;
  }

  Future<bool> _confirmDismissRun(
    BuildContext context,
    WidgetRef ref,
    RoutineRun run,
  ) async {
    final confirmed = await _confirmDeleteRun(context, run);
    if (confirmed) {
      await deleteSingleRun(ref, run.id);
    }
    return confirmed;
  }

  Future<void> _openRunPhotoGallery(
    BuildContext context,
    RoutineRun run,
    RoutineSessionProofStorage proofStorage,
    List<_RunPhotoRef> photoRefs,
  ) async {
    final availableRefs = <_RunPhotoRef>[];
    for (final photo in photoRefs) {
      final file = photo.asset == null
          ? await proofStorage.resolveStoredFile(photo.path)
          : await proofStorage.resolveProofAssetFile(photo.asset!);
      if (file != null && file.existsSync()) {
        availableRefs.add(photo);
      }
    }
    if (availableRefs.isEmpty) {
      return;
    }

    final galleryPhotos = availableRefs
        .map(
          (photo) => PebbleGalleryPhoto(
            id: photo.path,
            storedPath: photo.path,
            title: photo.label,
            subtitle: DateFormat.yMMMd().add_jm().format(photo.timestamp),
          ),
        )
        .toList();

    if (!context.mounted) {
      return;
    }
    return PebblePhotoGalleryViewer.open(
      context,
      photos: galleryPhotos,
      initialIndex: 0,
      resolvePhotoFile: (storedPath) async {
        _RunPhotoRef? match;
        for (final ref in availableRefs) {
          if (ref.path == storedPath) {
            match = ref;
            break;
          }
        }
        if (match?.asset != null) {
          return proofStorage.resolveProofAssetFile(match!.asset!);
        }
        return proofStorage.resolveStoredFile(storedPath);
      },
      bottomBuilder: (context, index) {
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RoutineRunDetailScreen(run: run),
                ),
              );
            },
            icon: const Icon(LucideIcons.history, size: 18),
            label: const Text('View run'),
          ),
        );
      },
    );
  }
}

/* ---------- History controls and timeline ---------- */

class _ThemeScaffold extends StatelessWidget {
  const _ThemeScaffold({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(color: context.darkFoundation.bgBase, child: child);
  }
}

class _SlimSearchField extends StatelessWidget {
  const _SlimSearchField({
    required this.controller,
    required this.focusNode,
    this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(color: foundation.textPrimary),
      decoration: InputDecoration(
        prefixIcon: Icon(
          LucideIcons.search,
          size: 18,
          color: foundation.textMuted,
        ),
        hintText: 'Search routines...',
        hintStyle: TextStyle(color: context.readableSecondaryText),
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    );
  }
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty({
    required this.title,
    required this.message,
    this.action,
  });
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 20, 32, 94),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PebbleStones(scene: PebbleStonesScene.scattered, size: 108),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: PebbleFonts.serif(
                fontSize: 26,
                height: 1.12,
                color: context.darkFoundation.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                height: 1.4,
                color: context.readableSecondaryText,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;

    return Expanded(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isSelected
                    ? context.readableAccentText(
                        Theme.of(context).colorScheme.primary,
                      )
                    : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: isSelected
                  ? foundation.textPrimary
                  : context.readableSecondaryText,
              minimumSize: const Size(0, 48),
              shape: const RoundedRectangleBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimelineEntry extends StatelessWidget {
  const _TimelineEntry({
    super.key,
    required this.run,
    required this.routine,
    required this.proofStorage,
    required this.showSyncState,
    required this.first,
    required this.last,
    required this.onDismiss,
    required this.onManage,
  });

  final RoutineRun run;
  final Routine? routine;
  final RoutineSessionProofStorage proofStorage;
  final bool showSyncState;
  final bool first;
  final bool last;

  final Future<bool> Function() onDismiss;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final r = routine;
    final foundation = context.darkFoundation;

    final rowSync = showSyncState ? _syncStateForRun(run) : null;
    // "Stored on this phone" is said once in the header, not on every row.
    final syncState = rowSync == _HistorySyncState.localOnly ? null : rowSync;
    final title = run.routineTitle.trim().isEmpty
        ? 'Deleted routine'
        : run.routineTitle.trim();
    final tally = RunStepTally.fromRun(run);
    final accent =
        context.routineAccent(r?.colorHex) ??
        Theme.of(context).colorScheme.primary;
    final time = Text(
      formatCheckTime(context, run.finishedAt).replaceAll(' ', '\u00a0'),
      style: PebbleFonts.sans(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: foundation.textPrimary,
      ),
    );
    final name = Text(
      title,
      style: PebbleFonts.sans(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: foundation.textPrimary,
      ),
    );

    return Dismissible(
      key: ValueKey('history-run-${run.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => onDismiss(),
      background: const _HistoryDismissBackground(),
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => RoutineRunDetailScreen(run: run)),
          );
        },
        onLongPress: onManage,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final large =
                constraints.maxWidth < 275 ||
                MediaQuery.textScalerOf(context).scale(15) > 18;
            const inset = 14.0;
            const radius = 19.0;
            const gap = 5.0;
            final showIcon = constraints.maxWidth >= 250;
            return Stack(
              children: [
                // Each half-line ends just shy of the icon. The lower half
                // grows with wrapped titles, sync status and larger text.
                if (showIcon && !first)
                  PositionedDirectional(
                    start: radius - .5,
                    top: 0,
                    height: inset - gap,
                    width: 1,
                    child: ColoredBox(color: foundation.borderSubtle),
                  ),
                if (showIcon && !last)
                  PositionedDirectional(
                    start: radius - .5,
                    top: inset + radius * 2 + gap,
                    bottom: 0,
                    width: 1,
                    child: ColoredBox(color: foundation.borderSubtle),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: inset),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showIcon) ...[
                        CircleAvatar(
                          radius: radius,
                          backgroundColor: accent.withValues(alpha: 0.10),
                          child: Icon(
                            r == null
                                ? LucideIcons.history
                                : RoutineIconCatalog.resolve(r.emoji).icon,
                            size: 19,
                            color: context.readableAccentText(accent),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (large) ...[
                              name,
                              const SizedBox(height: 4),
                              time,
                            ] else
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: name),
                                  const SizedBox(width: 8),
                                  time,
                                ],
                              ),
                            const SizedBox(height: 5),
                            _HistoryRunBadges(
                              run: run,
                              proofStorage: proofStorage,
                              syncState: syncState,
                              completedSteps: tally.done,
                              totalSteps: tally.total,
                              skippedSteps: tally.skipped,
                            ),
                            if (r == null && run.routineTitle.trim().isNotEmpty)
                              Text(
                                'Routine deleted',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.readableSecondaryText,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HistoryDismissBackground extends StatelessWidget {
  const _HistoryDismissBackground();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        color: cs.error.withValues(alpha: 0.12),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: cs.error, shape: BoxShape.circle),
          child: const Icon(LucideIcons.trash2, color: Colors.white, size: 18),
        ),
      ),
    );
  }
}

enum _HistorySyncState { synced, pending, attention, localOnly }

_HistorySyncState? _syncStateForRun(RoutineRun run) {
  if (run.syncStatus == 'synced') {
    return _HistorySyncState.synced;
  }
  if (run.syncStatus == 'localOnly' ||
      run.ownerUserId == null ||
      run.ownerUserId!.isEmpty) {
    return _HistorySyncState.localOnly;
  }
  if (run.ownerUserId != null &&
      run.ownerUserId!.isNotEmpty &&
      run.syncStatus != 'localOnly') {
    final normalized = run.syncStatus.toLowerCase();
    if (normalized.contains('failed') || normalized.contains('error')) {
      return _HistorySyncState.attention;
    }
    return _HistorySyncState.pending;
  }
  return null;
}

class _HistorySyncPill extends StatelessWidget {
  const _HistorySyncPill({required this.state});

  final _HistorySyncState state;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = switch (state) {
      _HistorySyncState.synced => Color.lerp(
        cs.primary,
        const Color(0xFF8DA174),
        0.45,
      )!,
      _HistorySyncState.pending => const Color(0xFFD99B55),
      _HistorySyncState.attention => cs.error,
      _HistorySyncState.localOnly => cs.onSurface.withValues(alpha: 0.52),
    };
    final icon = switch (state) {
      _HistorySyncState.synced => LucideIcons.cloud,
      _HistorySyncState.pending => LucideIcons.cloudUpload,
      _HistorySyncState.attention => LucideIcons.cloudAlert,
      _HistorySyncState.localOnly => LucideIcons.hardDrive,
    };
    final label = switch (state) {
      _HistorySyncState.synced => 'Backed up',
      _HistorySyncState.pending => 'Backup pending',
      _HistorySyncState.attention => 'Backup needs attention',
      _HistorySyncState.localOnly => 'Stored on this phone',
    };

    return Tooltip(
      message: label,
      child: Padding(
        padding: const EdgeInsets.only(left: 2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: accent.withValues(alpha: 0.16)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: accent),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1,
                      fontWeight: FontWeight.w500,
                      color: context.readableAccentText(accent),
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

class _HistoryRunBadges extends StatelessWidget {
  const _HistoryRunBadges({
    required this.run,
    required this.proofStorage,
    required this.syncState,
    required this.completedSteps,
    required this.totalSteps,
    this.skippedSteps = 0,
  });

  final RoutineRun run;
  final RoutineSessionProofStorage proofStorage;
  final _HistorySyncState? syncState;
  final int completedSteps;
  final int totalSteps;
  final int skippedSteps;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int>(
      future: _existingRunPhotoCount(run, proofStorage),
      builder: (context, snapshot) {
        final photoCount = snapshot.data ?? 0;
        return Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (totalSteps > 0)
              _HistoryCompletionChip(
                completedSteps: completedSteps,
                totalSteps: totalSteps,
                skippedSteps: skippedSteps,
              ),
            if (syncState != null) _HistorySyncPill(state: syncState!),
            if (photoCount > 0) _HistoryPhotoCount(count: photoCount),
          ],
        );
      },
    );
  }
}

class _HistoryCompletionChip extends StatelessWidget {
  const _HistoryCompletionChip({
    required this.completedSteps,
    required this.totalSteps,
    this.skippedSteps = 0,
  });

  final int completedSteps;
  final int totalSteps;
  final int skippedSteps;

  @override
  Widget build(BuildContext context) {
    final tally = RunStepTally(
      done: completedSteps,
      skipped: skippedSteps,
      total: totalSteps,
    );
    return Text(
      tally.summary,
      style: TextStyle(
        fontSize: 14,
        height: 1.25,
        color: skippedSteps > 0
            ? context.readableAccentText(Theme.of(context).colorScheme.tertiary)
            : context.readableSecondaryText,
      ),
    );
  }
}

class _HistoryPhotoCount extends StatelessWidget {
  const _HistoryPhotoCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '$count retained photo${count == 1 ? '' : 's'}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count photo${count == 1 ? '' : 's'}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              letterSpacing: 0.1,
              color: context.readableSecondaryText,
            ),
          ),
        ],
      ),
    );
  }
}

class _HistorySheetAction extends StatelessWidget {
  const _HistorySheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDestructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final foundation = context.darkFoundation;
    final cs = Theme.of(context).colorScheme;
    final color = isDestructive ? cs.error : foundation.textPrimary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 19, color: color),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: foundation.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _olderRunsSaved(int count) =>
    '$count older ${count == 1 ? 'run' : 'runs'} hidden';

class _HistoryBackupFooter extends StatelessWidget {
  const _HistoryBackupFooter({required this.hiddenCount});

  /// Runs older than 48 hours that Free keeps but doesn't show.
  final int hiddenCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        children: [
          Text(
            hiddenCount > 0
                ? _olderRunsSaved(hiddenCount)
                : 'Free shows the last 48 hours',
            style: TextStyle(
              fontSize: 14,
              color: context.readableSecondaryText,
            ),
          ),
          TextButton(
            onPressed: () =>
                context.push(premiumRoute(source: PremiumEntrySource.backup)),
            child: Text(
              hiddenCount > 0 ? 'See all 21 days' : 'Get the full 21 days',
            ),
          ),
        ],
      ),
    );
  }
}

class _RunPhotoRef {
  const _RunPhotoRef({
    required this.path,
    required this.asset,
    required this.timestamp,
    required this.label,
  });

  final String path;
  final RoutineSessionProofAsset? asset;
  final DateTime timestamp;
  final String label;
}

class _VaultPhoto {
  final String path;
  final RoutineSessionProofAsset? asset;
  final DateTime timestamp;
  final String label;
  final RoutineRun run;

  _VaultPhoto({
    required this.path,
    required this.asset,
    required this.timestamp,
    required this.label,
    required this.run,
  });
}

class _VaultGridItem extends StatelessWidget {
  const _VaultGridItem({
    required this.photo,
    required this.photos,
    required this.photoIndex,
    required this.proofStorage,
  });
  final _VaultPhoto photo;
  final List<_VaultPhoto> photos;
  final int photoIndex;
  final RoutineSessionProofStorage proofStorage;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      label:
          'Proof photo, ${photo.label}, '
          '${DateFormat.yMMMd().format(photo.timestamp)}',
      child: GestureDetector(
        onTap: () async {
          await _showGallery(context);
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Container(
            decoration: BoxDecoration(color: cs.surfaceContainerHighest),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _VaultStoredPhotoView(
                  proofStorage: proofStorage,
                  storedPath: photo.path,
                  asset: photo.asset,
                  missing: _buildMissingPhotoPlaceholder(cs),
                ),

                // Overlays
                _buildGradientOverlay(),
                _buildInfoOverlay(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMissingPhotoPlaceholder(ColorScheme cs) {
    final accent = cs.onSurfaceVariant;
    return Container(
      color: accent.withValues(alpha: 0.12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(LucideIcons.imageOff, color: accent, size: 24),
          const SizedBox(height: 8),
          Text(
            'Photo unavailable',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGradientOverlay() {
    return Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.54), // Subtle, legible overlay
            ],
            stops: const [0.5, 1.0],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoOverlay(BuildContext context) {
    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            DateFormat.jm().format(photo.timestamp),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Colors.white.withValues(alpha: 0.8),
            ),
          ),
          Text(
            photo.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showGallery(BuildContext context) {
    final galleryPhotos = photos
        .map(
          (item) => PebbleGalleryPhoto(
            id: item.path,
            storedPath: item.path,
            title: item.label,
            subtitle:
                '${DateFormat.yMMMd().format(item.timestamp)}, ${DateFormat.jm().format(item.timestamp)}',
          ),
        )
        .toList();

    return PebblePhotoGalleryViewer.open(
      context,
      photos: galleryPhotos,
      initialIndex: photoIndex,
      resolvePhotoFile: (storedPath) async {
        _VaultPhoto? match;
        for (final item in photos) {
          if (item.path == storedPath) {
            match = item;
            break;
          }
        }
        if (match?.asset != null) {
          return proofStorage.resolveProofAssetFile(match!.asset!);
        }
        return proofStorage.resolveStoredFile(storedPath);
      },
      bottomBuilder: (context, index) {
        final current = photos[index];
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RoutineRunDetailScreen(run: current.run),
                ),
              );
            },
            icon: const Icon(LucideIcons.history, size: 18),
            label: const Text('View run'),
          ),
        );
      },
    );
  }
}

// ignore: unused_element
class _HeroPhotoView extends StatelessWidget {
  const _HeroPhotoView({required this.photo, required this.proofStorage});
  final _VaultPhoto photo;
  final RoutineSessionProofStorage proofStorage;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // Dismissible background
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(color: Colors.transparent),
          ),

          // Image / Content
          Center(
            child: Hero(
              tag: photo.path,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: _VaultStoredPhotoView(
                        proofStorage: proofStorage,
                        storedPath: photo.path,
                        asset: photo.asset,
                        fit: BoxFit.contain,
                        missing: Container(
                          height: 300,
                          width: double.infinity,
                          color: Colors.white.withValues(alpha: 0.05),
                          child: Icon(
                            LucideIcons.imageOff,
                            color: Colors.white.withValues(alpha: 0.3),
                            size: 48,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      photo.label,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${DateFormat.yMMMd().format(photo.timestamp)}, ${DateFormat.jm().format(photo.timestamp)}',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.white.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 32),
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                RoutineRunDetailScreen(run: photo.run),
                          ),
                        );
                      },
                      icon: const Icon(LucideIcons.history, size: 18),
                      label: const Text('View run'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.1),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 16,
                        ),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: PebbleBackChrome(fadeContentBehind: true),
          ),
        ],
      ),
    );
  }
}

class _VaultStoredPhotoView extends StatelessWidget {
  const _VaultStoredPhotoView({
    required this.proofStorage,
    required this.storedPath,
    required this.asset,
    required this.missing,
    this.fit,
  });

  final RoutineSessionProofStorage proofStorage;
  final String storedPath;
  final RoutineSessionProofAsset? asset;
  final Widget missing;
  final BoxFit? fit;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: asset == null
          ? proofStorage.resolveStoredFile(storedPath)
          : proofStorage.resolveProofAssetFile(asset!),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file != null && file.existsSync()) {
          return Image.file(file, fit: fit ?? BoxFit.cover);
        }
        return missing;
      },
    );
  }
}

/* ---------- Private helpers ---------- */

Map<String, dynamic>? _decodeRunCompletionData(RoutineRun run) {
  final raw = run.stepCompletionData;
  if (raw == null || raw.isEmpty) {
    return null;
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  } catch (_) {
    return null;
  }
  return null;
}

List<_RunPhotoRef> _collectRunPhotoRefs(RoutineRun run) {
  final data = _decodeRunCompletionData(run);
  final stepData = data?['steps'] as List<dynamic>? ?? const [];
  final refs = <_RunPhotoRef>[];

  for (var i = 0; i < stepData.length; i++) {
    final rawStep = stepData[i];
    if (rawStep is! Map) {
      continue;
    }
    final step = Map<String, dynamic>.from(rawStep);
    final label = (step['label']?.toString().trim().isNotEmpty ?? false)
        ? step['label'].toString()
        : 'Step ${i + 1}';
    final completedAt =
        DateTime.tryParse(step['completedAt']?.toString() ?? '') ??
        run.finishedAt;

    final proofAssets = step['proofAssets'] as List<dynamic>? ?? const [];
    for (final rawAsset in proofAssets) {
      if (rawAsset is! Map) {
        continue;
      }
      final asset = RoutineSessionProofAsset.fromJson(
        Map<String, dynamic>.from(rawAsset),
      );
      if (asset.localRelativePath.isEmpty) {
        continue;
      }
      refs.add(
        _RunPhotoRef(
          path: asset.localRelativePath,
          asset: asset,
          timestamp: asset.capturedAt,
          label: label,
        ),
      );
    }

    if (proofAssets.isNotEmpty) {
      continue;
    }

    final photos = step['photos'] as List<dynamic>? ?? const [];
    for (final rawPath in photos) {
      final path = rawPath.toString();
      if (path.isEmpty) {
        continue;
      }
      refs.add(
        _RunPhotoRef(
          path: path,
          asset: null,
          timestamp: completedAt,
          label: label,
        ),
      );
    }
  }

  return refs;
}

Future<int> _existingRunPhotoCount(
  RoutineRun run,
  RoutineSessionProofStorage proofStorage,
) async {
  final refs = _collectRunPhotoRefs(run);
  var count = 0;
  for (final ref in refs) {
    final file = ref.asset == null
        ? await proofStorage.resolveStoredFile(ref.path)
        : await proofStorage.resolveProofAssetFile(ref.asset!);
    if (file != null && file.existsSync()) {
      count++;
    }
  }
  return count;
}
