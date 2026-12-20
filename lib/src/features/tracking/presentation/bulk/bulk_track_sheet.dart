// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:collection/collection.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../routes/router_config.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/hooks/debounced_hook.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/custom_circular_progress_indicator.dart';
import '../../../../widgets/search_field.dart';
import '../../../../widgets/server_image.dart';
import '../../../manga_book/domain/manga/manga_model.dart';
import '../../controller/manga_track_records_controller.dart';
import '../../data/graphql/__generated__/query.graphql.dart';
import '../../data/tracker_repository.dart';
import '../../domain/bulk_track_match.dart';
import '../../panelfall/data/panelfall_api.dart';
import '../../panelfall/data/panelfall_repository.dart';
import '../../panelfall/domain/panelfall_models.dart';
import '../../panelfall/domain/panelfall_sync.dart';
import '../../panelfall/presentation/panelfall_icon.dart';
import '../../panelfall/presentation/panelfall_key_sheet.dart';

/// Tracks every manga in [mangas] on one tracker the reader picks. Each title
/// is matched automatically; the reader can fix or skip any match first.
Future<void> showBulkTrackSheet(
  BuildContext context,
  List<MangaDto> mangas,
) async {
  if (mangas.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: Theme.of(context).bottomSheetTheme.shape ??
        const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
    builder: (_) => _BulkTrackSheet(mangas: mangas),
    sheetAnimationStyle: context.motionStyle,
  );
}

/// One tracker result a manga can be tracked as.
class _Candidate {
  const _Candidate({
    required this.id,
    required this.title,
    required this.subtitle,
    this.coverUrl,
    this.byId = false,
    this.panelfall,
  });

  final String id;
  final String title;
  final String subtitle;
  final String? coverUrl;
  final bool byId;
  final PanelfallSeries? panelfall;
}

/// The tracker every selected manga is bound to.
abstract class _Target {
  String get name;
  Widget icon({double size = 24});
  bool get supportsPrivate;

  /// Time to wait between titles, to stay under the tracker's rate limit.
  Duration get pace;

  Future<bool> isTracked(int mangaId);
  Future<List<_Candidate>> search(int mangaId, String query);

  /// Returns a warning to show for this title, if any.
  Future<String?> bind(int mangaId, _Candidate candidate, {required bool private});
}

class _ServerTarget implements _Target {
  _ServerTarget(this.tracker, this.repo);

  final Fragment$TrackerDto tracker;
  final TrackerRepository repo;

  @override
  String get name => tracker.name;

  @override
  Widget icon({double size = 24}) => ServerImage(
    imageUrl: tracker.icon,
    size: Size.square(size),
    progressIndicatorBuilder: (_, _, _) =>
        Icon(FluentIcons.arrow_sync_24_regular, size: size),
  );

  @override
  bool get supportsPrivate => tracker.supportsPrivateTracking;

  // AniList allows about 90 requests a minute; the server adds its own calls.
  @override
  Duration get pace => const Duration(milliseconds: 800);

  @override
  Future<bool> isTracked(int mangaId) async {
    final records = await repo.getMangaTrackRecords(mangaId) ?? const [];
    return records.any((r) => r.trackerId == tracker.id);
  }

  @override
  Future<List<_Candidate>> search(int mangaId, String query) async {
    final results =
        await repo.search(trackerId: tracker.id, query: query) ?? const [];
    return [
      for (final r in results)
        _Candidate(
          id: r.remoteId,
          title: r.title,
          coverUrl: r.coverUrl.isEmpty ? null : r.coverUrl,
          subtitle: [r.publishingType, r.publishingStatus]
              .where((s) => s.isNotEmpty)
              .join(' · '),
        ),
    ];
  }

  @override
  Future<String?> bind(
    int mangaId,
    _Candidate candidate, {
    required bool private,
  }) async {
    await repo.bind(
      mangaId: mangaId,
      trackerId: tracker.id,
      remoteId: candidate.id,
      private: private,
    );
    return null;
  }
}

class _PanelfallTarget implements _Target {
  _PanelfallTarget({
    required this.repo,
    required this.trackerRepo,
    required this.apiKey,
    required this.trackers,
  });

