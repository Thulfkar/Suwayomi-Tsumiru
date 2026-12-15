// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../constants/db_keys.dart';
import '../../../../constants/endpoints.dart';
import '../../../../constants/enum.dart';
import '../../../../global_providers/global_providers.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../../widgets/server_image.dart';
import '../../../auth/data/auth_credentials_store.dart';
import '../../../auth/data/custom_headers_store.dart';
import '../../../auth/data/secure_credentials_provider.dart';
import '../../presentation/backup/data/backup_settings_repository.dart';
import '../../presentation/backup/widgets/backup_flags/backup_flags.dart';
import '../../presentation/server/widget/client/server_port_tile/server_port_tile.dart';
import '../../presentation/server/widget/client/server_url_tile/server_url_tile.dart';
import '../../presentation/server/widget/credential_popup/credentials_popup.dart';
import 'dropbox_client.dart';

part 'dropbox_backup.g.dart';

/// Automatic backup choices, in days (0 = off).
const kDropboxBackupIntervals = [0, 1, 3, 7, 30];

@Riverpod(keepAlive: true)
DropboxClient dropboxClient(Ref ref) =>
    DropboxClient(vault: SecureDropboxVault(ref.watch(secureStorageProvider)));

/// Whether the app key is set and which account is connected.
typedef DropboxState = ({bool configured, String? account});

@riverpod
Future<DropboxState> dropboxState(Ref ref) async {
  final client = ref.watch(dropboxClientProvider);
  try {
    return (
      configured: await client.isConfigured(),
      account: await client.connectedAccount(),
    );
  } catch (_) {
    // Secure storage unavailable (tests, locked keyring): show as not set up.
    return (configured: false, account: null);
  }
}

@riverpod
class DropboxBackupIntervalDays extends _$DropboxBackupIntervalDays
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.dropboxBackupIntervalDays);
}

@riverpod
class DropboxBackupKeep extends _$DropboxBackupKeep
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.dropboxBackupKeep);
}

/// Epoch ms of the last successful Dropbox backup (0 = never).
@riverpod
class DropboxBackupLastAt extends _$DropboxBackupLastAt
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.dropboxBackupLastAt);
}

/// Why the last automatic Dropbox backup failed ('' = it didn't).
@riverpod
class DropboxBackupLastError extends _$DropboxBackupLastError
    with SharedPreferenceClientMixin<String> {
  @override
  String? build() => initialize(DBKeys.dropboxBackupLastError);
}

/// Whether an automatic backup is due, given the last success and attempt.
bool dropboxBackupDue({
  required int intervalDays,
  required int lastSuccessMs,
  required int lastAttemptMs,
  required DateTime now,
}) {
  if (intervalDays <= 0) return false;
  final nowMs = now.millisecondsSinceEpoch;
  // A failed attempt waits an hour before trying again.
  if (nowMs - lastAttemptMs < const Duration(hours: 1).inMilliseconds) {
    return false;
  }
  return nowMs - lastSuccessMs >= Duration(days: intervalDays).inMilliseconds;
}

/// "tsumiru_2026-11-25_09-05.tachibk"
String dropboxBackupName(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'tsumiru_${at.year}-${two(at.month)}-${two(at.day)}_'
      '${two(at.hour)}-${two(at.minute)}.tachibk';
}

Future<DropboxBackupFile>? _running;

/// Makes a server backup, downloads it with the app's server login and uploads
/// it to the Dropbox app folder, then keeps only the newest backups. One at a time.
Future<DropboxBackupFile> backUpToDropbox(
  ProviderContainer container, {
  BackupFlags flags = const BackupFlags(),
}) => _running ??= _backUp(container, flags).whenComplete(() {
  _running = null;
});

Future<DropboxBackupFile> _backUp(
  ProviderContainer container,
  BackupFlags flags,
) async {
  final prefs = container.read(sharedPreferencesProvider);
  await prefs.setInt(
    DBKeys.dropboxBackupLastAttempt.name,
    DateTime.now().millisecondsSinceEpoch,
  );
  final path = await container
      .read(backupSettingsRepositoryProvider)
      .createBackup(flags);
  if (path == null || path.isEmpty) {
    throw const DropboxException('The server did not create a backup.');
  }
  final url =
      Endpoints.baseApi(
        baseUrl: container.read(serverUrlProvider),
        port: container.read(serverPortProvider),
        addPort: container.read(serverPortToggleProvider).ifNull(),
        appendApiToUrl: false,
      ) +
      path;

  // The same server login the app uses for covers.
  final authType = container.read(authTypeKeyProvider);
  final creds = container.read(authCredentialsStoreProvider).value;
  var headers = <String, String>{};
  if (authType == AuthType.basic) {
    final basic = await container.read(credentialsProvider.future);
    if (basic != null) headers['Authorization'] = basic;
  } else if (authType == AuthType.simpleLogin) {
    headers.addAll(creds?.simpleLoginCookieHeader ?? const {});
  }
  final custom = await container.read(customHttpHeadersProvider.future);
  if (custom.isNotEmpty) headers = applyCustomHeaders(headers, custom);
  final uiToken = authType == AuthType.uiLogin ? creds?.uiAccessToken : null;
  headers = withUiLoginImageAuth(headers, uiToken) ?? headers;

  final response = await http
      .get(Uri.parse(uiLoginImageUrl(url, uiToken)), headers: headers)
      .timeout(const Duration(minutes: 5));
  if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
    throw DropboxException(
      "Couldn't download the backup from the server (HTTP ${response.statusCode}).",
    );
  }
  // The server's file name is a random token; name it by date for Dropbox.
  final dropbox = container.read(dropboxClientProvider);
  final file = await dropbox.upload(
    response.bodyBytes,
    dropboxBackupName(DateTime.now()),
  );
  await dropbox.prune(container.read(dropboxBackupKeepProvider) ?? 5);
  container
      .read(dropboxBackupLastAtProvider.notifier)
      .update(DateTime.now().millisecondsSinceEpoch);
  container.read(dropboxBackupLastErrorProvider.notifier).update('');
  return file;
}

/// Checks every 15 minutes (and a minute after launch) whether an automatic
/// Dropbox backup is due, while the app is open. Returns a stop function.
void Function() startDropboxAutoBackup(ProviderContainer container) {
  Future<void> check() async {
    try {
      final interval = container.read(dropboxBackupIntervalDaysProvider) ?? 0;
      if (interval <= 0) return;
      final prefs = container.read(sharedPreferencesProvider);
      if (!dropboxBackupDue(
        intervalDays: interval,
        lastSuccessMs: container.read(dropboxBackupLastAtProvider) ?? 0,
        lastAttemptMs: prefs.getInt(DBKeys.dropboxBackupLastAttempt.name) ?? 0,
        now: DateTime.now(),
      )) {
        return;
      }
      if (await container.read(dropboxClientProvider).connectedAccount() ==
          null) {
        return;
      }
      await backUpToDropbox(container);
    } catch (error) {
      try {
        container
            .read(dropboxBackupLastErrorProvider.notifier)
            .update('$error');
      } catch (_) {}
    }
  }

  final first = Timer(const Duration(minutes: 1), check);
  final periodic = Timer.periodic(const Duration(minutes: 15), (_) => check());
  return () {
    first.cancel();
    periodic.cancel();
  };
}
