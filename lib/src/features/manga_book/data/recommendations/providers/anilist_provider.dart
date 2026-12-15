// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../../library/domain/duplicate_matcher.dart';
import '../recommendation_provider.dart';

const _endpoint = 'https://graphql.anilist.co/';

Iterable<String> _mediaTitles(Map media) sync* {
  final t = (media['title'] as Map?) ?? const {};
  for (final key in const ['romaji', 'english', 'native']) {
    if (t[key] case final String title) yield title;
  }
  for (final synonym in (media['synonyms'] as List?) ?? const []) {
    if (synonym is String) yield synonym;
  }
}

/// The search result that is [search], so one series' recommendations are
/// never mixed with a sequel's or spin-off's: the first result whose title or
/// synonym equals it, else the only one containing it. Empty when neither
/// exists, meaning the series isn't on AniList.
@visibleForTesting
List<dynamic> pickAnilistSearchMatch(List<dynamic> media, String search) {
  final wanted = normalizeTitle(search);
  if (wanted.isEmpty) return const [];
  for (final m in media) {
    if (m is Map && _mediaTitles(m).any((t) => normalizeTitle(t) == wanted)) {
      return [m];
    }
  }
  final containing = [
    for (final m in media)
      if (m is Map &&
          _mediaTitles(m).any((t) => normalizeTitle(t).contains(wanted)))
        m,
  ];
  return containing.length == 1 ? containing : const [];
}

const _recFields = r'''
recommendations {
  edges {
    node {
      mediaRecommendation {
        countryOfOrigin
        title { romaji english native }
        synonyms
        coverImage { large }
        siteUrl
      }
    }
  }
}
''';

class AnilistProvider extends TrackerRecommendationProvider {
  const AnilistProvider();

  @override
  String get name => 'AniList';
  @override
  String get category => 'Community recommendations';
  @override
  String get trackerKey => 'anilist';
  @override
  bool get supportsWeb => true;

  @override
  Future<List<Recommendation>> fetchById(
      RecommendationContext ctx, String remoteId) {
    const query = '''
query Recommendations(\$id: Int!) {
  Page { media(id: \$id, type: MANGA) { $_recFields } }
}
''';
    return _run(ctx, query, {'id': int.tryParse(remoteId)});
  }

  @override
  Future<List<Recommendation>> fetchBySearch(RecommendationContext ctx) {
    const query = '''
query Recommendations(\$search: String!) {
  Page { media(search: \$search, type: MANGA) {
    title { romaji english native }
    synonyms
    $_recFields
  } }
}
''';
    return _run(ctx, query, {'search': ctx.title}, searchFilter: ctx.title);
  }

  Future<List<Recommendation>> _run(
    RecommendationContext ctx,
    String query,
    Map<String, dynamic> variables, {
    String? searchFilter,
  }) async {
    final response = await ctx.client.post(
      Uri.parse(_endpoint),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'query': query, 'variables': variables}),
    );
    if (response.statusCode != 200) {
      try {
        final payload = jsonDecode(response.body);
        final errors = payload is Map ? payload['errors'] : null;
        if (errors is List &&
            errors.any(
              (error) =>
                  error is Map &&
                  error['message'] ==
                      'The AniList API has been temporarily disabled due to severe stability issues.',
            )) {
          throw const RecommendationServiceUnavailable();
        }
      } on FormatException {
        // Non-JSON error pages still use the HTTP error below.
      }
      throw RecommendationHttpException(response.statusCode);
    }
    var media = (jsonDecode(response.body)['data']?['Page']?['media']
        as List?) ??
        const [];
    if (searchFilter != null) {
      media = pickAnilistSearchMatch(media, searchFilter);
    }
    final out = <Recommendation>[];
    for (final m in media) {
      final edges = ((m as Map)['recommendations']?['edges'] as List?) ??
          const [];
      for (final edge in edges) {
        final rec = ((edge as Map)['node']?['mediaRecommendation']) as Map?;
        if (rec == null) continue;
        final url = rec['siteUrl'] as String?;
        if (url == null) continue; // Komikku drops recs without a siteUrl.
        out.add(Recommendation(
          title: _title(rec),
          category: category,
          coverUrl: (rec['coverImage'] as Map?)?['large'] as String?,
          sourceUrl: url,
        ));
      }
    }
    return out;
  }

  String _title(Map rec) {
    final t = (rec['title'] as Map?) ?? const {};
    final english = t['english'] as String?;
    final romaji = t['romaji'] as String?;
    final native = t['native'] as String?;
    final synonym = ((rec['synonyms'] as List?) ?? const []).isNotEmpty
        ? (rec['synonyms'] as List).first as String?
        : null;
    final isJp = rec['countryOfOrigin'] == 'JP';
    if (english != null && english.isNotEmpty) return english;
    if (isJp && romaji != null && romaji.isNotEmpty) return romaji;
    if (synonym != null && synonym.isNotEmpty) return synonym;
    if (!isJp && romaji != null && romaji.isNotEmpty) return romaji;
    return native ?? 'NO NAME FOUND';
  }
}