  final PanelfallRepository repo;
  final TrackerRepository trackerRepo;
  final String apiKey;
  final List<Fragment$TrackerDto> trackers;

  @override
  String get name => kPanelfallName;

  @override
  Widget icon({double size = 24}) => PanelfallIcon(size: size);

  @override
  bool get supportsPrivate => false;

  // Panelfall allows 60 requests a minute and a title can take a few.
  @override
  Duration get pace => const Duration(seconds: 3);

  @override
  Future<bool> isTracked(int mangaId) async =>
      await repo.link(mangaId) != null;

  @override
  Future<List<_Candidate>> search(int mangaId, String query) async {
    // AniList/MAL ids from the manga's other trackers find the exact series.
    final records =
        await trackerRepo.getMangaTrackRecords(mangaId) ?? const [];
    final refs = panelfallRefsFromTrackers(
      records.map(
        (r) => (
          trackerName:
              trackers.firstWhereOrNull((t) => t.id == r.trackerId)?.name ??
              '',
          remoteId: r.remoteId,
        ),
      ),
    );
    final results = await _retryRateLimited(
      () => repo.findSeries(apiKey: apiKey, query: query, refs: refs),
    );
    return [
      for (final r in results)
        _Candidate(
          id: r.series.id,
          title: r.series.title,
          coverUrl: r.series.coverUrl,
          byId: r.matchedById,
          panelfall: r.series,
          subtitle: [
            r.series.type,
            r.series.status,
            if (r.series.chapters != null) '${r.series.chapters} ch',
          ].nonNulls.where((s) => s.isNotEmpty).join(' · '),
        ),
    ];
  }

  @override
  Future<String?> bind(
    int mangaId,
    _Candidate candidate, {
    required bool private,
  }) => _retryRateLimited(
    () => repo.linkSeries(
      apiKey: apiKey,
      mangaId: mangaId,
      series: candidate.panelfall!,
    ),
  );

  /// Waits out one rate-limit answer and tries again.
  static Future<T> _retryRateLimited<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PanelfallException catch (e) {
      if (!e.isRateLimited) rethrow;
      await Future<void>.delayed(const Duration(seconds: 30));
      return call();
    }
  }
}

enum _RowState { searching, alreadyTracked, matched, noMatch, failed }

enum _BindState { waiting, done, failed }

class _Row {
  _Row(this.manga);

  final MangaDto manga;
  _RowState state = _RowState.searching;
  List<_Candidate> results = const [];
  _Candidate? choice;
  BulkMatchKind? kind;
  bool include = false;
  _BindState? bind;
  String? message;
}

enum _Phase { pickTracker, matching, review, binding, done }

class _BulkTrackSheet extends ConsumerStatefulWidget {
  const _BulkTrackSheet({required this.mangas});

  final List<MangaDto> mangas;

  @override
  ConsumerState<_BulkTrackSheet> createState() => _BulkTrackSheetState();
}

class _BulkTrackSheetState extends ConsumerState<_BulkTrackSheet> {
  _Phase _phase = _Phase.pickTracker;
  _Target? _target;
  late final List<_Row> _rows = [for (final m in widget.mangas) _Row(m)];
  bool _private = false;

  /// Bumped on every new run so a closed or restarted run stops quietly.
  int _run = 0;

  @override
  void dispose() {
    _run++;
    super.dispose();
  }

  bool _live(int run) => mounted && run == _run;

  void _update(VoidCallback change) {
    if (mounted) setState(change);
  }

  Future<void> _pickServerTracker(Fragment$TrackerDto tracker) =>
      _start(_ServerTarget(tracker, ref.read(trackerRepositoryProvider)));

  Future<void> _pickPanelfall(List<Fragment$TrackerDto> trackers) async {
    var key = await ref.read(panelfallApiKeyProvider.future);
    if (key == null) {
      if (!mounted || !await showPanelfallKeySheet(context, ref)) return;
      key = await ref.read(panelfallApiKeyProvider.future);
      if (key == null) return;
    }
    await _start(
      _PanelfallTarget(
        repo: ref.read(panelfallRepositoryProvider),
        trackerRepo: ref.read(trackerRepositoryProvider),
        apiKey: key,
        trackers: trackers,
      ),
    );
  }

