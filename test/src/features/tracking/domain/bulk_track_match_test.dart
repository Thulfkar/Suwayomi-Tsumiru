// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumiru/src/features/tracking/domain/bulk_track_match.dart';

void main() {
  group('normalizeTrackTitle', () {
    test('ignores case and punctuation', () {
      expect(
        normalizeTrackTitle('Kaguya-sama: Love Is War!'),
        normalizeTrackTitle('kaguya sama   love is war'),
      );
    });

    test('keeps non-Latin letters', () {
      expect(normalizeTrackTitle('ワンパンマン'), 'ワンパンマン');
    });
  });

  group('pickBulkTrackMatch', () {
    test('null without results', () {
      expect(pickBulkTrackMatch('Berserk', const []), isNull);
    });

    test('prefers a result found by id', () {
      final match = pickBulkTrackMatch('Berserk', const [
        (title: 'Berserk', byId: false),
        (title: 'Berserk (Deluxe)', byId: true),
      ]);
      expect(match, (index: 1, kind: BulkMatchKind.byId));
    });

    test('then the first exact title', () {
      final match = pickBulkTrackMatch('One Piece', const [
        (title: 'One Piece Party', byId: false),
        (title: 'ONE PIECE', byId: false),
      ]);
      expect(match, (index: 1, kind: BulkMatchKind.exact));
    });

    test('falls back to the top result as a guess', () {
      final match = pickBulkTrackMatch('Some Webtoon', const [
        (title: 'Another Title', byId: false),
        (title: 'Third', byId: false),
      ]);
      expect(match, (index: 0, kind: BulkMatchKind.guess));
    });
  });
}
