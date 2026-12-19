// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';

/// Where the app key and tokens live; secure storage in the app.
abstract class DropboxVault {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class SecureDropboxVault implements DropboxVault {
  const SecureDropboxVault(this.storage);
  final FlutterSecureStorage storage;

  @override
  Future<String?> read(String key) => storage.read(key: key);

  @override
  Future<void> write(String key, String? value) => value == null
      ? storage.delete(key: key)
      : storage.write(key: key, value: value);
}

/// One backup file in the Dropbox app folder.
class DropboxBackupFile {
  const DropboxBackupFile({
    required this.path,
    required this.name,
    this.size,
    this.modified,
  });

  /// Path inside the app folder, e.g. "/tsumiru_2026-11-25_09-00.tachibk".
  final String path;
  final String name;
  final int? size;
  final DateTime? modified;

  factory DropboxBackupFile.fromJson(Map<String, dynamic> json) =>
      DropboxBackupFile(
        path:
            (json['path_display'] ?? json['path_lower'] ?? '/${json['name']}')
                as String,
        name: json['name'] as String? ?? '',
        size: (json['size'] as num?)?.toInt(),
        modified: DateTime.tryParse('${json['server_modified']}')?.toLocal(),
      );
}

class DropboxException implements Exception {
  const DropboxException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A sign-in started in the browser, finished with the code Dropbox shows.
class DropboxPendingSignIn {
  DropboxPendingSignIn._(this.url, this._verifier);

  /// Where to approve Tsumiru; Dropbox then shows a code to paste back.
  final Uri url;
  final String _verifier;
}

/// Dropbox access for backups: OAuth 2 with PKCE (only the app key, no secret)
/// using Dropbox's no-redirect flow, where the user pastes the code Dropbox
/// shows. Works the same on Windows and Android. With an "App folder" app it
/// only sees its own `/Apps/app-name` folder.
class DropboxClient {
  DropboxClient({
    required this.vault,
    http.Client? client,
    DateTime Function()? clock,
  }) : _http = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  final DropboxVault vault;
  final http.Client _http;
  final DateTime Function() _clock;

  static const _api = 'https://api.dropboxapi.com';
  static const _content = 'https://content.dropboxapi.com';

  static const _kAppKey = 'dropbox.appKey';
  static const _kRefresh = 'dropbox.refreshToken';
  static const _kAccount = 'dropbox.account';

  String? _accessToken;
  DateTime? _accessExpiry;

  Future<String?> appKey() => vault.read(_kAppKey);

  Future<bool> isConfigured() async =>
      (await vault.read(_kAppKey))?.isNotEmpty == true;

  Future<void> saveAppKey(String appKey) async {
    final changed = appKey.trim() != await vault.read(_kAppKey);
    await vault.write(_kAppKey, appKey.trim());
    // Tokens belong to an app; a different app needs a new sign-in.
    if (changed) await _forget();
  }

  /// The connected account's email (or name); null when not connected.
  Future<String?> connectedAccount() async {
    if (await vault.read(_kRefresh) == null) return null;
    return await vault.read(_kAccount) ?? '';
  }

  /// Step 1: the page where the user approves Tsumiru.
  Future<DropboxPendingSignIn> startSignIn() async {
    final appKey = await vault.read(_kAppKey);
    if (appKey == null || appKey.isEmpty) {
      throw const DropboxException('Add your Dropbox app key first.');
    }
    final verifier = _randomToken(64);
    return DropboxPendingSignIn._(
      Uri.https('www.dropbox.com', '/oauth2/authorize', {
        'client_id': appKey,
        'response_type': 'code',
        'code_challenge': pkceChallenge(verifier),
        'code_challenge_method': 'S256',
        'token_access_type': 'offline',
      }),
      verifier,
    );
  }

