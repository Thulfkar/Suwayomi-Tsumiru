// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/panelfall_models.dart';

const kPanelfallBaseUrl = 'https://panelfall.com/api/v1';

/// An error answer from Panelfall: `{"error": {"code", "message"}}`.
class PanelfallException implements Exception {
  const PanelfallException(this.statusCode, {this.code, this.message});

  final int statusCode;
  final String? code;
  final String? message;

  /// No key, a wrong key or a revoked key.
  bool get isUnauthorized => statusCode == 401;

  /// The key's account has no Panelfall+.
  bool get needsPlus => statusCode == 403;

  bool get isRateLimited => statusCode == 429;

  bool get isNotFound => statusCode == 404;

  @override
  String toString() => (message?.isNotEmpty ?? false)
      ? 'Panelfall: $message'
      : 'Panelfall returned HTTP $statusCode';
}

/// Talks to the Panelfall reader API with one reader's key.
///
/// Every call sends the key as a bearer token. Keys are never logged.
class PanelfallApi {
  PanelfallApi({
    required this.client,
    required String apiKey,
    this.baseUrl = kPanelfallBaseUrl,
  }) : _apiKey = apiKey.trim();

  final http.Client client;
  final String baseUrl;
  final String _apiKey;

  /// Panelfall's CORS policy is unknown, so the web build leaves it out.
  static bool get isSupported => !kIsWeb;

  static const _timeout = Duration(seconds: 20);

  Map<String, String> get _headers => {
    'Authorization': 'Bearer $_apiKey',
    'Accept': 'application/json',
  };

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Future<Object?> _send(Future<http.Response> request) async {
    final response = await request.timeout(_timeout);
    final body = response.bodyBytes.isEmpty
        ? null
        : _tryDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    final error = body is Map ? body['error'] : null;
    throw PanelfallException(
      response.statusCode,
      code: error is Map ? error['code']?.toString() : null,
      message: error is Map ? error['message']?.toString() : null,
    );
  }

  static Object? _tryDecode(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  /// Who the key belongs to.
  Future<PanelfallUser> me() async {
    final body = await _send(client.get(_uri('/me'), headers: _headers));
    return PanelfallUser.fromJson(_unwrap(body, const ['user', 'me', 'data']));
  }

  /// Catalog search by title, at most 25 results.
  Future<List<PanelfallSeries>> search(String query) async {
    final body = await _send(
      client.get(_uri('/series', {'q': query}), headers: _headers),
    );
    final list = body is List
        ? body
        : body is Map
        ? (body['series'] ?? body['results'] ?? body['data'] ?? body['items'])
        : null;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => PanelfallSeries.fromJson(m.cast<String, Object?>()))
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  /// One series by Panelfall id or number, `anilist:ID`, `mal:ID` or slug.
  /// Null when Panelfall has no such series.
  Future<PanelfallSeries?> series(String ref) async {
    try {
      final body = await _send(
        client.get(_uri('/series/${Uri.encodeComponent(ref)}'), headers: _headers),
      );
      final series = PanelfallSeries.fromJson(
        _unwrap(body, const ['series', 'data']),
      );
      return series.id.isEmpty ? null : series;
    } on PanelfallException catch (e) {
      if (e.isNotFound) return null;
      rethrow;
    }
  }

  /// The reader's entry for a series; null when it is not in their library.
  Future<PanelfallEntry?> entry(String seriesId) async {
    try {
      final body = await _send(
        client.get(
          _uri('/library/${Uri.encodeComponent(seriesId)}'),
          headers: _headers,
        ),
      );
      return PanelfallEntry.fromJson(_unwrap(body, const ['entry', 'data']));
    } on PanelfallException catch (e) {
      if (e.isNotFound) return null;
      rethrow;
    }
  }

  /// Adds or updates an entry; only the given fields change.
  Future<PanelfallUpdateResult> updateEntry(
    String seriesId, {
    PanelfallShelf? shelf,
    int? chapter,
    int? score,
  }) async {
    final payload = <String, Object?>{
      if (shelf != null) 'shelf': shelf.apiValue,
      'chapter': ?chapter,
      'score': ?score,
    };
    final body = await _send(
      client.patch(
        _uri('/library/${Uri.encodeComponent(seriesId)}'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );
    final warning = body is Map ? body['warning'] : null;
    return PanelfallUpdateResult(
      entry: PanelfallEntry.fromJson(_unwrap(body, const ['entry', 'data'])),
      warning: warning is String && warning.isNotEmpty ? warning : null,
    );
  }

  /// Takes a series out of the reader's library.
  Future<void> deleteEntry(String seriesId) async {
    try {
      await _send(
        client.delete(
          _uri('/library/${Uri.encodeComponent(seriesId)}'),
          headers: _headers,
        ),
      );
    } on PanelfallException catch (e) {
      // Already gone is what the caller wanted.
      if (!e.isNotFound) rethrow;
    }
  }

  /// Answers may wrap their object in a key; unwrap the first one present.
  static Map<String, Object?> _unwrap(Object? body, List<String> keys) {
    if (body is! Map) return const {};
    for (final key in keys) {
      final inner = body[key];
      if (inner is Map) return inner.cast<String, Object?>();
    }
    return body.cast<String, Object?>();
  }
}
