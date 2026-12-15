// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../constants/db_keys.dart';
import '../../../global_providers/global_providers.dart';
import '../../../utils/mixin/shared_preferences_client_mixin.dart';

part 'local_flaresolverr.g.dart';

const kLocalFlareSolverrPort = 8191;

/// What the server is pointed at when it runs on the same PC.
const kLocalFlareSolverrUrl = 'http://localhost:$kLocalFlareSolverrPort';

const _pidKey = 'localFlareSolverrPid';

/// FlareSolverr bundled with the Windows app (a `flaresolverr` folder next to
/// tsumiru.exe), run in the background so the server can solve Cloudflare
/// challenges. It keeps running after the app closes, so the server's
/// background updates can use it too, until it's switched off.
class LocalFlareSolverr {
  LocalFlareSolverr({
    required this.prefs,
    required this.executable,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final SharedPreferences prefs;

  /// The bundled flaresolverr.exe; null where it isn't available.
  final String? executable;
  final http.Client _client;

  bool get isAvailable => executable != null;

  /// The bundled flaresolverr.exe next to the running app, on Windows only.
  static String? bundledExecutable() {
    if (kIsWeb || !Platform.isWindows) return null;
    final exe = p.join(
      p.dirname(Platform.resolvedExecutable),
      'flaresolverr',
      'flaresolverr.exe',
    );
    return File(exe).existsSync() ? exe : null;
  }

  /// Whether a FlareSolverr answers on this PC's port, whoever started it.
  Future<bool> isRunning() async {
    try {
      final response = await _client
          .get(Uri.parse('http://127.0.0.1:$kLocalFlareSolverrPort/'))
          .timeout(const Duration(seconds: 3));
      return response.statusCode == 200 &&
          response.body.contains('FlareSolverr');
    } catch (_) {
      return false;
    }
  }

  /// Starts FlareSolverr hidden and waits until it answers.
  Future<void> start({Duration timeout = const Duration(seconds: 90)}) async {
    if (await isRunning()) return;
    final exe = executable;
    if (exe == null) throw StateError('FlareSolverr is not bundled here');
    // Start-Process gives the console program a hidden console of its own;
    // a fully detached one has none for its logging to write to.
    final result = await Process.run(
      'powershell.exe',
      const [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'(Start-Process -FilePath $env:TSUMIRU_FS_EXE '
            r'-WorkingDirectory $env:TSUMIRU_FS_DIR '
            r'-WindowStyle Hidden -PassThru).Id',
      ],
      environment: {
        'TSUMIRU_FS_EXE': exe,
        'TSUMIRU_FS_DIR': p.dirname(exe),
        'PORT': '$kLocalFlareSolverrPort',
        // Only this PC's server needs it; don't expose it to the network.
        'HOST': '127.0.0.1',
        'LOG_LEVEL': 'info',
        'HEADLESS': 'true',
      },
    );
    final pid = int.tryParse(result.stdout.toString().trim());
    if (result.exitCode != 0 || pid == null) {
      throw ProcessException(
        exe,
        const [],
        result.stderr.toString().trim(),
        result.exitCode,
      );
    }
    await prefs.setInt(_pidKey, pid);
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (await isRunning()) return;
    }
    throw TimeoutException('FlareSolverr did not start', timeout);
  }

  /// Stops the FlareSolverr this app started, with its Chrome.
  Future<void> stop() async {
    if (kIsWeb || !Platform.isWindows) return;
    final pid = prefs.getInt(_pidKey);
    if (pid != null) {
      await Process.run('taskkill', ['/F', '/T', '/PID', '$pid']);
      await prefs.remove(_pidKey);
    }
    // One left from before the app remembered its process: stop it by name.
    if (isAvailable && await isRunning()) {
      await Process.run('taskkill', const [
        '/F',
        '/T',
        '/IM',
        'flaresolverr.exe',
      ]);
    }
  }
}

/// Whether [serverAddress] is this PC, so the server reaches FlareSolverr on localhost.
Future<bool> serverRunsOnThisPc(String serverAddress) async {
  final host = Uri.tryParse(serverAddress)?.host.toLowerCase() ?? '';
  if (host.isEmpty ||
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '::1') {
    return true;
  }
  if (kIsWeb) return false;
  try {
    final interfaces = await NetworkInterface.list(includeLoopback: true);
    return interfaces.any(
      (interface) => interface.addresses.any(
        (address) => address.address.toLowerCase() == host,
      ),
    );
  } catch (_) {
    return false;
  }
}

@Riverpod(keepAlive: true)
LocalFlareSolverr localFlareSolverr(Ref ref) => LocalFlareSolverr(
  prefs: ref.watch(sharedPreferencesProvider),
  executable: LocalFlareSolverr.bundledExecutable(),
);

/// The user's choice to run the bundled FlareSolverr.
@riverpod
class LocalFlareSolverrEnabled extends _$LocalFlareSolverrEnabled
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.localFlareSolverr);
}

/// Whether the bundled FlareSolverr is answering; false where it isn't bundled.
@riverpod
Future<bool> localFlareSolverrRunning(Ref ref) async {
  final local = ref.watch(localFlareSolverrProvider);
  if (!local.isAvailable) return false;
  return local.isRunning();
}

/// Starts the bundled FlareSolverr at app start when it's switched on.
Future<void> ensureLocalFlareSolverr(ProviderContainer container) async {
  // Checked before any provider, so builds without it touch nothing.
  if (LocalFlareSolverr.bundledExecutable() == null) return;
  try {
    if (!(container.read(localFlareSolverrEnabledProvider) ?? false)) return;
    await container.read(localFlareSolverrProvider).start();
    container.invalidate(localFlareSolverrRunningProvider);
  } catch (_) {
    // The settings switch shows it isn't running; nothing to interrupt here.
  }
}
