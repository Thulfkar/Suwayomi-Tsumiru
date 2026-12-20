// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../auth/data/secure_credentials_provider.dart';
import '../../../manga_book/data/manga_book/manga_book_repository.dart';
import '../domain/panelfall_models.dart';
import '../domain/panelfall_sync.dart';
import 'panelfall_api.dart';

part 'panelfall_repository.g.dart';

/// Manga meta key holding the linked Panelfall series as JSON.
const kPanelfallLinkMetaKey = 'tsumiru_panelfall';

/// Secure-storage key for this device's Panelfall API key.
const kPanelfallApiKeyStorageKey = 'tsumiru.panelfall.apiKey';

/// Links server manga to Panelfall series and pushes reading progress.
class PanelfallRepository {
  const PanelfallRepository({required this.client, required this.mangaBook});

  final http.Client client;
  final MangaBookRepository mangaBook;

  PanelfallApi api(String apiKey) =>
      PanelfallApi(client: client, apiKey: apiKey);

  Future<PanelfallLink?> link(int mangaId) async {
    final manga = await mangaBook.getManga(mangaId: mangaId);
    final raw = manga?.meta
        .where((m) => m.key == kPanelfallLinkMetaKey)
        .map((m) => m.value)
        .firstOrNull;
    return PanelfallLink.decode(raw);
  }

  Future<void> saveLink(int mangaId, PanelfallLink link) =>
      mangaBook.patchMangaMeta(
        mangaId: mangaId,
        key: kPanelfallLinkMetaKey,
        value: link.encode(),
      );

  Future<void> removeLink(int mangaId) =>
      mangaBook.deleteMangaMeta(mangaId: mangaId, key: kPanelfallLinkMetaKey);

  /// Series found by [refs] (`anilist:ID`, `mal:ID`) first, then by title.
  Future<List<PanelfallSearchResult>> findSeries({
    required String apiKey,
    required String query,
    Iterable<String> refs = const [],
  }) async {
    final panelfall = api(apiKey);
    final found = <PanelfallSearchResult>[];
    bool isNew(PanelfallSeries series) =>
        found.every((r) => r.series.id != series.id);
    for (final r in refs.where((r) => r.isNotEmpty)) {
      final series = await panelfall.series(r);
      if (series != null && isNew(series)) {
        found.add(PanelfallSearchResult(series, matchedById: true));
      }
    }
    if (query.trim().isNotEmpty) {
      for (final series in await panelfall.search(query.trim())) {
        if (isNew(series)) found.add(PanelfallSearchResult(series));
      }
    }
    return found;
  }

  /// Links [mangaId] to [series]. A series new to the reader's library starts
  /// on Want to read, then catches up on chapters already read here (which
  /// moves it to Reading). Returns Panelfall's warning, if any.
  Future<String?> linkSeries({
    required String apiKey,
    required int mangaId,
    required PanelfallSeries series,
  }) async {
    await saveLink(
      mangaId,
      PanelfallLink(seriesId: series.id, title: series.title, url: series.url),
    );
    final panelfall = api(apiKey);
    if (await panelfall.entry(series.id) == null) {
      await panelfall.updateEntry(series.id, shelf: PanelfallShelf.plan);
    }
    return syncProgress(apiKey: apiKey, mangaId: mangaId);
  }

  /// Sends the highest read chapter of [mangaId] to Panelfall when the manga
  /// is linked and Panelfall holds less. Returns Panelfall's warning, if any.
  Future<String?> syncProgress({
    required String apiKey,
    required int mangaId,
  }) async {
    final linked = await link(mangaId);
    if (linked == null) return null;
    final chapters = await mangaBook.getStoredChapterList(mangaId) ?? const [];
    final read = highestReadChapter(
      chapters.where((c) => c.user.isRead).map((c) => c.chapterNumber),
    );
    if (read == null) return null;
    final panelfall = api(apiKey);
    final update = progressUpdateFor(
      readChapter: read,
      current: await panelfall.entry(linked.seriesId),
    );
    if (update == null) return null;
    final result = await panelfall.updateEntry(
      linked.seriesId,
      chapter: update.chapter,
      shelf: update.shelf,
    );
    return result.warning;
  }
}

@Riverpod(keepAlive: true)
http.Client panelfallHttpClient(Ref ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
}

@Riverpod(keepAlive: true)
PanelfallRepository panelfallRepository(Ref ref) => PanelfallRepository(
  client: ref.watch(panelfallHttpClientProvider),
  mangaBook: ref.watch(mangaBookRepositoryProvider),
);

/// This device's Panelfall API key; null until the reader enters one.
/// The key lives only in secure storage, never in code, prefs or the server.
@Riverpod(keepAlive: true)
class PanelfallApiKey extends _$PanelfallApiKey {
  FlutterSecureStorage get _storage => ref.read(secureStorageProvider);

  @override
  Future<String?> build() async {
    if (!PanelfallApi.isSupported) return null;
    final key = await readSecureOrAbsent(_storage, kPanelfallApiKeyStorageKey);
    return (key == null || key.trim().isEmpty) ? null : key.trim();
  }

  /// Checks [apiKey] with Panelfall, then saves it. Throws when Panelfall
  /// refuses it, leaving the saved key as it was.
  Future<PanelfallUser> logIn(String apiKey) async {
    final key = apiKey.trim();
    final user = await ref.read(panelfallRepositoryProvider).api(key).me();
    await writeSecure(_storage, kPanelfallApiKeyStorageKey, key);
    state = AsyncData(key);
    return user;
  }

  Future<void> logOut() async {
    await writeSecure(_storage, kPanelfallApiKeyStorageKey, null);
    state = const AsyncData(null);
  }
}

/// Who the saved key belongs to; null when there is no key.
@riverpod
Future<PanelfallUser?> panelfallAccount(Ref ref) async {
  final key = await ref.watch(panelfallApiKeyProvider.future);
  if (key == null) return null;
  return ref.read(panelfallRepositoryProvider).api(key).me();
}

@riverpod
Future<PanelfallLink?> panelfallLink(Ref ref, {required int mangaId}) =>
    ref.read(panelfallRepositoryProvider).link(mangaId);

/// The reader's Panelfall entry for a linked manga; null when unlinked,
/// logged out or not in their library.
@riverpod
Future<PanelfallEntry?> panelfallEntry(Ref ref, {required int mangaId}) async {
  final key = await ref.watch(panelfallApiKeyProvider.future);
  final link = await ref.watch(panelfallLinkProvider(mangaId: mangaId).future);
  if (key == null || link == null) return null;
  return ref.read(panelfallRepositoryProvider).api(key).entry(link.seriesId);
}

/// Series found by the manga's AniList/MAL ids first, then by title.
/// [refs] is comma-separated so the family key compares by value.
@riverpod
Future<List<PanelfallSearchResult>> panelfallSearch(
  Ref ref, {
  required String query,
  String refs = '',
}) async {
  final key = await ref.watch(panelfallApiKeyProvider.future);
  if (key == null) return const [];
  return ref
      .read(panelfallRepositoryProvider)
      .findSeries(apiKey: key, query: query, refs: refs.split(','));
}
