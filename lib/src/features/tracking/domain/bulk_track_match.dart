// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

/// How sure a bulk-track match is.
enum BulkMatchKind {
  /// Found through another tracker's id (AniList/MAL), so it is the same series.
  byId,

  /// The result's title is the library title, ignoring case and punctuation.
  exact,

  /// No exact title; the tracker's top result, for the reader to check.
  guess,
}

/// Lower-cased letters and digits only, so "Kaguya-sama: Love Is War" and
/// "kaguya sama love is war" compare equal.
String normalizeTrackTitle(String title) => title
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// Picks the result a library title should be tracked as: a result found by
/// id first, then the first exact title, then the tracker's top result.
/// Null when there are no results.
({int index, BulkMatchKind kind})? pickBulkTrackMatch(
  String libraryTitle,
  List<({String title, bool byId})> results,
) {
  if (results.isEmpty) return null;
  final byId = results.indexWhere((r) => r.byId);
  if (byId >= 0) return (index: byId, kind: BulkMatchKind.byId);
  final wanted = normalizeTrackTitle(libraryTitle);
  if (wanted.isNotEmpty) {
    final exact = results.indexWhere(
      (r) => normalizeTrackTitle(r.title) == wanted,
    );
    if (exact >= 0) return (index: exact, kind: BulkMatchKind.exact);
  }
  return (index: 0, kind: BulkMatchKind.guess);
}
