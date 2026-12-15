import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tsumiru/src/features/settings/data/dropbox/dropbox_backup.dart';
import 'package:tsumiru/src/features/settings/data/dropbox/dropbox_client.dart';

class _MemoryVault implements DropboxVault {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json'},
);

void main() {
  test('PKCE challenge matches RFC 7636', () {
    expect(
      pkceChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });

  test('connecting uses PKCE and the pasted code, with no secret', () async {
    final vault = _MemoryVault();
    late Map<String, String> tokenRequest;
    final dropbox = DropboxClient(
      vault: vault,
      client: MockClient((request) async {
        if (request.url.path == '/oauth2/token') {
          tokenRequest = request.bodyFields;
          return _json({
            'access_token': 'access-1',
            'expires_in': 14400,
            'refresh_token': 'refresh-1',
          });
        }
        if (request.url.path == '/2/users/get_current_account') {
          expect(request.headers['Authorization'], 'Bearer access-1');
          return _json({'email': 'reader@example.com'});
        }
        return http.Response('', 404);
      }),
    );
    await dropbox.saveAppKey('abc123def456ghi');

    final pending = await dropbox.startSignIn();
    final params = pending.url.queryParameters;
    expect(pending.url.host, 'www.dropbox.com');
    expect(params['client_id'], 'abc123def456ghi');
    expect(params['code_challenge_method'], 'S256');
    expect(params['token_access_type'], 'offline');
    expect(params.containsKey('redirect_uri'), isFalse);

    final account = await dropbox.finishSignIn(pending, '  pasted-code ');
    expect(account, 'reader@example.com');
    expect(tokenRequest['code'], 'pasted-code');
    expect(tokenRequest['code_verifier'], isNotEmpty);
    expect(tokenRequest.containsKey('client_secret'), isFalse);
    expect(await dropbox.connectedAccount(), 'reader@example.com');
  });

  group('connected', () {
    late _MemoryVault vault;
    setUp(() {
      vault = _MemoryVault()
        ..values.addAll({
          'dropbox.appKey': 'abc123def456ghi',
          'dropbox.refreshToken': 'refresh-1',
          'dropbox.account': 'reader@example.com',
        });
    });

    http.Response token() =>
        _json({'access_token': 'access-2', 'expires_in': 14400});

    test('upload names the file in the app folder', () async {
      late Map<String, dynamic> arg;
      late List<int> sent;
      final dropbox = DropboxClient(
        vault: vault,
        client: MockClient((request) async {
          if (request.url.path == '/oauth2/token') return token();
          expect(request.url.host, 'content.dropboxapi.com');
          arg = jsonDecode(request.headers['Dropbox-API-Arg']!);
          sent = request.bodyBytes;
          return _json({
            'name': 'tsumiru_2026-11-25_09-00.tachibk',
            'path_display': '/tsumiru_2026-11-25_09-00.tachibk',
            'size': 3,
          });
        }),
      );
      final file = await dropbox.upload(
        Uint8List.fromList([1, 2, 3]),
        'tsumiru_2026-11-25_09-00.tachibk',
      );
      expect(arg['path'], '/tsumiru_2026-11-25_09-00.tachibk');
      expect(arg['mode'], 'add');
      expect(sent, [1, 2, 3]);
      expect(file.path, '/tsumiru_2026-11-25_09-00.tachibk');
    });

    test('list follows pages, keeps only backups, newest first; prune '
        'deletes the oldest', () async {
      final deleted = <String>[];
      Map<String, Object> entry(String name, String day) => {
        '.tag': 'file',
        'name': name,
        'path_display': '/$name',
        'server_modified': '2026-11-${day}T09:00:00Z',
      };
      final dropbox = DropboxClient(
        vault: vault,
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/oauth2/token':
              return token();
            case '/2/files/list_folder':
              return _json({
                'entries': [
                  entry('a.tachibk', '20'),
                  entry('notes.txt', '25'),
                  {'.tag': 'folder', 'name': 'x', 'path_display': '/x'},
                ],
                'has_more': true,
                'cursor': 'c1',
              });
            case '/2/files/list_folder/continue':
              expect(jsonDecode(request.body)['cursor'], 'c1');
              return _json({
                'entries': [entry('c.tachibk', '24'), entry('b.tachibk', '22')],
                'has_more': false,
              });
            case '/2/files/delete_v2':
              deleted.add(jsonDecode(request.body)['path'] as String);
              return _json({});
          }
          return http.Response('', 404);
        }),
      );

      final files = await dropbox.list();
      expect(files.map((f) => f.name), ['c.tachibk', 'b.tachibk', 'a.tachibk']);
      expect(await dropbox.prune(2), 1);
      expect(deleted, ['/a.tachibk']);
    });

    test('removed access disconnects with a clear message', () async {
      final dropbox = DropboxClient(
        vault: vault,
        client: MockClient(
          (request) async => _json({'error': 'invalid_grant'}, 400),
        ),
      );
      await expectLater(
        dropbox.list(),
        throwsA(
          isA<DropboxException>().having(
            (e) => e.message,
            'message',
            contains('connect again'),
          ),
        ),
      );
      expect(await dropbox.connectedAccount(), isNull);
    });

    test('a missing permission explains which boxes to tick', () async {
      final dropbox = DropboxClient(
        vault: vault,
        client: MockClient((request) async {
          if (request.url.path == '/oauth2/token') return token();
          return _json({
            'error_summary': 'missing_scope/files.content.write',
          }, 401);
        }),
      );
      await expectLater(
        dropbox.upload(Uint8List(1), 'x.tachibk'),
        throwsA(
          isA<DropboxException>().having(
            (e) => e.message,
            'message',
            contains('files.content.write'),
          ),
        ),
      );
    });
  });

  test('automatic backups run once per interval, retrying failures hourly', () {
    final now = DateTime(2026, 11, 25, 12);
    int ago(Duration d) => now.subtract(d).millisecondsSinceEpoch;
    bool due(int days, Duration sinceSuccess, Duration sinceAttempt) =>
        dropboxBackupDue(
          intervalDays: days,
          lastSuccessMs: ago(sinceSuccess),
          lastAttemptMs: ago(sinceAttempt),
          now: now,
        );

    expect(due(0, const Duration(days: 99), const Duration(days: 99)), isFalse);
    expect(
      due(1, const Duration(hours: 23), const Duration(hours: 23)),
      isFalse,
    );
    expect(
      due(1, const Duration(hours: 25), const Duration(hours: 25)),
      isTrue,
    );
    expect(
      due(3, const Duration(days: 4), const Duration(minutes: 20)),
      isFalse,
    );
    expect(due(30, const Duration(days: 31), const Duration(days: 31)), isTrue);
    expect(
      dropboxBackupName(DateTime(2026, 1, 2, 3, 4)),
      'tsumiru_2026-01-02_03-04.tachibk',
    );
  });
}
