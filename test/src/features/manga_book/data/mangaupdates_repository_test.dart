import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/manga_book/data/mangaupdates/mangaupdates_repository.dart';
import 'package:tsumiru/src/features/manga_book/domain/mangaupdates/mangaupdates_model.dart';

void main() {
  late SharedPreferences prefs;
  late DateTime now;
  late List<String> calls;
  var failing = false;

  final client = MockClient((request) async {
    calls.add(request.url.path);
    if (failing) return http.Response('', 503);
    switch (request.url.path) {
      case '/v1/series/search':
        return http.Response(
          jsonEncode({
            'results': [
              {
                'hit_title': 'One Piece',
                'record': {
                  'series_id': 55099564912,
                  'title': 'One Piece',
                  'type': 'Manga',
                },
              },
              {
                'hit_title': 'One Piece Party',
                'record': {
                  'series_id': 49512032547,
                  'title': 'One Piece Party',
                  'type': 'Manga',
                },
              },
            ],
          }),
          200,
        );
      case '/v1/series/55099564912':
        return http.Response(
          jsonEncode({
            'series_id': 55099564912,
            'url': 'https://www.mangaupdates.com/series/pb8uwds/one-piece',
            'bayesian_rating': 8.89,
            'rating_votes': 5371,
            'status': '115 Volumes (Ongoing)',
            'completed': false,
          }),
          200,
        );
      case '/v1/releases/search':
        expect(jsonDecode(request.body), containsPair('search', '55099564912'));
        return http.Response(
          jsonEncode({
            'results': [
              for (final (date, chapter) in [
                ('2026-11-08', '1198'),
                ('2026-11-01', '1197'),
                ('2026-10-25', '1196'),
              ])
                {
                  'record': {
                    'release_date': date,
                    'chapter': chapter,
                    'groups': [
                      {'name': 'Viz'},
                    ],
                  },
                },
            ],
          }),
          200,
        );
    }
    return http.Response('', 404);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 11, 12);
    calls = [];
    failing = false;
  });

  MangaUpdatesRepository repo() =>
      MangaUpdatesRepository(prefs: prefs, client: client, clock: () => now);

  test('matches by title, then serves from cache', () async {
    final repository = repo();
    expect(repository.peek(title: 'One Piece').needsFetch, isTrue);

    final info = await repository.infoFor(title: 'One Piece');
    expect(info?.seriesId, '55099564912');
    expect(info?.rating, 8.89);
    expect(info?.status, MangaUpdatesStatus.ongoing);
    expect(info?.releaseDays.length, 3);
    expect(calls, [
      '/v1/series/search',
      '/v1/series/55099564912',
      '/v1/releases/search',
    ]);

    calls.clear();
    final again = await repository.infoFor(title: 'One Piece');
    expect(again?.rating, 8.89);
    expect(calls, isEmpty);

    final peeked = repository.peek(title: 'One Piece');
    expect(peeked.needsFetch, isFalse);
    expect(peeked.info?.seriesId, '55099564912');
  });

  test('a tracker link skips the title search', () async {
    await repo().infoFor(title: 'Whatever', linkedSeriesId: '55099564912');
    expect(calls, isNot(contains('/v1/series/search')));
  });

  test('serves the stale copy while MangaUpdates is down', () async {
    final repository = repo();
    await repository.infoFor(title: 'One Piece');
    now = now.add(const Duration(days: 1));
    expect(repository.peek(title: 'One Piece').needsFetch, isTrue);

    failing = true;
    final stale = await repository.infoFor(title: 'One Piece');
    expect(stale?.rating, 8.89);
  });

  test('concurrent lookups of one series share the requests', () async {
    final repository = repo();
    await Future.wait([
      repository.infoFor(title: 'x', linkedSeriesId: '55099564912'),
      repository.infoFor(title: 'x', linkedSeriesId: '55099564912'),
    ]);
    expect(calls.where((c) => c == '/v1/series/55099564912').length, 1);
  });

  test('warm fetches each series once per session', () async {
    final repository = repo();
    const entry = (title: 'One Piece', linkedSeriesId: null);
    expect(await repository.warm([entry]), isTrue);
    calls.clear();
    now = now.add(const Duration(days: 1));
    expect(await repository.warm([entry]), isFalse);
    expect(calls, isEmpty);
  });

  test('an unmatched title is not searched again for a while', () async {
    final repository = repo();
    expect(await repository.infoFor(title: 'No Such Series'), isNull);
    calls.clear();
    expect(repository.peek(title: 'No Such Series').needsFetch, isFalse);
    expect(await repository.infoFor(title: 'No Such Series'), isNull);
    expect(calls, isEmpty);
  });
}
