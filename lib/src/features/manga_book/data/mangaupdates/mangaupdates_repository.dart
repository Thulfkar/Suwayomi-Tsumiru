// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:queue/queue.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../constants/db_keys.dart';
import '../../../../global_providers/global_providers.dart';
import '../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../library/domain/duplicate_matcher.dart';
import '../../../tracking/data/tracker_repository.dart';
import '../../domain/manga/manga_model.dart';
import '../../domain/mangaupdates/mangaupdates_model.dart';
import '../../presentation/manga_details/controller/manga_details_controller.dart';

part 'mangaupdates_repository.g.dart';

const _endpoint = 'https://api.mangaupdates.com/v1';
const _cachePrefix = 'mangaUpdates:v1';

// v2 added description, people, genres, related series and chapter dates;
// v3 alternative titles.
const _infoPrefix = 'mangaUpdates:v3:info';
const _coverPrefix = 'mangaUpdates:v2:cover';

/// Covers rarely change; a related series' cover is reused this long.
const _coverTtl = Duration(days: 30);

/// How long fetched series data is reused before asking MangaUpdates again.
const _infoTtl = Duration(hours: 12);

/// How long a title with no clear MangaUpdates match waits before searching again.
const _noMatchTtl = Duration(days: 3);

// Non-comic entries that share titles with the comics they're based on.
const _nonComicTypes = {'novel', 'doujinshi', 'artbook', 'artbooks'};

class MangaUpdatesHttpException implements Exception {
  const MangaUpdatesHttpException(this.statusCode);
  final int statusCode;

  @override
  String toString() => 'MangaUpdates returned HTTP $statusCode';
}

/// Reads rating, status and release history from the public MangaUpdates API.
class MangaUpdatesRepository {
  MangaUpdatesRepository({
    required this.prefs,
    required this.client,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SharedPreferences prefs;
  final http.Client client;
  final DateTime Function() _clock;

  // Keeps library-wide lookups (Upcoming) polite towards the API.
  final _queue = Queue(parallel: 3, delay: const Duration(milliseconds: 150));

  /// Same-series lookups started together share one request.
  final _inFlight = <String, Future<MangaUpdatesInfo?>>{};

  /// MangaUpdates sends no CORS headers, so the web build can't reach it.
  static bool get isSupported => !kIsWeb;

  Future<http.Response> _post(String path, Map<String, Object?> body) =>
      _queue.add(
        () => client
            .post(
              Uri.parse('$_endpoint$path'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 20)),
      );

  Future<http.Response> _get(String path) => _queue.add(
    () => client
        .get(Uri.parse('$_endpoint$path'))
        .timeout(const Duration(seconds: 20)),
  );

  Map<String, dynamic> _decode(http.Response response) {
    if (response.statusCode != 200) {
      throw MangaUpdatesHttpException(response.statusCode);
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// The cover image URL of series [seriesId]; null when it has none.
  Future<String?> coverFor(String seriesId) async {
    if (!isSupported) return null;
    final key = '$_coverPrefix:$seriesId';
    final raw = prefs.getString(key);
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        if (_isFresh((json['at'] as num).toInt(), _coverTtl)) {
          return json['url'] as String?;
        }
      } catch (_) {}
    }
    // A full info fetch may already hold it.
    final cached = _readCache('$_infoPrefix:$seriesId');
    var url = cached?.info.coverUrl;
    if (url == null) {
      final series = _decode(await _get('/series/$seriesId'));
      final urls = (series['image'] as Map?)?['url'] as Map?;
      url = (urls?['original'] ?? urls?['thumb']) as String?;
    }
    await prefs.setString(
      key,
      jsonEncode({'url': url, 'at': _clock().millisecondsSinceEpoch}),
    );
    return url;
  }

  /// Info for a series, from [linkedSeriesId] (a MangaUpdates tracker binding)
  /// or else a title search. Null when the series can't be matched.
  Future<MangaUpdatesInfo?> infoFor({
    required String title,
    String? linkedSeriesId,
    bool forceRefresh = false,
  }) async {
    if (!isSupported) return null;
    final seriesId = linkedSeriesId?.trim().isNotEmpty == true
        ? linkedSeriesId!.trim()
        : await _resolveByTitle(title, forceRefresh: forceRefresh);
    if (seriesId == null) return null;
    final key = '$seriesId|$forceRefresh';
    // Block body: returning the removed future would make whenComplete wait on itself.
    return _inFlight[key] ??= _info(seriesId, forceRefresh: forceRefresh)
        .whenComplete(() {
          _inFlight.remove(key);
        });
  }

  Future<MangaUpdatesInfo?> _info(
    String seriesId, {
    required bool forceRefresh,
  }) async {
    final cacheKey = '$_infoPrefix:$seriesId';
    final cached = _readCache(cacheKey);
    if (!forceRefresh && cached != null && _isFresh(cached.at, _infoTtl)) {
      return cached.info;
    }
    try {
      final series = _decode(await _get('/series/$seriesId'));
      final releases = _decode(
        await _post('/releases/search', {
          'search': seriesId,
          'search_type': 'series',
          'perpage': 100,
          'orderby': 'date',
          'asc': 'desc',
        }),
      );
      final info = MangaUpdatesInfo.fromApi(
        series,
        (releases['results'] as List?) ?? const [],
      );
      await prefs.setString(
        cacheKey,
        jsonEncode({
          'at': _clock().millisecondsSinceEpoch,
          'info': info.toJson(),
        }),
      );
      return info;
    } catch (_) {
      // Serve the last good copy while MangaUpdates is unreachable.
      if (cached != null) return cached.info;
      rethrow;
    }
  }

  ({int at, MangaUpdatesInfo info})? _readCache(String key) {
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return (
        at: (json['at'] as num).toInt(),
        info: MangaUpdatesInfo.fromJson(json['info'] as Map<String, dynamic>),
      );
    } catch (_) {
      return null;
    }
  }

  bool _isFresh(int atMs, Duration ttl) =>
      _clock().difference(DateTime.fromMillisecondsSinceEpoch(atMs)) < ttl;

  String _linkKey(String normalizedTitle) =>
      '$_cachePrefix:link:$normalizedTitle';

  /// The cached title search; `id` is null when it found no clear match.
  ({String? id, int at})? _readLink(String normalizedTitle) {
    final raw = prefs.getString(_linkKey(normalizedTitle));
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return (id: json['id'] as String?, at: (json['at'] as num).toInt());
    } catch (_) {
      return null;
    }
  }