  /// Step 2: exchanges the pasted code; returns the account shown to the user.
  Future<String> finishSignIn(DropboxPendingSignIn pending, String code) async {
    final appKey = await vault.read(_kAppKey) ?? '';
    final token = await _postToken({
      'code': code.trim(),
      'grant_type': 'authorization_code',
      'client_id': appKey,
      'code_verifier': pending._verifier,
    });
    final refresh = token['refresh_token'] as String?;
    if (refresh == null) {
      throw const DropboxException(
        'Dropbox sent no refresh token; connect again.',
      );
    }
    await vault.write(_kRefresh, refresh);
    _remember(token);
    var account = '';
    try {
      final me = await _rpc('/2/users/get_current_account', null);
      account =
          (me['email'] as String?) ??
          ((me['name'] as Map?)?['display_name'] as String?) ??
          '';
    } catch (_) {
      // Without account_info.read the backups still work; the name is cosmetic.
    }
    await vault.write(_kAccount, account);
    return account;
  }

  Future<void> signOut() async {
    try {
      if (await vault.read(_kRefresh) != null) {
        await _rpc('/2/auth/token/revoke', null);
      }
    } catch (_) {
      // Forgetting the token locally is what matters.
    }
    await _forget();
  }

  Future<void> _forget() async {
    _accessToken = null;
    _accessExpiry = null;
    await vault.write(_kRefresh, null);
    await vault.write(_kAccount, null);
  }

  Future<Map<String, dynamic>> _postToken(Map<String, String> body) async {
    final response = await _http
        .post(Uri.parse('$_api/oauth2/token'), body: body)
        .timeout(const Duration(seconds: 30));
    final json = _json(response);
    if (response.statusCode != 200) {
      throw DropboxException(
        'Dropbox refused the sign-in: '
        '${json['error_description'] ?? json['error'] ?? response.statusCode}',
      );
    }
    return json;
  }

  void _remember(Map<String, dynamic> token) {
    _accessToken = token['access_token'] as String?;
    final seconds = (token['expires_in'] as num?)?.toInt() ?? 14400;
    _accessExpiry = _clock().add(Duration(seconds: seconds - 60));
  }

  Future<String> _token() async {
    final current = _accessToken;
    final expiry = _accessExpiry;
    if (current != null && expiry != null && _clock().isBefore(expiry)) {
      return current;
    }
    final refresh = await vault.read(_kRefresh);
    if (refresh == null) {
      throw const DropboxException('Not connected to Dropbox.');
    }
    final response = await _http
        .post(
          Uri.parse('$_api/oauth2/token'),
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': refresh,
            'client_id': await vault.read(_kAppKey) ?? '',
          },
        )
        .timeout(const Duration(seconds: 30));
    final json = _json(response);
    if (response.statusCode != 200) {
      if (json['error'] == 'invalid_grant') {
        await _forget();
        throw const DropboxException(
          'Dropbox access was removed or expired; connect again.',
        );
      }
      throw DropboxException(
        'Dropbox token refresh failed: ${json['error'] ?? response.statusCode}',
      );
    }
    _remember(json);
    return _accessToken!;
  }

  /// Sends an authorized request, refreshing the access token once on 401.
  Future<http.Response> _send(
    Future<http.Response> Function(String bearer) request,
  ) async {
    var response = await request('Bearer ${await _token()}');
    if (response.statusCode == 401) {
      _accessToken = null;
      response = await request('Bearer ${await _token()}');
    }
    return response;
  }

