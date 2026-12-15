import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsumiru/src/features/settings/data/local_flaresolverr.dart';

void main() {
  group('serverRunsOnThisPc', () {
    test('loopback addresses are this PC', () async {
      expect(await serverRunsOnThisPc('http://127.0.0.1:4567'), isTrue);
      expect(await serverRunsOnThisPc('http://localhost'), isTrue);
      expect(await serverRunsOnThisPc('http://[::1]:4567'), isTrue);
    });

    test('another host is not', () async {
      expect(await serverRunsOnThisPc('http://192.0.2.10:4567'), isFalse);
      expect(await serverRunsOnThisPc('https://manga.example.com'), isFalse);
    });
  });

  test('without the bundled executable nothing starts', () async {
    SharedPreferences.setMockInitialValues({});
    final local = LocalFlareSolverr(
      prefs: await SharedPreferences.getInstance(),
      executable: null,
    );
    expect(local.isAvailable, isFalse);
    // flutter_tester.exe has no flaresolverr folder beside it.
    expect(LocalFlareSolverr.bundledExecutable(), isNull);
  });

  // Opt-in: TSUMIRU_FLARESOLVERR_EXE=path\to\flaresolverr.exe runs the real one.
  final realExe = Platform.environment['TSUMIRU_FLARESOLVERR_EXE'];
  test(
    'starts and stops the real FlareSolverr',
    () async {
      SharedPreferences.setMockInitialValues({});
      final local = LocalFlareSolverr(
        prefs: await SharedPreferences.getInstance(),
        executable: realExe,
      );
      expect(await local.isRunning(), isFalse);
      await local.start();
      expect(await local.isRunning(), isTrue);
      await local.stop();
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(await local.isRunning(), isFalse);
    },
    skip: realExe == null || !Platform.isWindows
        ? 'set TSUMIRU_FLARESOLVERR_EXE to run'
        : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
