import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/migration/domain/bulk_migration_types.dart';
import 'package:tsumiru/src/features/migration/domain/concurrency.dart';
import 'package:tsumiru/src/features/migration/domain/smart_search_engine.dart';

void main() {
  BulkMatcher matcher(SourceSearch search, List<String> sources) =>
      buildSmartMatcher(
        search: search,
        targetSourceIds: sources,
        rateLimiter: RateLimiter(minInterval: Duration.zero),
        sourceNames: const {'broken': 'Broken Scans', 'good': 'Good Scans'},
      );

  final entry = BulkMigrationEntry(fromMangaId: 1, fromTitle: 'Terror Man');

  test('a failing source is skipped and the next one still matches', () async {
    final searched = <String>[];
    final outcome = await matcher((sourceId, query) async {
      searched.add(sourceId);
      if (sourceId == 'broken') {
        throw Exception("Expected start of the object '{', but had 'EOF'");
      }
      return [(id: 42, title: 'Terror Man', thumbnailUrl: null)];
    }, const ['broken', 'good'])(entry, CancelToken());

    expect(searched, ['broken', 'good']);
    expect(outcome.toMangaId, 42);
    expect(outcome.toSourceName, 'Good Scans');
  });

  test('when every source fails the error names them briefly', () async {
    final run = matcher(
      (sourceId, query) async => throw Exception('server stack trace'),
      const ['broken', 'good'],
    )(entry, CancelToken());

    await expectLater(
      run,
      throwsA(
        isA<SourceSearchFailed>()
            .having((e) => e.sources, 'sources', ['Broken Scans', 'Good Scans'])
            .having((e) => '$e', 'message', isNot(contains('stack trace'))),
      ),
    );
  });

  test('no match on a working source is not an error', () async {
    final outcome = await matcher((sourceId, query) async {
      if (sourceId == 'broken') throw Exception('down');
      return const [];
    }, const ['broken', 'good'])(entry, CancelToken());
    expect(outcome.toMangaId, isNull);
  });
}