  Future<Map<String, dynamic>> _rpc(
    String endpoint,
    Map<String, Object?>? args, {
    String action = 'reach Dropbox',
  }) async {
    final response = await _send(
      (bearer) => _http
          .post(
            Uri.parse('$_api$endpoint'),
            headers: {
              'Authorization': bearer,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(args),
          )
          .timeout(const Duration(seconds: 60)),
    );
    _check(response, action);
    return _json(response);
  }

  Future<DropboxBackupFile> upload(Uint8List bytes, String name) async {
    final response = await _send(
      (bearer) => _http
          .post(
            Uri.parse('$_content/2/files/upload'),
            headers: {
              'Authorization': bearer,
              'Content-Type': 'application/octet-stream',
              'Dropbox-API-Arg': _headerArg({
                'path': '/$name',
                'mode': 'add',
                'autorename': true,
                'mute': true,
              }),
            },
            body: bytes,
          )
          .timeout(const Duration(minutes: 5)),
    );
    _check(response, 'upload the backup');
    return DropboxBackupFile.fromJson(_json(response));
  }

  /// Backups in the app folder, newest first.
  Future<List<DropboxBackupFile>> list() async {
    final entries = <Map<String, dynamic>>[];
    var page = await _rpc('/2/files/list_folder', {
      'path': '',
      'limit': 2000,
    }, action: 'list backups');
    while (true) {
      entries.addAll(
        ((page['entries'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>(),
      );
      if (page['has_more'] != true) break;
      page = await _rpc('/2/files/list_folder/continue', {
        'cursor': page['cursor'],
      }, action: 'list backups');
    }
    final files = [
      for (final entry in entries)
        if (entry['.tag'] == 'file' &&
            (entry['name'] as String? ?? '').endsWith('.tachibk'))
          DropboxBackupFile.fromJson(entry),
    ];
    files.sort((a, b) {
      final at = a.modified, bt = b.modified;
      if (at != null && bt != null) return bt.compareTo(at);
      return b.name.compareTo(a.name);
    });
    return files;
  }

  Future<Uint8List> download(String path) async {
    final response = await _send(
      (bearer) => _http
          .post(
            Uri.parse('$_content/2/files/download'),
            headers: {
              'Authorization': bearer,
              'Dropbox-API-Arg': _headerArg({'path': path}),
            },
          )
          .timeout(const Duration(minutes: 5)),
    );
    _check(response, 'download the backup');
    return response.bodyBytes;
  }

  Future<void> delete(String path) async {
    await _rpc('/2/files/delete_v2', {
      'path': path,
    }, action: 'delete an old backup');
  }

  /// Deletes all but the newest [keep] backups; returns how many went.
  Future<int> prune(int keep) async {
    final old = (await list()).skip(keep.clamp(1, 1000)).toList();
    for (final file in old) {
      await delete(file.path);
    }
    return old.length;
  }

  void _check(http.Response response, String action) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    final json = _json(response);
    final summary =
        json['error_summary'] ??
        (json['error'] is String ? json['error'] : null) ??
        (response.body.isNotEmpty && response.body.length < 300
            ? response.body
            : null);
    final hint = '$summary'.contains('missing_scope')
        ? ' Tick files.content.write, files.content.read and '
              'files.metadata.read in your Dropbox app\'s Permissions, then '
              'connect again.'
        : '';
    throw DropboxException(
      "Couldn't $action on Dropbox: ${summary ?? 'HTTP ${response.statusCode}'}$hint",
    );
  }

  static Map<String, dynamic> _json(http.Response response) {
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      return value is Map<String, dynamic> ? value : const {};
    } catch (_) {
      return const {};
    }
  }
}

/// Dropbox-API-Arg must be ASCII; escape anything else as \uXXXX.
String _headerArg(Map<String, Object?> args) =>
    jsonEncode(args).replaceAllMapped(
      RegExp(r'[^\x20-\x7E]'),
      (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
    );

final _random = Random.secure();
const _tokenChars =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

String _randomToken(int length) => String.fromCharCodes([
  for (var i = 0; i < length; i++)
    _tokenChars.codeUnitAt(_random.nextInt(_tokenChars.length)),
]);

/// RFC 7636 S256 challenge for [verifier].
String pkceChallenge(String verifier) => base64Url
    .encode(SHA256Digest().process(Uint8List.fromList(ascii.encode(verifier))))
    .replaceAll('=', '');
