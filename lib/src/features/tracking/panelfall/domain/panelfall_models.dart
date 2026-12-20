// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

/// Panelfall's shelves; `plan` is "Want to read" on the site.
enum PanelfallShelf {
  reading('reading'),
  completed('completed'),
  plan('plan'),
  dropped('dropped'),
  marinating('marinating');

  const PanelfallShelf(this.apiValue);
  final String apiValue;

  static PanelfallShelf? fromApi(Object? value) {
    if (value is! String) return null;
    for (final shelf in values) {
      if (shelf.apiValue == value) return shelf;
    }
    return null;
  }
}

String _string(Map<String, Object?> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value is String && value.isNotEmpty) return value;
    if (value is num) return value.toString();
  }
  return '';
}

int? _int(Map<String, Object?> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = num.tryParse(value);
      if (parsed != null) return parsed.toInt();
    }
  }
  return null;
}

String? _cover(Map<String, Object?> json) {
  for (final key in const ['cover_url', 'cover', 'image_url', 'image']) {
    final value = json[key];
    if (value is String && value.isNotEmpty) return value;
    if (value is Map) {
      for (final size in const ['large', 'original', 'medium', 'url', 'small']) {
        final url = value[size];
        if (url is String && url.isNotEmpty) return url;
      }
    }
  }
  return null;
}

class PanelfallUser {
  const PanelfallUser({required this.id, required this.username, this.url});

  factory PanelfallUser.fromJson(Map<String, Object?> json) => PanelfallUser(
    id: _string(json, const ['id', 'user_id']),
    username: _string(json, const ['username', 'name', 'handle']),
    url: _string(json, const ['profile_url', 'url', 'link', 'profile']).let(
      (s) => s.isEmpty ? null : s,
    ),
  );

  final String id;
  final String username;
  final String? url;
}

class PanelfallSeries {
  const PanelfallSeries({
    required this.id,
    required this.title,
    this.number,
    this.slug,
    this.coverUrl,
    this.url,
    this.chapters,
    this.type,
    this.status,
  });

  factory PanelfallSeries.fromJson(Map<String, Object?> json) {
    final slug = _string(json, const ['slug']);
    return PanelfallSeries(
      id: _string(json, const ['id', 'series_id', 'uuid']),
      title: _string(json, const ['title', 'name', 'english_title']),
      number: _int(json, const ['number']),
      slug: slug.isEmpty ? null : slug,
      coverUrl: _cover(json),
      url: _string(json, const ['url', 'link', 'page_url']).let(
        (s) => s.isNotEmpty
            ? s
            : slug.isNotEmpty
            ? 'https://panelfall.com/series/$slug'
            : null,
      ),
      chapters: _int(json, const ['chapters', 'chapter_count', 'total_chapters']),
      type: _string(json, const ['type', 'format']).let(
        (s) => s.isEmpty ? null : s,
      ),
      status: _string(json, const ['status', 'publishing_status']).let(
        (s) => s.isEmpty ? null : s,
      ),
    );
  }

  final String id;
  final String title;
  final int? number;
  final String? slug;
  final String? coverUrl;
  final String? url;
  final int? chapters;
  final String? type;
  final String? status;
}

class PanelfallSearchResult {
  const PanelfallSearchResult(this.series, {this.matchedById = false});
  final PanelfallSeries series;

  /// Found through the manga's AniList or MyAnimeList id, not its title.
  final bool matchedById;
}

class PanelfallEntry {
  const PanelfallEntry({
    required this.seriesId,
    this.shelf,
    this.chapter,
    this.score,
  });

  factory PanelfallEntry.fromJson(Map<String, Object?> json) => PanelfallEntry(
    seriesId: _string(json, const ['series_id', 'id']),
    shelf: PanelfallShelf.fromApi(json['shelf']),
    chapter: _int(json, const ['chapter']),
    score: _int(json, const ['score']),
  );

  final String seriesId;
  final PanelfallShelf? shelf;
  final int? chapter;
  final int? score;
}

class PanelfallUpdateResult {
  const PanelfallUpdateResult({required this.entry, this.warning});
  final PanelfallEntry entry;
  final String? warning;
}

/// Which Panelfall series a server manga is tracked as. Stored in manga meta,
/// so it follows the server rather than the device.
class PanelfallLink {
  const PanelfallLink({required this.seriesId, required this.title, this.url});

  final String seriesId;
  final String title;
  final String? url;

  String encode() => jsonEncode({
    'id': seriesId,
    'title': title,
    if (url != null) 'url': url,
  });

  static PanelfallLink? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final id = json['id'];
      if (id is! String || id.isEmpty) return null;
      final title = json['title'];
      final url = json['url'];
      return PanelfallLink(
        seriesId: id,
        title: title is String ? title : '',
        url: url is String && url.isNotEmpty ? url : null,
      );
    } catch (_) {
      return null;
    }
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
