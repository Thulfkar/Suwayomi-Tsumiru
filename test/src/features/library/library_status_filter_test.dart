import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/constants/enum.dart';
import 'package:tsumiru/src/features/library/presentation/library/controller/library_controller.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/graphql/__generated__/fragment.graphql.dart';
import 'package:tsumiru/src/features/manga_book/domain/manga/manga_model.dart';
import 'package:tsumiru/src/graphql/__generated__/schema.graphql.dart';

MangaDto _manga(int id, Enum$MangaStatus status) => Fragment$MangaDto(
  id: id,
  title: 'M$id',
  chapters: Fragment$MangaDto$chapters(totalCount: 0),
  genre: const [],
  initialized: true,
  meta: const [],
  sourceId: '1',
  status: status,
  categories: Fragment$MangaDto$categories(nodes: const []),
  trackRecords: Fragment$MangaDto$trackRecords(nodes: const []),
  updateStrategy: Enum$UpdateStrategy.ALWAYS_UPDATE,
  url: '/manga/$id',
  user: Fragment$MangaDto$user(
    bookmarkCount: 0,
    downloadCount: 0,
    inLibrary: true,
    inLibraryAt: '0',
    unreadCount: 0,
  ),
);

void main() {
  // Sources say: 1 ongoing, 2 ongoing, 3 publishing finished, 4 ongoing.
  final library = [
    _manga(1, Enum$MangaStatus.ONGOING),
    _manga(2, Enum$MangaStatus.ONGOING),
    _manga(3, Enum$MangaStatus.PUBLISHING_FINISHED),
    _manga(4, Enum$MangaStatus.ONGOING),
  ];
  // MangaUpdates says: 1 is on hiatus, 2 was axed, 3 isn't on MangaUpdates
  // (source status folded), 4 is ongoing.
  const statuses = {1: 'ON_HIATUS', 2: 'CANCELLED', 4: 'ONGOING'};

  List<int> run({
    Map<String, bool?> statusFilters = const {},
    bool? completed,
    String? query,
  }) => applyLibraryFilterSort(
    library,
    query: query,
    statuses: statuses,
    statusFilters: statusFilters,
    mangaFilterUnread: null,
    mangaFilterDownloaded: null,
    mangaFilterCompleted: completed,
    mangaFilterStarted: null,
    mangaFilterBookmarked: null,
    mangaFilterOffline: null,
    offlineMangaIds: const {},
    mangaFilterLewd: null,
    mangaFilterMinRating: 0,
    filterCategories: false,
    filterCategoriesInclude: const {},
    filterCategoriesExclude: const {},
    filterTags: false,
    filterTagsInclude: const {},
    filterTagsExclude: const {},
    sortedBy: MangaSort.alphabetical,
    sortedDirection: true,
  ).map((m) => m.id).toList();

  test('status filters use MangaUpdates, not the source', () {
    expect(run(statusFilters: {'ON_HIATUS': true}), [1]);
    expect(run(statusFilters: {'CANCELLED': true}), [2]);
    expect(run(statusFilters: {'ONGOING': true}), [4]);
    expect(run(statusFilters: {'CANCELLED': false}), [1, 3, 4]);
  });

  test('a series not on MangaUpdates uses its source status, folded', () {
    expect(run(statusFilters: {'COMPLETED': true}), [3]);
    // A filter saved under the old name still works.
    expect(run(statusFilters: {'PUBLISHING_FINISHED': true}), [3]);
  });

  test('the Completed filter and status: search agree', () {
    expect(run(completed: true), [3]);
    expect(run(completed: false), [1, 2, 4]);
    expect(run(query: 'status:hiatus'), [1]);
    expect(run(query: 'status:axed'), [2]);
  });
}
