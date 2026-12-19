// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../library/presentation/library/controller/library_controller.dart';
import '../../library/presentation/library/controller/library_manga_list.dart';
import '../domain/library_statistics.dart';

part 'library_statistics_provider.g.dart';

/// Statistics over the whole library list the Library screen already loads,
/// so opening the screen costs no extra server query when that list is warm.
@riverpod
Future<LibraryStatistics> libraryStatistics(Ref ref) async {
  final library = await ref.watch(libraryMangaListProvider.future);
  return computeLibraryStatistics(
    library ?? const [],
    trackerScales: ref.watch(libraryTrackerScalesProvider),
  );
}
