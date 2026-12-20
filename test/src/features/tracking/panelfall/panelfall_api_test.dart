// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tsumiru/src/features/tracking/panelfall/data/panelfall_api.dart';
import 'package:tsumiru/src/features/tracking/panelfall/domain/panelfall_models.dart';

void main() {
  late List<http.Request> requests;

  PanelfallApi apiAnswering(
    http.Response Function(http.Request request) answer,
  ) {
    requests = [];
    return PanelfallApi(
      client: MockClient((request) async {
        requests.add(request);
        return answer(request);
      }),
      apiKey: '  pf_test  ',
    );
  }

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  test('sends the trimmed key as a bearer token to the v1 base', () async {
    final api = apiAnswering(
      (_) => json({'id': 'u1', 'username': 'reader', 'profile_url': 'https://panelfall.com/u/reader'}),
    );
    final user = await api.me();
    expect(requests.single.url.toString(), 'https://panelfall.com/api/v1/me');
    expect(requests.single.headers['Authorization'], 'Bearer pf_test');
    expect(user.username, 'reader');
    expect(user.url, 'https://panelfall.com/u/reader');
  });

  test('reads /me wrapped in a user object too', () async {
    final api = apiAnswering(
      (_) => json({'user': {'id': 7, 'username': 'wrapped'}}),
    );
    final user = await api.me();
    expect(user.id, '7');
    expect(user.username, 'wrapped');
  });

  test('maps error answers to PanelfallException', () async {
    final api = apiAnswering(
      (_) => json({'error': {'code': 'plus_required', 'message': 'Needs Panelfall+'}}, 403),
    );
    await expectLater(
      api.me(),
      throwsA(
        isA<PanelfallException>()
            .having((e) => e.needsPlus, 'needsPlus', isTrue)
            .having((e) => e.code, 'code', 'plus_required')
            .having((e) => e.toString(), 'text', contains('Needs Panelfall+')),
      ),
    );
  });

  test('search encodes the query and accepts a series list', () async {
    final api = apiAnswering(
      (_) => json({
        'series': [
          {'id': 's1', 'title': 'Solo Leveling', 'slug': 'solo-leveling', 'chapters': 200},
          {'title': 'no id, dropped'},
        ],
      }),
    );
    final results = await api.search('solo leveling');
    expect(requests.single.url.path, '/api/v1/series');
    expect(requests.single.url.queryParameters['q'], 'solo leveling');
    expect(results, hasLength(1));
    expect(results.single.url, 'https://panelfall.com/series/solo-leveling');
    expect(results.single.chapters, 200);
  });

  test('search accepts a bare list answer', () async {
    final api = apiAnswering((_) => json([{'id': 's2', 'title': 'Bare'}]));
    expect((await api.search('x')).single.title, 'Bare');
  });

  test('series and entry return null on 404', () async {
    final api = apiAnswering(
      (_) => json({'error': {'code': 'not_found', 'message': 'nope'}}, 404),
    );
    expect(await api.series('anilist:1'), isNull);
    expect(requests.single.url.path, '/api/v1/series/anilist%3A1');
    expect(await api.entry('s1'), isNull);
  });

  test('updateEntry PATCHes only given fields and reads the entry', () async {
    final api = apiAnswering(
      (_) => json({
        'entry': {'series_id': 's1', 'shelf': 'reading', 'chapter': 112, 'score': 9},
        'warning': null,
      }),
    );
    final result = await api.updateEntry(
      's1',
      shelf: PanelfallShelf.reading,
      chapter: 112,
    );
    final request = requests.single;
    expect(request.method, 'PATCH');
    expect(request.url.path, '/api/v1/library/s1');
    expect(jsonDecode(request.body), {'shelf': 'reading', 'chapter': 112});
    expect(result.entry.shelf, PanelfallShelf.reading);
    expect(result.entry.chapter, 112);
    expect(result.entry.score, 9);
    expect(result.warning, isNull);
  });

  test('updateEntry passes on a warning', () async {
    final api = apiAnswering(
      (_) => json({'entry': {'series_id': 's1', 'chapter': 50}, 'warning': 'Capped at 50'}),
    );
    expect((await api.updateEntry('s1', chapter: 80)).warning, 'Capped at 50');
  });

  test('deleteEntry treats 404 as done', () async {
    final api = apiAnswering((_) => http.Response('', 404));
    await api.deleteEntry('s1');
    expect(requests.single.method, 'DELETE');
  });

  group('PanelfallLink', () {
    test('round-trips through manga meta', () {
      const link = PanelfallLink(seriesId: 's1', title: 'T', url: 'https://x');
      final back = PanelfallLink.decode(link.encode())!;
      expect(back.seriesId, 's1');
      expect(back.title, 'T');
      expect(back.url, 'https://x');
    });

    test('ignores junk', () {
      expect(PanelfallLink.decode(null), isNull);
      expect(PanelfallLink.decode('not json'), isNull);
      expect(PanelfallLink.decode('{"title":"no id"}'), isNull);
    });
  });
}
