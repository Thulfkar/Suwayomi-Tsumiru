// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/statistics/domain/library_statistics.dart';
import 'package:tsumiru/src/features/statistics/presentation/library_statistics_provider.dart';
import 'package:tsumiru/src/features/statistics/presentation/statistics_screen.dart';
import 'package:tsumiru/src/global_providers/global_providers.dart';
import 'package:tsumiru/src/l10n/generated/app_localizations.dart';

const stats = LibraryStatistics(
  libraryCount: 42,
  completedCount: 7,
  unreadChapterCount: 318,
  globalUpdateCount: 40,
  startedCount: 30,
  localCount: 2,
  totalChapterCount: 2450,
  readChapterCount: 2132,
  downloadedChapterCount: 611,
  trackedCount: 25,
  trackerMeanScore: 7.84,
  trackersUsedCount: 2,
  personalMeanScore: null,
  scoredCount: 0,
);

void main() {
  testWidgets('shows the Mihon-style sections and values', (tester) async {
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryStatisticsProvider.overrideWith((ref) async => stats),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: StatisticsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final heading in [
      'Overview',
      'Titles',
      'Chapters',
      'Trackers',
      'Your scores',
    ]) {
      expect(find.text(heading), findsOneWidget, reason: heading);
    }
    expect(find.text('42'), findsOneWidget);
    expect(find.text('In library'), findsOneWidget);
    expect(find.text('2450'), findsOneWidget);
    expect(find.text('7.84 ★'), findsOneWidget);
    // No personal scores yet.
    expect(find.text('N/A'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
