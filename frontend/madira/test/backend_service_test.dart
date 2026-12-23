// Starts and stops a real backend. Needs Python and an installed/test backend:
//   MADIRA_TEST_BACKEND=<backend folder> flutter test test/backend_service_test.dart
// Never point it at a folder with real data.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:madira/services/backend_service.dart';
import 'package:madira/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _python = Platform.isWindows ? 'python' : 'python3.11';

Future<bool> _answers(int port) async {
  try {
    (await Socket.connect(
      '127.0.0.1',
      port,
      timeout: const Duration(seconds: 2),
    )).destroy();
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _waitFor(int port) async {
  for (var i = 0; i < 30 && !await _answers(port); i++) {
    await Future.delayed(const Duration(seconds: 1));
  }
  expect(await _answers(port), true, reason: 'port $port should be open');
}

Future<Process> _webServer(int port) => Process.start(_python, [
  '-m',
  'http.server',
  '$port',
  '--bind',
  '127.0.0.1',
]);

void main() {
  final folder = Platform.environment['MADIRA_TEST_BACKEND'];

  test(
    'starts and stops only the Madira backend',
    () async {
      SharedPreferences.setMockInitialValues({'backend_path': folder!});
      final unrelated = await _webServer(8123);
      addTearDown(unrelated.kill);
      await _waitFor(8123);

      // A crashed run: the main process is gone, its workers may remain
      final crashed = await Process.start(_python, [
        '-m',
        'uvicorn',
        'madira.asgi:application',
        '--host',
        '0.0.0.0',
        '--port',
        '8000',
        '--workers',
        '4',
      ], workingDirectory: folder);
      crashed.stdout.drain<void>();
      crashed.stderr.drain<void>();
      await _waitFor(8000);
      await Future.delayed(const Duration(seconds: 5));
      crashed.kill(ProcessSignal.sigkill);
      await crashed.exitCode;
      print('Port still taken after the crash: ${await _answers(8000)}');

      final backend = BackendService();
      await backend.initialize(autoStart: false);
      expect(backend.isRunning, false, reason: 'a slave starts nothing');

      expect(await backend.startBackend(), true);
      expect(await NetworkService.isMadiraBackend('127.0.0.1'), true);

      await backend.stopBackend();
      expect(await _answers(8000), false, reason: 'backend must be stopped');
      expect(await _answers(8123), true, reason: 'other Python must survive');

      final foreign = await _webServer(8000);
      addTearDown(foreign.kill);
      await _waitFor(8000);
      expect(await backend.startBackend(), false);
      expect(backend.errorMessage, contains('another program'));
      expect(
        await _answers(8000),
        true,
        reason: 'foreign program must survive',
      );
    },
    skip: folder == null ? 'MADIRA_TEST_BACKEND is not set' : false,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