  /// Cached info without touching the network, even when stale; `needsFetch`
  /// says whether [infoFor] would ask MangaUpdates.
  ({MangaUpdatesInfo? info, bool needsFetch}) peek({
    required String title,
    String? linkedSeriesId,
  }) {
    if (!isSupported) return (info: null, needsFetch: false);
    var seriesId = linkedSeriesId?.trim() ?? '';
    if (seriesId.isEmpty) {
      final normalized = normalizeTitle(title);
      if (normalized.isEmpty) return (info: null, needsFetch: false);
      final link = _readLink(normalized);
      if (link == null) return (info: null, needsFetch: true);
      final id = link.id;
      if (id == null) {
        return (info: null, needsFetch: !_isFresh(link.at, _noMatchTtl));
      }
      seriesId = id;
    }
    final cached = _readCache('$_infoPrefix:$seriesId');
    if (cached == null) return (info: null, needsFetch: true);
    return (info: cached.info, needsFetch: !_isFresh(cached.at, _infoTtl));
  }

  final _warmed = <String>{};

  /// Fetches what [peek] reported missing or stale, each series at most once
  /// per app session so a failing lookup can't loop. True when anything new arrived.
  Future<bool> warm(
    Iterable<({String title, String? linkedSeriesId})> series,
  ) async {
    var changed = false;
    await Future.wait(
      series.map((entry) async {
        final key = entry.linkedSeriesId ?? normalizeTitle(entry.title);
        if (!_warmed.add(key)) return;
        try {
          final info = await infoFor(
            title: entry.title,
            linkedSeriesId: entry.linkedSeriesId,
          );
          if (info != null) changed = true;
        } catch (_) {
          // Left for the next session; Upcoming already shows the source-based estimate.
        }
      }),
    );
    return changed;
  }

