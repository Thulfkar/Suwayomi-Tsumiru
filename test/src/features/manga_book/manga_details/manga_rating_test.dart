// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:tsumiru/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:tsumiru/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';

GraphQLClient _dummyClient() =>
    GraphQLClient(link: HttpLink('http://localhost:0'), cache: GraphQLCache());

class _RecordingRepo extends MangaBookRepository {
  _RecordingRepo() : super(_dummyClient());
  final List<(int, String, dynamic)> patched = [];
  @override
  Future<void> patchMangaMeta({
    required int mangaId,
    required String key,
    required dynamic value,
  }) async {
    patched.add((mangaId, key, value));
  }
}

class _FakeMangaWithId extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => null;
}

void main() {
  group('mangaRatingProvider', () {
    test(
      'update stores a half-step score out of 10 plus legacy stars',
      () async {
        final repo = _RecordingRepo();
        final c = ProviderContainer(
          overrides: [
            mangaBookRepositoryProvider.overrideWithValue(repo),
            mangaWithIdProvider(mangaId: 1)
                .overrideWith(() => _FakeMangaWithId()),
          ],
        );
        addTearDown(c.dispose);

        final notifier = c.read(mangaRatingProvider(mangaId: 1).notifier);

        await notifier.update(7.5);
        expect(repo.patched, contains((1, 'flutter_score', '7.5')));
        // Older clients still read stars: 7.5/10 ≈ 4 stars.
        expect(repo.patched, contains((1, 'flutter_rating', '4')));

        // Out-of-range clamps to 10; off-grid values round to the nearest half.
        await notifier.update(14);
        expect(repo.patched, contains((1, 'flutter_score', '10')));
        expect(repo.patched, contains((1, 'flutter_rating', '5')));
        await notifier.update(6.3);
        expect(repo.patched, contains((1, 'flutter_score', '6.5')));

        // Any score is at least one legacy star.
        await notifier.update(.5);
        expect(repo.patched, contains((1, 'flutter_rating', '1')));

        // Clearing (0) is a valid write.
        await notifier.update(0);
        expect(repo.patched, contains((1, 'flutter_score', '0')));
        expect(repo.patched, contains((1, 'flutter_rating', '0')));
      },
    );
  });

  group('personalScore', () {
    test('reads the score, else doubles legacy stars', () {
      expect(MangaMeta(score: 7.5).personalScore, 7.5);
      expect(MangaMeta(score: 7.5, rating: 2).personalScore, 7.5);
      expect(MangaMeta(rating: 4).personalScore, 8);
      expect(MangaMeta().personalScore, 0);
      expect(MangaMeta(score: 12).personalScore, 10);
      expect(MangaMeta(score: double.nan, rating: 3).personalScore, 6);
    });

    test('formats whole scores without a decimal', () {
      expect(formatPersonalScore(8), '8');
      expect(formatPersonalScore(7.5), '7.5');
    });
  });
}
