import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tsumiru/src/features/manga_book/data/recommendations/providers/anilist_provider.dart';
import 'package:tsumiru/src/features/manga_book/data/recommendations/recommendation_provider.dart';

void main() {
  Future<List<Recommendation>> fetch(String body) {
    final client = MockClient((_) async => http.Response(body, 403));
    addTearDown(client.close);
    return const AnilistProvider().fetch(
      RecommendationContext(
        title: 'Example',
        remoteIdByTracker: const {'anilist': '1'},
        sourceName: '',
        mangaUrl: null,
        client: client,
      ),
    );
  }

  group('pickAnilistSearchMatch', () {
    Map<String, Object?> media(
      String english, [
      List<String> synonyms = const [],
    ]) => {
      'title': {'english': english, 'romaji': null, 'native': null},
      'synonyms': synonyms,
    };

    test('an exact title wins over sequels that contain it', () {
      final picked = pickAnilistSearchMatch([
        media('Solo Leveling: Ragnarok'),
        media('Solo Leveling'),
      ], 'Solo Leveling');
      expect(picked, [media('Solo Leveling')]);
    });

    test('a synonym counts as the title', () {
      final picked = pickAnilistSearchMatch([
        media('Its Been 30 Years', ['30 Years After the Prologue']),
      ], '30 Years After the Prologue');
      expect(picked, hasLength(1));
    });

    test('the only result containing the title is used', () {
      expect(
        pickAnilistSearchMatch([media('The Extra Academy')], 'Extra Academy'),
        hasLength(1),
      );
    });

    test('nothing when the series is not there or is ambiguous', () {
      expect(pickAnilistSearchMatch([media('Other')], 'Missing'), isEmpty);
      expect(
        pickAnilistSearchMatch([
          media('Blue Lock: Episode Nagi'),
          media('Blue Lock: Kaiser'),
        ], 'Blue Lock'),
        isEmpty,
      );
    });
  });

  test('recognizes the confirmed AniList API outage response', () async {
    await expectLater(
      fetch(
        r'''{"errors":[{"message":"The AniList API has been temporarily disabled due to severe stability issues.","status":403,"locations":[{"line":1,"column":1}]}],"data":null}''',
      ),
      throwsA(isA<RecommendationServiceUnavailable>()),
    );
  });

  for (final body in [
    '<html>Forbidden</html>',
    '{invalid',
    '{"errors":[{"message":"Forbidden"}]}',
    '{"errors":"Forbidden"}',
    'null',
  ]) {
    test('other 403 responses retain their HTTP error: $body', () async {
      await expectLater(
        fetch(body),
        throwsA(
          isA<RecommendationHttpException>().having(
            (error) => error.statusCode,
            'statusCode',
            403,
          ),
        ),
      );
    });
  }
}
