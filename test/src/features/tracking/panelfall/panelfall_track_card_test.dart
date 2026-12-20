// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/tracking/panelfall/data/panelfall_repository.dart';
import 'package:tsumiru/src/features/tracking/panelfall/domain/panelfall_models.dart';
import 'package:tsumiru/src/features/tracking/panelfall/presentation/panelfall_track_card.dart';
import 'package:tsumiru/src/global_providers/global_providers.dart';
import 'package:tsumiru/src/l10n/generated/app_localizations.dart';

class _FakeKey extends PanelfallApiKey {
  _FakeKey(this.key);
  final String? key;

  @override
  Future<String?> build() async => key;
}

void main() {
  Future<void> pumpCard(
    WidgetTester tester, {
    required String? apiKey,
    PanelfallLink? link,
    PanelfallEntry? entry,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          panelfallApiKeyProvider.overrideWith(() => _FakeKey(apiKey)),
          panelfallLinkProvider(mangaId: 1).overrideWith((ref) async => link),
          panelfallEntryProvider(mangaId: 1).overrideWith((ref) async => entry),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PanelfallTrackCard(mangaId: 1, mangaTitle: 'Solo Leveling'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('asks for a key when none is saved', (tester) async {
    await pumpCard(tester, apiKey: null);
    expect(find.text('Panelfall'), findsOneWidget);
    expect(find.text('Log in with API key'), findsOneWidget);
    expect(find.text('Add tracking'), findsNothing);
  });

  testWidgets('offers Add tracking once a key is saved', (tester) async {
    await pumpCard(tester, apiKey: 'pf_x');
    expect(find.text('Add tracking'), findsOneWidget);
  });

  testWidgets('shows the linked entry', (tester) async {
    await pumpCard(
      tester,
      apiKey: 'pf_x',
      link: const PanelfallLink(seriesId: 's1', title: 'Solo Leveling'),
      entry: const PanelfallEntry(
        seriesId: 's1',
        shelf: PanelfallShelf.marinating,
        chapter: 112,
        score: 9,
      ),
    );
    expect(find.text('Solo Leveling'), findsOneWidget);
    expect(find.text('Marinating'), findsOneWidget);
    expect(find.text('112'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
  });

  testWidgets('linked but not in the library yet', (tester) async {
    await pumpCard(
      tester,
      apiKey: 'pf_x',
      link: const PanelfallLink(seriesId: 's1', title: 'Solo Leveling'),
    );
    expect(find.text('Not in your Panelfall library yet'), findsOneWidget);
  });
}
