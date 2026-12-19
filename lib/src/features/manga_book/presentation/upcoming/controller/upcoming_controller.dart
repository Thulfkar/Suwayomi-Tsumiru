// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:math' as math;

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../../constants/db_keys.dart';
import '../../../../../global_providers/global_providers.dart';
import '../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../data/mangaupdates/mangaupdates_repository.dart';
import '../../../data/upcoming/graphql/__generated__/query.graphql.dart';
import '../../../data/updates/updates_repository.dart';
import '../../../domain/manga/manga_model.dart';
import '../../../domain/mangaupdates/mangaupdates_model.dart';
import '../../../domain/next_update/next_update_predictor.dart';

part 'upcoming_controller.g.dart';

enum UpcomingView { month, week }

@riverpod
class UpcomingViewNotifier extends _$UpcomingViewNotifier
    with SharedPreferenceEnumClientMixin<UpcomingView> {
  @override
  UpcomingView? build() => initialize(
    DBKeys.upcomingView,
    enumList: UpcomingView.values,
    initial: UpcomingView.week,
  );
}

@riverpod
class UpcomingShowPastReleasesNotifier
    extends _$UpcomingShowPastReleasesNotifier
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.upcomingShowPastReleases);
}

class UpcomingGroup {
  const UpcomingGroup({required this.date, required this.mangas});

  /// Start-of-day for the predicted release.
  final DateTime date;
  final List<MangaDto> mangas;
}

/// Future-day groups in ascending order, with per-day calendar counts.
class UpcomingData {
  const UpcomingData({required this.groups, required this.events});

  final List<UpcomingGroup> groups;
  final Map<DateTime, int> events;

  bool get isEmpty => groups.isEmpty;

  static const empty = UpcomingData(groups: [], events: {});
}

/// Groups today-or-later predictions by day in ascending order.
UpcomingData buildUpcomingData(
  List<({MangaDto manga, DateTime date})> entries, {
  required DateTime today,
}) {
  final todayStart = DateTime(today.year, today.month, today.day);
  final byDate = <DateTime, List<MangaDto>>{};
  for (final e in entries) {
    final d = DateTime(e.date.year, e.date.month, e.date.day);
    if (d.isBefore(todayStart)) continue; // upcoming only
    (byDate[d] ??= []).add(e.manga);
  }
  final dates = byDate.keys.toList()..sort();
  return UpcomingData(
    groups: [for (final d in dates) UpcomingGroup(date: d, mangas: byDate[d]!)],
    events: {for (final d in dates) d: byDate[d]!.length},
  );
}

@riverpod
Future<List<MangaDto>> upcomingLibraryMangas(Ref ref) async {
  final nodes = await ref
      .watch(graphQlClientProvider)
      .query$GetLibraryMangas(
        Options$Query$GetLibraryMangas(
          variables: Variables$Query$GetLibraryMangas(
            withLibraryFields: false,
            withFirstUnread: false,
          ),
        ),
      )
      .getData((data) => data.mangas.nodes);
  return [for (final n in nodes ?? const []) n as MangaDto];
}

