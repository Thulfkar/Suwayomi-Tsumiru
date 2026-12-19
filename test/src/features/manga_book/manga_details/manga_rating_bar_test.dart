import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumiru/src/features/manga_book/data/manga_book/manga_book_repository.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:tsumiru/src/features/manga_book/presentation/manga_details/controller/manga_details_controller.dart';
import 'package:tsumiru/src/features/manga_book/presentation/manga_details/widgets/manga_rating_bar.dart';
import 'package:tsumiru/src/l10n/generated/app_localizations.dart';

class _RecordingRepo extends MangaBookRepository {
  _RecordingRepo()
    : super(
        GraphQLClient(
          link: HttpLink('http://localhost:0'),
          cache: GraphQLCache(),
        ),
      );
  final List<(String, dynamic)> patched = [];
  @override
  Future<void> patchMangaMeta({
    required int mangaId,
    required String key,
    required dynamic value,
  }) async => patched.add((key, value));
}

class _NoManga extends MangaWithId {
  @override
  Future<MangaDto?> build({required int mangaId}) async => null;
}

void main() {
  Future<_RecordingRepo> pump(
    WidgetTester tester, {
    bool compact = false,
  }) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _RecordingRepo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mangaBookRepositoryProvider.overrideWithValue(repo),
          mangaWithIdProvider(mangaId: 1).overrideWith(_NoManga.new),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: MangaRatingBar(mangaId: 1, compact: compact),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('ten stars fit a phone and halves set half points', (
    tester,
  ) async {
    final repo = await pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('–/10'), findsOneWidget);

    final row = tester.getRect(find.byType(GestureDetector).first);
    final cell = row.width / 10;
    expect(row.right, lessThanOrEqualTo(412));
    expect(cell, greaterThanOrEqualTo(30), reason: 'half-stars stay tappable');

    // First half of the 4th star → 3.5.
    await tester.tapAt(Offset(row.left + cell * 3 + cell * .25, row.center.dy));
    await tester.pumpAndSettle();
    expect(repo.patched, contains(('flutter_score', '3.5')));

    // Second half of the 4th star → 4.
    await tester.tapAt(Offset(row.left + cell * 3 + cell * .75, row.center.dy));
    await tester.pumpAndSettle();
    expect(repo.patched, contains(('flutter_score', '4')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact bar stays on one line', (tester) async {
    await pump(tester, compact: true);
    expect(tester.takeException(), isNull);
    expect(find.text('Your rating'), findsNothing);
  });
}
