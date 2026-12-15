// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../next_update/next_update_predictor.dart';

/// Publication status as MangaUpdates reports it.
enum MangaUpdatesStatus {
  ongoing,
  completed,
  hiatus,
  axed,
  unknown;

  /// Completed, hiatus and axed series get no predicted release.
  bool get expectsReleases =>
      this == MangaUpdatesStatus.ongoing || this == MangaUpdatesStatus.unknown;

  static MangaUpdatesStatus? fromName(String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

// Axed series often read "(Complete/Cancelled)", so check them before "complete".
final _axed = RegExp(
  r'cancel|axed|discontinu|dropped|abandon|terminat',
  caseSensitive: false,
);
final _hiatus = RegExp(r'hiatus|on hold|suspend|paused', caseSensitive: false);
final _complete = RegExp(r'complete|finished|\bended\b', caseSensitive: false);
final _ongoing = RegExp(
  r'ongoing|on-going|serializ|publishing',
  caseSensitive: false,
);

MangaUpdatesStatus? _statusKeyword(String text) {
  if (_axed.hasMatch(text)) return MangaUpdatesStatus.axed;
  if (_hiatus.hasMatch(text)) return MangaUpdatesStatus.hiatus;
  if (_complete.hasMatch(text)) return MangaUpdatesStatus.completed;
  if (_ongoing.hasMatch(text)) return MangaUpdatesStatus.ongoing;
  return null;
}

/// Reads MangaUpdates' free-text status, such as "115 Volumes (Ongoing)".
///
/// The first line is the series' overall status; later lines often describe
/// seasons or side stories ("S1: 100 Chapters (Complete)"), so they count only
/// when the first line names no status.
MangaUpdatesStatus parseMangaUpdatesStatus(String? status, {bool? completed}) {
  final text = status ?? '';
  final firstLine = text
      .split('\n')
      .map((line) => line.trim())
      .firstWhere((line) => line.isNotEmpty, orElse: () => '');
  final keyword = _statusKeyword(firstLine) ?? _statusKeyword(text);
  if (keyword != null) return keyword;
  if (completed == true) return MangaUpdatesStatus.completed;
  if (completed == false && text.trim().isNotEmpty) {
    return MangaUpdatesStatus.ongoing;
  }
  return MangaUpdatesStatus.unknown;
}

/// A series MangaUpdates links to this one, such as a sequel or spin-off.
typedef MangaUpdatesRelated = ({String seriesId, String name, String relation});

/// A series MangaUpdates recommends from shared categories.
typedef MangaUpdatesRecommendation = ({
  String seriesId,
  String name,
  String? coverUrl,
});

/// What the app shows for one series from MangaUpdates.
class MangaUpdatesInfo {
  const MangaUpdatesInfo({
    required this.seriesId,
    required this.status,
    required this.releaseDays,
    this.url,
    this.rating,
    this.votes,
    this.statusText,
    this.description,
    this.coverUrl,
    this.authors = const [],
    this.artists = const [],
    this.originalPublishers = const [],
    this.genres = const [],
    this.alternativeTitles = const [],
    this.related = const [],
    this.recommendations = const [],
    this.chapterDays = const {},
  });

  final String seriesId;
  final String? url;

  /// Bayesian average out of 10; null when the series has no votes yet.
  final double? rating;
  final int? votes;
  final MangaUpdatesStatus status;
  final String? statusText;

  /// The synopsis, without the trailing official-links sections.
  final String? description;
  final String? coverUrl;
  final List<String> authors;
  final List<String> artists;

  /// Publishers of the original (not translated) edition.
  final List<String> originalPublishers;
  final List<String> genres;

  /// Other names the series is known by, in any language (MangaUpdates'
  /// "associated names"); empty when it lists none.
  final List<String> alternativeTitles;
  final List<MangaUpdatesRelated> related;
  final List<MangaUpdatesRecommendation> recommendations;

  /// Distinct release days, newest first, at local midnight.
  final List<DateTime> releaseDays;

  /// Release day per chapter number key (see [chapterNumberKey]).
  final Map<String, DateTime> chapterDays;

  DateTime? get lastRelease => releaseDays.isEmpty ? null : releaseDays.first;

  /// The day MangaUpdates lists chapter [number] as released, if it does.
  DateTime? releaseDayFor(double number) {
    final key = chapterNumberKey(number);
    return key == null ? null : chapterDays[key];
  }

  /// Release history in the shape the release predictor reads.
  List<ChapterRelease> get chapterReleases => [
    for (final day in releaseDays)
      // Midday keeps the day stable when the predictor converts it to a date.
      (
        uploadMs: DateTime(
          day.year,
          day.month,
          day.day,
          12,
        ).millisecondsSinceEpoch,
        fetchMs: 0,
      ),
  ];

  Map<String, dynamic> toJson() => {
    'seriesId': seriesId,
    'url': url,
    'rating': rating,
    'votes': votes,
    'status': status.name,
    'statusText': statusText,
    'description': description,
    'coverUrl': coverUrl,
    'authors': authors,
    'artists': artists,
    'originalPublishers': originalPublishers,
    'genres': genres,
    'alternativeTitles': alternativeTitles,
    'related': [
      for (final r in related)
        {'id': r.seriesId, 'name': r.name, 'relation': r.relation},
    ],
    'recommendations': [
      for (final r in recommendations)
        {'id': r.seriesId, 'name': r.name, 'cover': r.coverUrl},
    ],
    'releaseDays': [for (final day in releaseDays) _formatDay(day)],
    'chapterDays': {
      for (final entry in chapterDays.entries)
        entry.key: _formatDay(entry.value),
    },
  };

  factory MangaUpdatesInfo.fromJson(Map<String, dynamic> json) {
    List<String> strings(String key) => [
      for (final value in (json[key] as List?) ?? const [])
        if (value is String) value,
    ];
    return MangaUpdatesInfo(
      seriesId: json['seriesId'].toString(),
      url: json['url'] as String?,
      rating: (json['rating'] as num?)?.toDouble(),
      votes: (json['votes'] as num?)?.toInt(),
      status:
          MangaUpdatesStatus.fromName(json['status'] as String?) ??
          MangaUpdatesStatus.unknown,
      statusText: json['statusText'] as String?,
      description: json['description'] as String?,
      coverUrl: json['coverUrl'] as String?,
      authors: strings('authors'),
      artists: strings('artists'),
      originalPublishers: strings('originalPublishers'),
      genres: strings('genres'),
      alternativeTitles: strings('alternativeTitles'),
      related: [
        for (final raw in (json['related'] as List?) ?? const [])
          if (raw is Map)
            (
              seriesId: raw['id'].toString(),
              name: raw['name'] as String? ?? '',
              relation: raw['relation'] as String? ?? '',
            ),
      ],
      recommendations: [
        for (final raw in (json['recommendations'] as List?) ?? const [])
          if (raw is Map)
            (
              seriesId: raw['id'].toString(),
              name: raw['name'] as String? ?? '',
              coverUrl: raw['cover'] as String?,
            ),
      ],
      releaseDays: [
        for (final raw in (json['releaseDays'] as List?) ?? const [])
          ?parseReleaseDay(raw as String?),
      ],
      chapterDays: {
        for (final entry in ((json['chapterDays'] as Map?) ?? const {}).entries)
          entry.key.toString(): ?parseReleaseDay(entry.value as String?),
      },
    );
  }

  /// Builds the info from the `/series/{id}` body and `/releases/search` results.
  factory MangaUpdatesInfo.fromApi(
    Map<String, dynamic> series,
    List<dynamic> releaseResults,
  ) {
    final rating = (series['bayesian_rating'] as num?)?.toDouble();
    final votes = (series['rating_votes'] as num?)?.toInt();
    final statusText = (series['status'] as String?)?.trim();
    List<String> people(String type) => _distinct([
      for (final person in (series['authors'] as List?) ?? const [])
        if (person is Map && (person['type'] as String?)?.toLowerCase() == type)
          ?(person['name'] as String?)?.trim(),
    ]);
    final byChapter = releasesByChapter(releaseResults);
    return MangaUpdatesInfo(
      seriesId: series['series_id'].toString(),
      url: series['url'] as String?,
      rating: rating == null || rating <= 0 || (votes ?? 0) == 0
          ? null
          : rating,
      votes: votes,
      status: parseMangaUpdatesStatus(
        statusText,
        completed: series['completed'] as bool?,
      ),
      statusText: statusText == null || statusText.isEmpty
          ? null
          : statusText.split('\n').first.trim(),
      description: cleanMangaUpdatesDescription(
        series['description'] as String?,
      ),
      coverUrl: _imageUrl(series['image']),
      authors: people('author'),
      artists: people('artist'),
      originalPublishers: _distinct([
        for (final publisher in (series['publishers'] as List?) ?? const [])
          if (publisher is Map &&
              (publisher['type'] as String?)?.toLowerCase() == 'original')
            ?(publisher['publisher_name'] as String?)?.trim(),
      ]),
      genres: _distinct([
        for (final genre in (series['genres'] as List?) ?? const [])
          if (genre is Map) ?(genre['genre'] as String?)?.trim(),
      ]),
      alternativeTitles: _distinct([
        for (final name in (series['associated'] as List?) ?? const [])
          if (name is Map)
            if ((name['title'] as String?)?.trim() case final title?)
              if (title.toLowerCase() !=
                  (series['title'] as String?)?.trim().toLowerCase())
                title,
      ]),
      related: [
        for (final raw in (series['related_series'] as List?) ?? const [])
          if (raw is Map &&
              raw['related_series_id'] != null &&
              raw['related_series_name'] is String)
            (
              seriesId: raw['related_series_id'].toString(),
              name: raw['related_series_name'] as String,
              relation: raw['relation_type'] as String? ?? '',
            ),
      ],
      recommendations: [
        for (final raw
            in (series['category_recommendations'] as List?) ?? const [])
          if (raw is Map &&
              raw['series_id'] != null &&
              raw['series_name'] is String)
            (
              seriesId: raw['series_id'].toString(),
              name: raw['series_name'] as String,
              coverUrl: _imageUrl(raw['series_image']),
            ),
      ],
      releaseDays: _distinctDaysNewestFirst(byChapter.values),
      chapterDays: chapterDaysFromReleases(byChapter),
    );
  }
}

List<String> _distinct(Iterable<String> values) {
  final seen = <String>{};
  return [
    for (final value in values)
      if (value.isNotEmpty && seen.add(value.toLowerCase())) value,
  ];
}

String? _imageUrl(Object? image) {
  final urls = (image as Map?)?['url'] as Map?;
  return (urls?['original'] ?? urls?['thumb']) as String?;
}

// The synopsis ends where MangaUpdates' link sections begin, such as
// "**Official Translations:**", "Original Webtoon:", "Links:" or a bare
// "[Original Novel](https://…)" link line.
final _linkSection = RegExp(
  r'^[ \t]*(?:\*\*|__|\[b\]|\[)?[ \t]*'
  r'(?:official|original|links?\b|raws?\b|licensed|where to read|read (?:it )?(?:on|at)|also available)'
  r'[^\n]*(?::|\]\()',
  caseSensitive: false,
  multiLine: true,
);

const _entities = {
  '&quot;': '"',
  '&#039;': "'",
  '&#39;': "'",
  '&apos;': "'",
  '&lt;': '<',
  '&gt;': '>',
  '&nbsp;': ' ',
  '&amp;': '&',
};

/// The synopsis of a MangaUpdates description, without the official-links
/// sections after it. Null when nothing but links remains.
String? cleanMangaUpdatesDescription(String? raw) {
  if (raw == null) return null;
  var text = raw.replaceAll('\r\n', '\n');
  for (final entry in _entities.entries) {
    text = text.replaceAll(entry.key, entry.value);
  }
  text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  final cut = _linkSection.firstMatch(text);
  if (cut != null) text = text.substring(0, cut.start);
  text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  return text.isEmpty ? null : text;
}

/// A stable key for a chapter number: "12" for 12.0, "12.5" for 12.5.
/// Null for unnumbered chapters.
String? chapterNumberKey(double number) {
  if (!(number >= 0) || !number.isFinite) return null;
  if (number == number.roundToDouble()) return number.toInt().toString();
  return number.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
}

final _chapterNumbers = RegExp(
  r'^\s*(?:c(?:h(?:apter)?)?\.?\s*)?(\d+(?:\.\d+)?)(?:\s*-\s*(\d+(?:\.\d+)?))?',
  caseSensitive: false,
);

/// Chapter number keys a MangaUpdates chapter label covers: "12" â†’ [12],
/// "10-12" â†’ [10, 11, 12]. Empty for labels without a number.
List<String> chapterKeysForLabel(String label) {
  final match = _chapterNumbers.firstMatch(label);
  if (match == null) return const [];
  final start = double.parse(match.group(1)!);
  final endText = match.group(2);
  final end = endText == null ? null : double.parse(endText);
  if (end == null ||
      end <= start ||
      start != start.roundToDouble() ||
      end != end.roundToDouble() ||
      end - start > 50) {
    return [?chapterNumberKey(start)];
  }
  return [
    for (var n = start.toInt(); n <= end.toInt(); n++)
      ?chapterNumberKey(n.toDouble()),
  ];
}

/// Release day per chapter number key, from [releasesByChapter]'s result.
Map<String, DateTime> chapterDaysFromReleases(Map<String, DateTime> byChapter) {
  final days = <String, DateTime>{};
  byChapter.forEach((chapter, day) {
    if (!chapter.startsWith('c:')) return;
    for (final key in chapterKeysForLabel(chapter.substring(2))) {
      final known = days[key];
      if (known == null || day.isBefore(known)) days[key] = day;
    }
  });
  return days;
}

List<DateTime> _distinctDaysNewestFirst(Iterable<DateTime> days) =>
    days.toSet().toList()..sort((a, b) => b.compareTo(a));

/// Fewest MangaUpdates release days worth predicting from.
const kMinMangaUpdatesReleaseDays = 3;

/// Predicts the next release, from MangaUpdates' release dates whenever the
/// series is matched there, and from the source's [chapters] only when it isn't.
///
/// Null when MangaUpdates says the series is completed, on hiatus or axed, or
/// when there is no history to predict from.
NextUpdatePrediction? predictWithMangaUpdates({
  required MangaUpdatesInfo? info,
  required List<ChapterRelease> chapters,
  DateTime? now,
}) {
  if (info != null) {
    if (!info.status.expectsReleases || info.releaseDays.isEmpty) return null;
    final prediction = predictNextUpdate(info.chapterReleases, now: now);
    if (prediction.nextUpdate == null) return null;
    return NextUpdatePrediction(
      intervalDays: prediction.intervalDays,
      nextUpdate: prediction.nextUpdate,
      fromMangaUpdates: true,
    );
  }
  if (chapters.isEmpty) return null;
  final prediction = predictNextUpdate(chapters, now: now);
  return prediction.nextUpdate == null ? null : prediction;
}

String _formatDay(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Parses a MangaUpdates `release_date` ("2026-11-08") to local midnight.
DateTime? parseReleaseDay(String? raw) {
  if (raw == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (year < 1900 || month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }
  return DateTime(year, month, day);
}

/// Distinct release days, newest first, one per chapter (see [releasesByChapter]).
List<DateTime> releaseDaysFromResults(List<dynamic> results) =>
    _distinctDaysNewestFirst(releasesByChapter(results).values);

/// One day per chapter, keyed `c:` plus the chapter label (or `v:`/`d:` for
/// volume-only and unlabeled releases), so re-releases by other groups don't
/// read as extra releases. The group that releases the most chapters sets the
/// day when it released that chapter (an early leak shouldn't shift an
/// official schedule); otherwise the earliest release does.
Map<String, DateTime> releasesByChapter(List<dynamic> results) {
  final releases = <({String chapter, String group, DateTime day})>[];
  for (final result in results) {
    final record = (result as Map?)?['record'] as Map?;
    if (record == null) continue;
    final day = parseReleaseDay(record['release_date'] as String?);
    if (day == null) continue;
    final chapter = (record['chapter'] as String?)?.trim() ?? '';
    final volume = (record['volume'] as String?)?.trim() ?? '';
    final names = [
      for (final group in (record['groups'] as List?) ?? const [])
        if ((group as Map?)?['name'] case final String name) name,
    ]..sort();
    releases.add((
      chapter: chapter.isNotEmpty
          ? 'c:$chapter'
          : volume.isNotEmpty
          ? 'v:$volume'
          : 'd:${_formatDay(day)}',
      group: names.join('|'),
      day: day,
    ));
  }
  final chaptersByGroup = <String, Set<String>>{};
  for (final release in releases) {
    (chaptersByGroup[release.group] ??= {}).add(release.chapter);
  }
  String? mainGroup;
  var mainCount = 0;
  chaptersByGroup.forEach((group, chapters) {
    if (chapters.length > mainCount) {
      mainGroup = group;
      mainCount = chapters.length;
    }
  });

  final byChapter = <String, ({DateTime day, bool main})>{};
  for (final release in releases) {
    final isMain = release.group == mainGroup;
    final known = byChapter[release.chapter];
    if (known == null ||
        (isMain && !known.main) ||
        (isMain == known.main && release.day.isBefore(known.day))) {
      byChapter[release.chapter] = (day: release.day, main: isMain);
    }
  }
  return {for (final entry in byChapter.entries) entry.key: entry.value.day};
}