  Future<void> _start(_Target target) async {
    final run = ++_run;
    _update(() {
      _target = target;
      _phase = _Phase.matching;
    });
    for (final row in _rows) {
      if (!_live(run)) return;
      await _match(row, target);
      if (!_live(run)) return;
      _update(() {});
      if (row.state != _RowState.alreadyTracked) {
        await Future<void>.delayed(target.pace);
      }
    }
    _update(() => _phase = _Phase.review);
  }

  Future<void> _match(_Row row, _Target target) async {
    try {
      if (await target.isTracked(row.manga.id)) {
        row
          ..state = _RowState.alreadyTracked
          ..include = false;
        return;
      }
      final results = await target.search(row.manga.id, row.manga.title);
      final pick = pickBulkTrackMatch(row.manga.title, [
        for (final r in results) (title: r.title, byId: r.byId),
      ]);
      row.results = results;
      if (pick == null) {
        row
          ..state = _RowState.noMatch
          ..include = false;
        return;
      }
      row
        ..state = _RowState.matched
        ..choice = results[pick.index]
        ..kind = pick.kind
        ..include = true;
    } catch (e) {
      row
        ..state = _RowState.failed
        ..message = e.toString()
        ..include = false;
    }
  }

  Future<void> _changeMatch(_Row row) async {
    final target = _target;
    if (target == null) return;
    final picked = await showModalBottomSheet<_Candidate>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _MatchPicker(
        target: target,
        manga: row.manga,
        initialResults: row.results,
        current: row.choice,
      ),
      sheetAnimationStyle: context.motionStyle,
    );
    if (picked == null) return;
    _update(() {
      row
        ..choice = picked
        ..kind = null
        ..state = _RowState.matched
        ..include = true;
    });
  }

  Future<void> _trackAll() async {
    final target = _target;
    if (target == null) return;
    final run = ++_run;
    final todo = _rows.where((r) => r.include && r.choice != null).toList();
    _update(() {
      _phase = _Phase.binding;
      for (final row in todo) {
        row
          ..bind = _BindState.waiting
          ..message = null;
      }
    });
    for (final (i, row) in todo.indexed) {
      if (!_live(run)) return;
      try {
        final warning = await target.bind(
          row.manga.id,
          row.choice!,
          private: _private,
        );
        row
          ..bind = _BindState.done
          ..message = warning;
      } catch (e) {
        row
          ..bind = _BindState.failed
          ..message = e.toString();
      }
      ref.invalidate(mangaTrackRecordsProvider(mangaId: row.manga.id));
      ref.invalidate(panelfallLinkProvider(mangaId: row.manga.id));
      if (!_live(run)) return;
      _update(() {});
      if (i < todo.length - 1) await Future<void>.delayed(target.pace);
    }
    _update(() => _phase = _Phase.done);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.85;
    final view = View.of(context);
    final navBarInset = view.viewPadding.bottom / view.devicePixelRatio;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + navBarInset,
      ),
      child: SizedBox(
        height: _phase == _Phase.pickTracker ? null : height,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Handle(),
            if (_phase == _Phase.pickTracker)
              _TrackerPicker(
                count: _rows.length,
                onServerTracker: _pickServerTracker,
                onPanelfall: _pickPanelfall,
              )
            else ...[
              _header(context),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: _rows.length,
                  itemBuilder: (context, index) => _RowTile(
                    row: _rows[index],
                    phase: _phase,
                    onToggle: (value) =>
                        _update(() => _rows[index].include = value),
                    onChange: () => _changeMatch(_rows[index]),
                  ),
                ),
              ),
              const Divider(height: 1),
              _footer(context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final target = _target!;
    final matched = _rows.where((r) => r.state != _RowState.searching).length;
    final subtitle = switch (_phase) {
      _Phase.matching => 'Matching $matched of ${_rows.length} titles…',
      _Phase.review =>
        'Check the matches. Tap a title to pick a different one.',
      _Phase.binding => 'Tracking…',
      _Phase.done => _summary(),
      _Phase.pickTracker => '',
    };
    return ListTile(
      leading: target.icon(),
      title: Text('Track on ${target.name}'),
      subtitle: Text(subtitle),
      trailing: _phase == _Phase.matching || _phase == _Phase.binding
          ? const SizedBox.square(
              dimension: 24,
              child: BusyCircularProgressIndicator(),
            )
          : null,
    );
  }

  String _summary() {
    final done = _rows.where((r) => r.bind == _BindState.done).length;
    final failed = _rows.where((r) => r.bind == _BindState.failed).length;
    return failed == 0
        ? 'Tracked $done ${done == 1 ? 'title' : 'titles'}.'
        : 'Tracked $done, $failed failed.';
  }

  Widget _footer(BuildContext context) {
    final target = _target!;
    final count = _rows.where((r) => r.include && r.choice != null).length;
    return Padding(
      padding: KEdgeInsets.h16v8.size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (target.supportsPrivate && _phase == _Phase.review)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.l10n.trackPrivately),
              value: _private,
              onChanged: (value) => _update(() => _private = value),
            ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    _phase == _Phase.done
                        ? MaterialLocalizations.of(context).closeButtonLabel
                        : context.l10n.cancel,
                  ),
                ),
              ),
              if (_phase != _Phase.done) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _phase == _Phase.review && count > 0
                        ? _trackAll
                        : null,
                    child: Text('${context.l10n.track} $count'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 36,
      height: 4,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: context.theme.colorScheme.outlineVariant,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

class _TrackerPicker extends ConsumerWidget {
  const _TrackerPicker({
    required this.count,
    required this.onServerTracker,
    required this.onPanelfall,
  });

  final int count;
  final ValueChanged<Fragment$TrackerDto> onServerTracker;
  final ValueChanged<List<Fragment$TrackerDto>> onPanelfall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackersAsync = ref.watch(trackersProvider);
    final trackers = trackersAsync.value ?? const <Fragment$TrackerDto>[];
    final loggedIn = trackers.where((t) => t.isLoggedIn).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            'Track $count ${count == 1 ? 'title' : 'titles'} on',
            style: context.textTheme.titleMedium,
          ),
        ),
        if (!trackersAsync.hasValue && !trackersAsync.hasError)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: BusyCircularProgressIndicator()),
          ),
        if (trackersAsync.hasError)
          ListTile(
            leading: const Icon(FluentIcons.error_circle_24_regular),
            title: Text(trackersAsync.error.toString()),
            trailing: TextButton(
              onPressed: () => ref.invalidate(trackersProvider),
              child: Text(context.l10n.refresh),
            ),
          ),
        for (final tracker in loggedIn)
          ListTile(
            leading: ServerImage(
              imageUrl: tracker.icon,
              size: const Size.square(28),
              progressIndicatorBuilder: (_, _, _) =>
                  const Icon(FluentIcons.arrow_sync_24_regular, size: 28),
            ),
            title: Text(tracker.name),
            onTap: () => onServerTracker(tracker),
          ),
        if (PanelfallApi.isSupported)
          ListTile(
            leading: const PanelfallIcon(size: 28),
            title: const Text(kPanelfallName),
            onTap: () => onPanelfall(trackers),
          ),
        if (trackersAsync.hasValue && loggedIn.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              context.l10n.noTrackersLoggedIn,
              style: context.textTheme.bodySmall,
            ),
          ),
        ListTile(
          leading: const Icon(FluentIcons.person_accounts_24_regular),
          title: Text(context.l10n.manageTrackers),
          onTap: () {
            Navigator.of(context).pop();
            const TrackingSettingsRoute().push(context);
          },
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.row,
    required this.phase,
    required this.onToggle,
    required this.onChange,
  });

  final _Row row;
  final _Phase phase;
  final ValueChanged<bool> onToggle;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    final choice = row.choice;
    final editable = phase == _Phase.review;
    final canPick =
        row.state != _RowState.searching &&
        row.state != _RowState.alreadyTracked;

    final (String detail, Color? detailColor) = switch (row.state) {
      _RowState.searching => ('Searching…', null),
      _RowState.alreadyTracked => ('Already tracked', colors.onSurfaceVariant),
      _RowState.noMatch => ('No match found. Tap to search.', colors.error),
      _RowState.failed => (row.message ?? 'Search failed', colors.error),
      _RowState.matched => (
        '${choice!.title}${switch (row.kind) {
          BulkMatchKind.byId => ' · same id',
          BulkMatchKind.exact => ' · exact title',
          BulkMatchKind.guess => ' · best guess, check it',
          null => '',
        }}',
        row.kind == BulkMatchKind.guess ? colors.tertiary : null,
      ),
    };

    final Widget trailing = switch ((phase, row.bind)) {
      (_, _BindState.done) => Icon(
        FluentIcons.checkmark_circle_24_filled,
        color: colors.primary,
      ),
      (_, _BindState.failed) => Icon(
        FluentIcons.error_circle_24_regular,
        color: colors.error,
      ),
      (_Phase.binding, _BindState.waiting) => const SizedBox.square(
        dimension: 20,
        child: BusyCircularProgressIndicator(),
      ),
      _ when row.state == _RowState.searching && phase == _Phase.matching =>
        const SizedBox.square(
          dimension: 20,
          child: BusyCircularProgressIndicator(),
        ),
      _ => Checkbox(
        value: row.include,
        onChanged: editable && choice != null && canPick
            ? (v) => onToggle(v ?? false)
            : null,
      ),
    };

    final bindMessage = row.message;
    return ListTile(
      enabled: row.state != _RowState.alreadyTracked,
      leading: choice?.coverUrl == null
          ? const SizedBox(
              width: 40,
              child: Icon(FluentIcons.book_24_regular),
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                choice!.coverUrl!,
                width: 40,
                height: 56,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(
                  width: 40,
                  child: Icon(FluentIcons.image_off_24_regular),
                ),
              ),
            ),
      title: Text(row.manga.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        row.bind != null && bindMessage != null ? bindMessage : detail,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: detailColor == null ? null : TextStyle(color: detailColor),
      ),
      trailing: trailing,
      onTap: editable && canPick ? onChange : null,
    );
  }
}