  Future<String?> _resolveByTitle(
    String title, {
    required bool forceRefresh,
  }) async {
    final normalized = normalizeTitle(title);
    if (normalized.isEmpty) return null;
    final cacheKey = _linkKey(normalized);
    final link = forceRefresh ? null : _readLink(normalized);
    if (link != null) {
      final id = link.id;
      if (id != null) return id;
      if (_isFresh(link.at, _noMatchTtl)) return null;
    }
    final response = _decode(
      await _post('/series/search', {
        'search': title,
        'stype': 'title',
        'perpage': 25,
      }),
    );
    final id = pickMangaUpdatesMatch(
      normalized,
      (response['results'] as List?) ?? const [],
    );
    await prefs.setString(
      cacheKey,
      jsonEncode({'id': id, 'at': _clock().millisecondsSinceEpoch}),
    );
    return id;
  }
}

/// The one search result whose title or matched alternative title equals
/// [normalizedTitle]; comics win over novels and artbooks of the same name.
/// Null when no result or more than one comic matches.
@visibleForTesting
String? pickMangaUpdatesMatch(String normalizedTitle, List<dynamic> results) {
  final matches = <String, String?>{};
  for (final result in results) {
    final hit = result as Map?;
    final record = hit?['record'] as Map?;
    final seriesId = record?['series_id'];
    if (record == null || seriesId == null) continue;
    final titles = [record['title'], hit!['hit_title']].whereType<String>();
    if (!titles.any((t) => normalizeTitle(t) == normalizedTitle)) continue;
    matches[seriesId.toString()] = (record['type'] as String?)?.toLowerCase();
  }
  if (matches.length == 1) return matches.keys.single;
  final comics = matches.entries
      .where((e) => !_nonComicTypes.contains(e.value))
      .map((e) => e.key)
      .toList();
  return comics.length == 1 ? comics.single : null;
}

@Riverpod(keepAlive: true)
MangaUpdatesRepository mangaUpdatesRepository(Ref ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return MangaUpdatesRepository(
    prefs: ref.watch(sharedPreferencesProvider),
    client: client,
  );
}

/// Whether series pages and Upcoming read data from MangaUpdates.
@riverpod
class MangaUpdatesEnabled extends _$MangaUpdatesEnabled
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.mangaUpdatesIntegration);
}

bool watchMangaUpdatesEnabled(Ref ref) =>
    MangaUpdatesRepository.isSupported &&
    (ref.watch(mangaUpdatesEnabledProvider) ?? true);

/// The server's MangaUpdates tracker id; null when the server has none.
@riverpod
Future<int?> mangaUpdatesTrackerId(Ref ref) async {
  try {
    final trackers = await ref.watch(trackersProvider.future);
    return trackers
        .firstWhereOrNull(
          (t) => t.name.toLowerCase().replaceAll(' ', '') == 'mangaupdates',
        )
        ?.id;
  } catch (_) {
    return null;
  }
}

/// The MangaUpdates series id [manga] is tracked under, if it is.
String? linkedMangaUpdatesId(MangaDto manga, int? trackerId) {
  if (trackerId == null) return null;
  return manga.trackRecords.nodes
      .firstWhereOrNull((record) => record.trackerId == trackerId)
      ?.remoteId;
}

/// MangaUpdates info for one series page; null when off, unmatched or unreachable.
@riverpod
Future<MangaUpdatesInfo?> mangaUpdatesInfo(
  Ref ref, {
  required int mangaId,
}) async {
  if (!watchMangaUpdatesEnabled(ref)) return null;
  final repo = ref.watch(mangaUpdatesRepositoryProvider);
  final manga = await ref.watch(mangaWithIdProvider(mangaId: mangaId).future);
  final title = manga?.title;
  if (manga == null || title == null || title.isEmpty) return null;
  final trackerId = await ref.watch(mangaUpdatesTrackerIdProvider.future);
  try {
    return await repo.infoFor(
      title: title,
      linkedSeriesId: linkedMangaUpdatesId(manga, trackerId),
    );
  } catch (_) {
    return null;
  }
}

/// Cover of MangaUpdates series [seriesId], for related-series cards.
@riverpod
Future<String?> mangaUpdatesSeriesCover(Ref ref, String seriesId) async {
  try {
    return await ref.watch(mangaUpdatesRepositoryProvider).coverFor(seriesId);
  } catch (_) {
    return null;
  }
}
