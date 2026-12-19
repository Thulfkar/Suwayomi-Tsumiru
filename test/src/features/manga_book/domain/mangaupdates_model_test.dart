import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/manga_book/data/mangaupdates/mangaupdates_repository.dart';
import 'package:tsumiru/src/features/manga_book/domain/mangaupdates/mangaupdates_model.dart';

Map<String, Object?> _release(
  String date,
  String chapter, [
  List<String> groups = const ['Viz', 'MANGA Plus'],
]) => {
  'record': {
    'release_date': date,
    'chapter': chapter,
    'volume': null,
    'groups': [
      for (final g in groups) {'name': g},
    ],
  },
};

void main() {
  group('parseMangaUpdatesStatus', () {
    test('reads the bracketed status', () {
      expect(
        parseMangaUpdatesStatus('115 Volumes (Ongoing)'),
        MangaUpdatesStatus.ongoing,
      );
      expect(
        parseMangaUpdatesStatus('28 Volumes (Complete)', completed: true),
        MangaUpdatesStatus.completed,
      );
      expect(
        parseMangaUpdatesStatus('39 Volumes + Volume 0 (Hiatus) '),
        MangaUpdatesStatus.hiatus,
      );
    });

    test('axed wins over complete', () {
      expect(
        parseMangaUpdatesStatus(
          '3 Volumes (Complete/Cancelled)',
          completed: true,
        ),
        MangaUpdatesStatus.axed,
      );
      expect(
        parseMangaUpdatesStatus('2 Volumes (Discontinued)'),
        MangaUpdatesStatus.axed,
      );
      expect(
        parseMangaUpdatesStatus('4 Volumes (Axed)'),
        MangaUpdatesStatus.axed,
      );
    });

    test('the first line outranks season notes', () {
      expect(
        parseMangaUpdatesStatus(
          '3 Volumes (Ongoing)\n\nS1: 100 Chapters (Complete)',
        ),
        MangaUpdatesStatus.ongoing,
      );
      expect(
        parseMangaUpdatesStatus('3 Volumes\n\nS2 (Hiatus)'),
        MangaUpdatesStatus.hiatus,
      );
    });

    test('falls back to the completed flag', () {
      expect(
        parseMangaUpdatesStatus('12 Volumes', completed: true),
        MangaUpdatesStatus.completed,
      );
      expect(
        parseMangaUpdatesStatus('12 Volumes', completed: false),
        MangaUpdatesStatus.ongoing,
      );
      expect(parseMangaUpdatesStatus(null), MangaUpdatesStatus.unknown);
    });

    test('only ongoing and unknown expect releases', () {
      expect(MangaUpdatesStatus.ongoing.expectsReleases, isTrue);
      expect(MangaUpdatesStatus.unknown.expectsReleases, isTrue);
      expect(MangaUpdatesStatus.completed.expectsReleases, isFalse);
      expect(MangaUpdatesStatus.hiatus.expectsReleases, isFalse);
      expect(MangaUpdatesStatus.axed.expectsReleases, isFalse);
    });
  });

  group('releaseDaysFromResults', () {
    test('keeps one day per chapter, newest first', () {
      final days = releaseDaysFromResults([
        _release('2026-11-08', '1198'),
        _release('2026-11-01', '1197'),
        _release('2026-11-02', '1197', ['Fan Group']),
      ]);
      expect(days, [DateTime(2026, 11, 8), DateTime(2026, 11, 1)]);
    });

    test("the main group's date beats an earlier leak", () {
      final days = releaseDaysFromResults([
        _release('2026-07-12', '1188'),
        _release('2026-07-05', '1187'),
        _release('2026-07-02', '1187', ['Manga Trend']),
        _release('2026-06-28', '1186'),
      ]);
      expect(days, [
        DateTime(2026, 7, 12),
        DateTime(2026, 7, 5),
        DateTime(2026, 6, 28),
      ]);
    });

    test('skips malformed dates', () {
      expect(releaseDaysFromResults([_release('soon', '1')]), isEmpty);
    });
  });

  test('json round trip keeps every field', () {
    final info = MangaUpdatesInfo(
      seriesId: '55099564912',
      url: 'https://www.mangaupdates.com/series/pb8uwds/one-piece',
      rating: 8.89,
      votes: 5371,
      status: MangaUpdatesStatus.hiatus,
      statusText: '115 Volumes (Hiatus)',
      releaseDays: [DateTime(2026, 11, 8), DateTime(2026, 11, 1)],
    );
    final copy = MangaUpdatesInfo.fromJson(info.toJson());
    expect(copy.seriesId, info.seriesId);
    expect(copy.url, info.url);
    expect(copy.rating, info.rating);
    expect(copy.votes, info.votes);
    expect(copy.status, info.status);
    expect(copy.statusText, info.statusText);
    expect(copy.releaseDays, info.releaseDays);
  });

  test('fromApi hides a rating with no votes', () {
    final info = MangaUpdatesInfo.fromApi({
      'series_id': 1,
      'bayesian_rating': 0,
      'rating_votes': 0,
      'status': '1 Volume (Ongoing)\n\nextra notes',
      'completed': false,
    }, const []);
    expect(info.rating, isNull);
    expect(info.status, MangaUpdatesStatus.ongoing);
    expect(info.statusText, '1 Volume (Ongoing)');
  });

  group('predictWithMangaUpdates', () {
    final now = DateTime(2026, 11, 12);
    final weekly = MangaUpdatesInfo(
      seriesId: '1',
      status: MangaUpdatesStatus.ongoing,
      releaseDays: [
        for (var week = 0; week < 6; week++) DateTime(2026, 11, 8 - week * 7),
      ],
    );

    test('predicts from MangaUpdates release days', () {
      final prediction = predictWithMangaUpdates(
        info: weekly,
        chapters: const [],
        now: now,
      );
      expect(prediction?.fromMangaUpdates, isTrue);
      expect(prediction?.intervalDays, 7);
      expect(prediction?.nextUpdate, DateTime(2026, 11, 15));
    });

    test('no prediction for hiatus, axed or completed series', () {
      for (final status in [
        MangaUpdatesStatus.hiatus,
        MangaUpdatesStatus.axed,
        MangaUpdatesStatus.completed,
      ]) {
        final info = MangaUpdatesInfo(
          seriesId: '1',
          status: status,
          releaseDays: weekly.releaseDays,
        );
        expect(
          predictWithMangaUpdates(info: info, chapters: const [], now: now),
          isNull,
          reason: status.name,
        );
      }
    });

    final sourceChapters = [
      for (var week = 0; week < 6; week++)
        (
          uploadMs: DateTime(
            2026,
            11,
            10 - week * 7,
            12,
          ).millisecondsSinceEpoch,
          fetchMs: 0,
        ),
    ];

    test('a matched series never predicts from the source', () {
      final info = MangaUpdatesInfo(
        seriesId: '1',
        status: MangaUpdatesStatus.ongoing,
        releaseDays: [DateTime(2026, 11, 8)],
      );
      final prediction = predictWithMangaUpdates(
        info: info,
        chapters: sourceChapters,
        now: now,
      );
      expect(prediction?.fromMangaUpdates, isTrue);
      expect(prediction?.nextUpdate, DateTime(2026, 11, 15));
      expect(
        predictWithMangaUpdates(
          info: MangaUpdatesInfo(
            seriesId: '1',
            status: MangaUpdatesStatus.ongoing,
            releaseDays: const [],
          ),
          chapters: sourceChapters,
          now: now,
        ),
        isNull,
      );
    });

    test('an unmatched series predicts from the source', () {
      final prediction = predictWithMangaUpdates(
        info: null,
        chapters: sourceChapters,
        now: now,
      );
      expect(prediction?.fromMangaUpdates, isFalse);
      expect(prediction?.nextUpdate, DateTime(2026, 11, 17));
    });
  });

  group('cleanMangaUpdatesDescription', () {
    test('drops the official-links sections', () {
      expect(
        cleanMangaUpdatesDescription(
          'From Viz:  \nLuffy sets out to sea.\n\nBest-selling manga.\n\n'
          '**Official Japanese:**  \n[Jump](https://x)\n\n'
          '**Official Translations:**  \nManga Plus',
        ),
        'From Viz:  \nLuffy sets out to sea.\n\nBest-selling manga.',
      );
      expect(
        cleanMangaUpdatesDescription(
          'A noble returns.\n\nOriginal Webtoon: KakaoPage\n'
          'Official Translations: Asura',
        ),
        'A noble returns.',
      );
      expect(
        cleanMangaUpdatesDescription(
          'It turns out the real story is about an academy?\n\n'
          '[Original Novel](https://series.naver.com/novel/1)',
        ),
        'It turns out the real story is about an academy?',
      );
    });

    test('decodes entities and gives up when only links remain', () {
      expect(
        cleanMangaUpdatesDescription('Tom &amp; Jerry&#039;s &quot;war&quot;'),
        'Tom & Jerry\'s "war"',
      );
      expect(cleanMangaUpdatesDescription('**Official:** link'), isNull);
      expect(cleanMangaUpdatesDescription(null), isNull);
    });
  });

  group('chapter numbers', () {
    test('keys are stable for whole and fractional numbers', () {
      expect(chapterNumberKey(12), '12');
      expect(chapterNumberKey(12.5), '12.5');
      expect(chapterNumberKey(-1), isNull);
    });

    test('labels expand ranges', () {
      expect(chapterKeysForLabel('1198'), ['1198']);
      expect(chapterKeysForLabel('10-12'), ['10', '11', '12']);
      expect(chapterKeysForLabel('c.56.5'), ['56.5']);
      expect(chapterKeysForLabel('Oneshot'), isEmpty);
    });

    test('a chapter gets the release day MangaUpdates lists for it', () {
      final info = MangaUpdatesInfo.fromApi(
        {'series_id': 1},
        [_release('2026-11-08', '1198'), _release('2026-11-01', '1196-1197')],
      );
      expect(info.releaseDayFor(1198), DateTime(2026, 11, 8));
      expect(info.releaseDayFor(1197), DateTime(2026, 11, 1));
      expect(info.releaseDayFor(1195), isNull);
      final copy = MangaUpdatesInfo.fromJson(info.toJson());
      expect(copy.releaseDayFor(1196), DateTime(2026, 11, 1));
    });
  });

  test(
    'fromApi reads people, publishers, genres, related and recommendations',
    () {
      final info = MangaUpdatesInfo.fromApi({
        'series_id': 1,
        'description': 'Plot.\n\n**Official Japanese:** x',
        'image': {
          'url': {'original': 'https://cdn/i1.jpg'},
        },
        'authors': [
          {'name': 'ODA Eiichiro', 'type': 'Author'},
          {'name': 'ODA Eiichiro', 'type': 'Artist'},
        ],
        'publishers': [
          {'publisher_name': 'MANGA Plus', 'type': 'English'},
          {'publisher_name': 'Shueisha', 'type': 'Original'},
        ],
        'genres': [
          {'genre': 'Action'},
          {'genre': 'Adventure'},
        ],
        'related_series': [
          {
            'related_series_id': 49512032547,
            'related_series_name': 'One Piece Party',
            'relation_type': 'Spin-Off',
          },
        ],
        'category_recommendations': [
          {
            'series_id': 7,
            'series_name': 'Seven',
            'series_image': {
              'url': {'original': 'https://cdn/i7.jpg'},
            },
          },
        ],
      }, const []);
      expect(info.description, 'Plot.');
      expect(info.coverUrl, 'https://cdn/i1.jpg');
      expect(info.authors, ['ODA Eiichiro']);
      expect(info.artists, ['ODA Eiichiro']);
      expect(info.originalPublishers, ['Shueisha']);
      expect(info.genres, ['Action', 'Adventure']);
      expect(info.related.single.seriesId, '49512032547');
      expect(info.related.single.relation, 'Spin-Off');
      expect(info.recommendations.single.coverUrl, 'https://cdn/i7.jpg');

      final copy = MangaUpdatesInfo.fromJson(info.toJson());
      expect(copy.description, info.description);
      expect(copy.originalPublishers, info.originalPublishers);
      expect(copy.genres, info.genres);
      expect(copy.related.single.name, 'One Piece Party');
      expect(copy.recommendations.single.name, 'Seven');
    },
  );

  test('alternative titles skip the main title and duplicates', () {
    final info = MangaUpdatesInfo.fromApi({
      'series_id': 1,
      'title': 'Solo Leveling',
      'associated': [
        {'title': 'Na Honjaman Level Up'},
        {'title': 'solo leveling'},
        {'title': 'Na Honjaman Level Up'},
        {'title': '  Chỉ Mình Tôi Thăng Cấp '},
        {'title': ''},
      ],
    }, const []);
    expect(info.alternativeTitles, [
      'Na Honjaman Level Up',
      'Chỉ Mình Tôi Thăng Cấp',
    ]);
    expect(
      MangaUpdatesInfo.fromJson(info.toJson()).alternativeTitles,
      info.alternativeTitles,
    );
    expect(
      MangaUpdatesInfo.fromApi({'series_id': 2}, const []).alternativeTitles,
      isEmpty,
    );
  });

  group('pickMangaUpdatesMatch', () {
    Map<String, Object?> hit(int id, String title, String type) => {
      'hit_title': title,
      'record': {'series_id': id, 'title': title, 'type': type},
    };

    test('takes the single exact title match', () {
      expect(
        pickMangaUpdatesMatch('one piece', [
          hit(1, 'One Piece', 'Manga'),
          hit(2, 'One Piece Party', 'Manga'),
        ]),
        '1',
      );
    });

    test('prefers the comic over a same-named novel', () {
      expect(
        pickMangaUpdatesMatch('solo leveling', [
          hit(1, 'Solo Leveling', 'Manhwa'),
          hit(2, 'Solo Leveling', 'Novel'),
        ]),
        '1',
      );
    });

    test('gives up when two comics share the title', () {
      expect(
        pickMangaUpdatesMatch('blue', [
          hit(1, 'Blue', 'Manga'),
          hit(2, 'Blue', 'Manhwa'),
        ]),
        isNull,
      );
    });
  });
}