/// Search the tracker for one manga and pick the right result.
class _MatchPicker extends HookWidget {
  const _MatchPicker({
    required this.target,
    required this.manga,
    required this.initialResults,
    required this.current,
  });

  final _Target target;
  final MangaDto manga;
  final List<_Candidate> initialResults;
  final _Candidate? current;

  @override
  Widget build(BuildContext context) {
    final rawInput = useState(manga.title);
    final query = useSettled(rawInput.value, const Duration(milliseconds: 500));
    final future = useMemoized(
      () => query == manga.title && initialResults.isNotEmpty
          ? Future.value(initialResults)
          : query.trim().isEmpty
          ? Future.value(const <_Candidate>[])
          : target.search(manga.id, query.trim()),
      [query],
    );
    final snapshot = useFuture(future);
    final pending = rawInput.value != query ||
        snapshot.connectionState != ConnectionState.done;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Handle(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              manga.title,
              style: context.textTheme.titleMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Padding(
            padding: KEdgeInsets.h16v4.size,
            child: SearchField(
              initialText: manga.title,
              hintText: context.l10n.search,
              autofocus: false,
              onChanged: (v) => rawInput.value = v ?? '',
              onSubmitted: (v) => rawInput.value = v ?? '',
            ),
          ),
          Expanded(
            child: pending
                ? const Center(child: BusyCircularProgressIndicator())
                : snapshot.hasError
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        snapshot.error.toString(),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : (snapshot.data ?? const []).isEmpty
                ? Center(child: Text(context.l10n.noSearchResults))
                : ListView(
                    children: [
                      for (final c in snapshot.data!)
                        ListTile(
                          selected: c.id == current?.id,
                          leading: c.coverUrl == null
                              ? const SizedBox(
                                  width: 40,
                                  child: Icon(FluentIcons.book_24_regular),
                                )
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: Image.network(
                                    c.coverUrl!,
                                    width: 40,
                                    height: 56,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const SizedBox(
                                      width: 40,
                                      child: Icon(
                                        FluentIcons.image_off_24_regular,
                                      ),
                                    ),
                                  ),
                                ),
                          title: Text(c.title),
                          subtitle: c.subtitle.isEmpty
                              ? null
                              : Text(c.subtitle),
                          trailing: c.id == current?.id
                              ? const Icon(
                                  FluentIcons.checkmark_circle_24_filled,
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(c),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
