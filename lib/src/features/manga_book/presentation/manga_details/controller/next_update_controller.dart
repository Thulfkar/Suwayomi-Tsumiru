// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../data/mangaupdates/mangaupdates_repository.dart';
import '../../../domain/mangaupdates/mangaupdates_model.dart';
import '../../../domain/next_update/next_update_predictor.dart';
import 'manga_details_controller.dart';

part 'next_update_controller.g.dart';

/// Null when there's nothing to predict from, or MangaUpdates says no release is coming.
@riverpod
NextUpdatePrediction? mangaNextUpdate(Ref ref, {required int mangaId}) {
  final info = ref.watch(mangaUpdatesInfoProvider(mangaId: mangaId)).value;
  final chapters = ref.watch(mangaChapterListProvider(mangaId: mangaId)).value;
  return predictWithMangaUpdates(
    info: info,
    chapters: [
      if (chapters != null)
        for (final c in chapters)
          (
            uploadMs: int.tryParse(c.uploadDate) ?? 0,
            fetchMs: int.tryParse(c.fetchedAt) ?? 0,
          ),
    ],
  );
}
