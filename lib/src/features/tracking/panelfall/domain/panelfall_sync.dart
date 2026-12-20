// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'panelfall_models.dart';

/// The highest whole chapter among [readChapterNumbers]; null when none is
/// numbered. Panelfall counts whole chapters, so 12.5 counts as 12.
int? highestReadChapter(Iterable<double> readChapterNumbers) {
  int? best;
  for (final number in readChapterNumbers) {
    if (!number.isFinite || number < 1) continue;
    final whole = number.floor();
    if (best == null || whole > best) best = whole;
  }
  return best;
}

typedef PanelfallProgressUpdate = ({int chapter, PanelfallShelf? shelf});

/// What to send Panelfall after reading up to [readChapter]; null when the
/// entry already holds that much, so progress never moves backwards.
///
/// A series that was not started yet (no entry, no shelf, or Want to read)
/// moves to Reading. Completed, Dropped and Marinating shelves are left alone.
PanelfallProgressUpdate? progressUpdateFor({
  required int readChapter,
  required PanelfallEntry? current,
}) {
  if (readChapter < 1) return null;
  final had = current?.chapter ?? 0;
  if (had >= readChapter) return null;
  final shelf = current?.shelf;
  final moveToReading = shelf == null || shelf == PanelfallShelf.plan;
  return (
    chapter: readChapter,
    shelf: moveToReading ? PanelfallShelf.reading : null,
  );
}

/// Series refs to try before a title search, from the manga's other trackers:
/// `anilist:ID` and `mal:ID`, which Panelfall resolves directly.
List<String> panelfallRefsFromTrackers(
  Iterable<({String trackerName, String remoteId})> records,
) {
  final refs = <String>[];
  for (final record in records) {
    final id = record.remoteId.trim();
    if (id.isEmpty || int.tryParse(id) == null || id == '0') continue;
    final name = record.trackerName.toLowerCase().replaceAll(' ', '');
    final prefix = switch (name) {
      'anilist' => 'anilist',
      'myanimelist' || 'mal' => 'mal',
      _ => null,
    };
    if (prefix != null) refs.add('$prefix:$id');
  }
  return refs;
}