/// Predicts library series that are still releasing, in bounded batches to limit concurrent requests.
///
/// MangaUpdates, when on and matched, decides whether a series is still
/// releasing and supplies the release dates; the source's chapter dates fill in otherwise.
@riverpod
Future<UpcomingData> upcoming(Ref ref) async {
  // Capture before await; this autoDispose provider may be gone when the fetch completes.
  final client = ref.watch(graphQlClientProvider);
  final useMangaUpdates = watchMangaUpdatesEnabled(ref);
  final mangaUpdates = ref.watch(mangaUpdatesRepositoryProvider);
  final trackerIdFuture = useMangaUpdates
      ? ref.watch(mangaUpdatesTrackerIdProvider.future)
      : Future<int?>.value();
  final mangas = await ref.watch(upcomingLibraryMangasProvider.future);
  final mangaUpdatesTrackerId = await trackerIdFuture;
  final now = DateTime.now();

  final entries = <({MangaDto manga, DateTime date})>[];
  // Series whose MangaUpdates data is missing or stale; fetched after this
  // build so the calendar never waits on MangaUpdates.
  final toWarm = <({String title, String? linkedSeriesId})>[];
  const batchSize = 8;
  for (var i = 0; i < mangas.length; i += batchSize) {
    final batch = mangas.sublist(i, math.min(i + batchSize, mangas.length));
    final results = await Future.wait(
      batch.map((m) async {
        try {
          MangaUpdatesInfo? info;
          if (useMangaUpdates) {
            final linked = linkedMangaUpdatesId(m, mangaUpdatesTrackerId);
            final cached = mangaUpdates.peek(
              title: m.title,
              linkedSeriesId: linked,
            );
            info = cached.info;
            if (cached.needsFetch) {
              toWarm.add((title: m.title, linkedSeriesId: linked));
            }
          }
          if (info == null && m.status == Enum$MangaStatus.COMPLETED) {
            return null;
          }
          if (info != null && !info.status.expectsReleases) return null;

          // Matched series are predicted from MangaUpdates alone.
          var releases = const <ChapterRelease>[];
          if (info == null) {
            final nodes = await client
                .query$RecentChapterDates(
                  Options$Query$RecentChapterDates(
                    variables: Variables$Query$RecentChapterDates(
                      mangaId: m.id,
                    ),
                  ),
                )
                .getData((d) => d.chapters.nodes);
            releases = <ChapterRelease>[
              if (nodes != null)
                for (final c in nodes)
                  (
                    uploadMs: int.tryParse(c.uploadDate) ?? 0,
                    fetchMs: int.tryParse(c.fetchedAt) ?? 0,
                  ),
            ];
          }
          final next = predictWithMangaUpdates(
            info: info,
            chapters: releases,
            now: now,
          )?.nextUpdate;
          if (next == null) return null;
          return (manga: m, date: next);
        } catch (_) {
          return null;
        }
      }),
    );
    entries.addAll(results.whereType<({MangaDto manga, DateTime date})>());
  }
  if (toWarm.isNotEmpty) {
    unawaited(
      mangaUpdates.warm(toWarm).then((changed) {
        // Rebuild from the now-cached data; the calendar keeps showing meanwhile.
        if (changed && ref.mounted) ref.invalidateSelf();
      }),
    );
  }
  return buildUpcomingData(entries, today: now);
}

typedef CalendarSeries = ({
  int id,
  String title,
  String? thumbnailUrl,
  String displayCoverUrl,
  String? coverVersion,
  String? thumbnailUrlLastFetched,
});

/// Past releases per day: MangaUpdates' release dates for series matched
/// there, and the day the server fetched new chapters for the rest.
@riverpod
Future<Map<DateTime, List<CalendarSeries>>> upcomingPastReleases(
  Ref ref, {
  required DateTime start,
  required DateTime end,
}) async {
  final useMangaUpdates = watchMangaUpdatesEnabled(ref);
  final mangaUpdates = useMangaUpdates
      ? ref.watch(mangaUpdatesRepositoryProvider)
      : null;
  final trackerIdFuture = useMangaUpdates
      ? ref.watch(mangaUpdatesTrackerIdProvider.future)
      : Future<int?>.value();
  final libraryFuture = useMangaUpdates
      ? ref.watch(upcomingLibraryMangasProvider.future)
      : Future.value(const <MangaDto>[]);
  final chapters = await ref
      .watch(updatesRepositoryProvider)
      .getChaptersInRange(start: start, end: end);
  final byDay = <DateTime, Map<int, CalendarSeries>>{};

  final fromMangaUpdates = <int>{};
  if (mangaUpdates != null) {
    final trackerId = await trackerIdFuture;
    for (final manga in await libraryFuture) {
      final info = mangaUpdates
          .peek(
            title: manga.title,
            linkedSeriesId: linkedMangaUpdatesId(manga, trackerId),
          )
          .info;
      if (info == null) continue;
      fromMangaUpdates.add(manga.id);
      for (final day in info.releaseDays) {
        if (day.isBefore(start) || !day.isBefore(end)) continue;
        (byDay[day] ??= {})[manga.id] = (
          id: manga.id,
          title: manga.title,
          thumbnailUrl: manga.thumbnailUrl,
          displayCoverUrl: manga.displayCoverUrl,
          coverVersion: manga.coverVersion,
          thumbnailUrlLastFetched: manga.thumbnailUrlLastFetched,
        );
      }
    }
  }

  for (final chapter in chapters) {
    if (fromMangaUpdates.contains(chapter.manga.id)) continue;
    final seconds = int.tryParse(chapter.fetchedAt);
    if (seconds == null) continue;
    final fetched = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    final day = DateTime(fetched.year, fetched.month, fetched.day);
    final manga = chapter.manga;
    (byDay[day] ??= {})[manga.id] = (
      id: manga.id,
      title: manga.title,
      thumbnailUrl: manga.thumbnailUrl,
      displayCoverUrl: manga.displayCoverUrl,
      coverVersion: manga.coverVersion,
      thumbnailUrlLastFetched: manga.thumbnailUrlLastFetched,
    );
  }
  return {for (final day in byDay.entries) day.key: day.value.values.toList()};
}
