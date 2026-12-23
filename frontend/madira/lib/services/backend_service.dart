// ===================================================================
// lib/services/backend_service.dart - CROSS-PLATFORM WORKING VERSION
// ===================================================================
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'network_service.dart';

class BackendService extends ChangeNotifier {
  static const int _port = NetworkService.masterPort;

  Process? _process;
  String? _backendPath;
  bool _isStarting = false;
  bool _isRunning = false;
  bool _needsConfiguration = false;
  String _statusMessage = '';
  String _errorMessage = '';

  // Getters
  String? get backendPath => _backendPath;
  bool get isStarting => _isStarting;
  bool get isRunning => _isRunning;
  bool get needsConfiguration => _needsConfiguration;
  String get statusMessage => _statusMessage;
  String get errorMessage => _errorMessage;

  // ═══════════════════════════════════════════════════════════════
  // INITIALIZATION
  // ═══════════════════════════════════════════════════════════════
  /// Loads the saved path. Only the master passes [autoStart].
  Future<void> initialize({required bool autoStart}) async {
    print(' Initializing BackendService...');

    final prefs = await SharedPreferences.getInstance();
    _backendPath = prefs.getString('backend_path');

    if (_backendPath == null || !await Directory(_backendPath!).exists()) {
      _needsConfiguration = true;
      notifyListeners();
      return;
    }

    if (autoStart) await startBackend();
  }

  // ═══════════════════════════════════════════════════════════════
  // SELECT BACKEND PATH
  // ═══════════════════════════════════════════════════════════════
  Future<void> selectBackendPath(BuildContext context) async {
    try {
      final selectedDirectory = await FilePicker.platform.getDirectoryPath();

      if (selectedDirectory != null) {
        // Validate path
        final validation = await _validatePath(selectedDirectory);

        if (!validation['valid']) {
          _errorMessage = validation['message'];
          notifyListeners();
          return;
        }

        _backendPath = selectedDirectory;
        _errorMessage = '';

        // Save to preferences
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('backend_path', selectedDirectory);

        print(' Backend path saved: $selectedDirectory');
        notifyListeners();
      }
    } catch (e) {
      _errorMessage = 'Error selecting folder: $e';
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> _validatePath(String path) async {
    final madiraFolder = Directory('$path${Platform.pathSeparator}madira');
    final managePy = File('$path${Platform.pathSeparator}manage.py');

    if (!await madiraFolder.exists()) {
      return {'valid': false, 'message': 'Invalid: "madira" folder not found'};
    }

    if (!await managePy.exists()) {
      return {'valid': false, 'message': 'Invalid: manage.py not found'};
    }

    return {'valid': true, 'message': ''};
  }

  // ═══════════════════════════════════════════════════════════════
  // START BACKEND
  // ═══════════════════════════════════════════════════════════════
  Future<bool> startBackend() async {
    if (_backendPath == null) {
      _errorMessage = 'No backend path configured';
      notifyListeners();
      return false;
    }

    if (_isRunning) {
      print('️ Backend already running');
      return true;
    }

    if (_isStarting) {
      print('️ Backend already starting');
      return false;
    }

    try {
      _isStarting = true;
      _statusMessage = 'Starting Django backend...';
      _errorMessage = '';
      _needsConfiguration = false;
      notifyListeners();

      print(' Starting Django backend...');
      print(' Path: $_backendPath');

      // A previous run may have crashed and left its server behind
      if (await _isPortBusy()) await _killLeftoverBackend();
      if (await _isPortBusy()) {
        if (await NetworkService.isMadiraBackend('127.0.0.1')) {
          print(' Using the Madira backend that is already running');
          _isStarting = false;
          _isRunning = true;
          _statusMessage = 'Backend running successfully';
          notifyListeners();
          return true;
        }
        throw Exception('Port $_port is used by another program');
      }

      _process = await _startProcess();

      if (_process == null) {
        throw Exception('Failed to create process');
      }

      print(' Process started with PID: ${_process!.pid}');
      _monitorOutput();

      await Future.delayed(const Duration(seconds: 8));

      final responding = await _checkServerHealth();

      _isStarting = false;

      if (responding) {
        _isRunning = true;
        _needsConfiguration = false;
        _statusMessage = 'Backend running successfully';
        print(' Django backend running at http://127.0.0.1:8000');
        notifyListeners();
        return true;
      } else {
        _errorMessage =
            'Backend not responding. Check if Python packages are installed.';
        _needsConfiguration = true;
        await _killBackend();
        notifyListeners();
        return false;
      }
    } catch (e) {
      _isStarting = false;
      _errorMessage = 'Failed to start backend: $e';
      _needsConfiguration = true;
      await _killBackend();
      notifyListeners();
      return false;
    }
  }

  Future<Process?> _startProcess() async {
    try {
      if (Platform.isWindows) {
        // Windows implementation - exactly as before
        final arguments = [
          '/c',
          'cd',
          '/d',
          _backendPath!,
          '&&',
          'python',
          '-m',
          'uvicorn',
          'madira.asgi:application',
          '--host',
          '0.0.0.0',
          '--port',
          '8000',
          '--workers',
          '4',
        ];

        return await Process.start(
          'cmd',
          arguments,
          workingDirectory: _backendPath,
          runInShell: false,
        );
      } else if (Platform.isMacOS) {
        // macOS implementation - Use python3.11 explicitly
        final script = '''
cd "$_backendPath" && python3.11 -m uvicorn madira.asgi:application --host 0.0.0.0 --port 8000 --workers 4
''';

        return await Process.start(
          '/bin/bash',
          ['-c', script],
          workingDirectory: _backendPath,
          runInShell: false,
          environment: {
            'PATH':
                '/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin',
          },
        );
      } else {
        throw Exception('Unsupported platform');
      }
    } catch (e) {
      print(' Process start error: $e');
      return null;
    }
  }

  void _monitorOutput() {
    _process?.stdout
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.trim().isNotEmpty) print(' Django: $line');
        });

    _process?.stderr
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.trim().isEmpty) return;

          // Recognize INFO logs as non-errors
          if (line.contains('INFO:') ||
              line.contains('Uvicorn running') ||
              line.contains('Started server process') ||
              line.contains('Application startup complete') ||
              line.contains('Waiting for application startup')) {
            print(' Django: $line');
          } else {
            print(' Django Error: $line');
            // Capture critical errors
            if (line.contains('ModuleNotFoundError')) {
              _errorMessage =
                  'Missing Python packages. Run: pip3 install -r requirements.txt';
            }
          }
        });

    final process = _process;
    process?.exitCode.then((code) {
      // Ignore a process we stopped ourselves or already replaced: reacting to
      // it could kill the backend that was just restarted.
      if (code == 0 || !identical(process, _process)) return;

      print('️ Django process exited with code: $code');
      _process = null;
      _isRunning = false;
      if (!_isStarting) _killBackend();
      notifyListeners();
    });
  }

  Future<bool> _checkServerHealth() async {
    for (int i = 0; i < 20; i++) {
      await Future.delayed(const Duration(seconds: 2));

      try {
        final socket = await Socket.connect(
          '127.0.0.1',
          8000,
          timeout: const Duration(seconds: 2),
        );
        socket.destroy();
        print(' Server responding (${i + 1}/20)');
        return true;
      } catch (e) {
        print('⏳ Waiting for server... (${i + 1}/20)');
      }
    }
    return false;
  }

  // ═══════════════════════════════════════════════════════════════
  // STOP BACKEND
  // ═══════════════════════════════════════════════════════════════
  Future<void> stopBackend() async {
    if (!_isRunning && _process == null) {
      print('️ Backend not running');
      return;
    }

    print(' Stopping Django backend...');
    await _killBackend();
    _isRunning = false;
    print(' Backend stopped');
    notifyListeners();
  }

  /// Stops our own backend and nothing else: other Python programs on this PC
  /// are never touched.
  Future<void> _killBackend() async {
    final process = _process;
    _process = null; // tells the exit handler that this stop is intended

    try {
      if (process != null) {
        if (Platform.isWindows) {
          // /T takes the whole tree (cmd > python > 4 workers). It must run
          // while cmd is still alive, otherwise the link to python is lost.
          await _run('taskkill', ['/F', '/T', '/PID', '${process.pid}']);
        } else {
          process.kill(ProcessSignal.sigterm);
        }
        await process.exitCode
            .then<void>((_) {})
            .timeout(
              const Duration(seconds: 3),
              onTimeout: () {
                process.kill(ProcessSignal.sigkill);
              },
            );
      }
      if (await _isPortBusy()) await _killLeftoverBackend();
    } catch (e) {
      print('️ Error stopping backend: $e');
    }
  }

  /// Ends Madira servers that no longer belong to a running app.
  Future<void> _killLeftoverBackend() async {
    print(' Cleaning up a leftover backend on port $_port...');
    try {
      if (Platform.isWindows) {
        await _run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          _windowsCleanupScript,
        ]);
      } else {
        await _killLeftoverBackendUnix();
      }
      await Future.delayed(const Duration(milliseconds: 500));
    } catch (e) {
      print('️ Cleanup failed: $e');
    }
  }

  // 1. Every python process that runs madira.asgi, with its children.
  // 2. If the port is still taken: workers whose parent died, because Windows
  //    does not end them by itself.
  static const String _windowsCleanupScript =
      r"$p = @(Get-CimInstance Win32_Process | Where-Object { $_.Name -like 'python*' }); "
      r"$p | Where-Object { $_.CommandLine -like '*madira.asgi*' } | "
      r"ForEach-Object { taskkill /F /T /PID $_.ProcessId }; "
      r"Start-Sleep -Milliseconds 500; "
      r"if (Get-NetTCPConnection -LocalPort 8000 -State Listen -ErrorAction SilentlyContinue) { "
      r"$p | Where-Object { $_.CommandLine -match 'multiprocessing\.spawn.*parent_pid=(\d+)' -and "
      r"-not (Get-Process -Id $Matches[1] -ErrorAction SilentlyContinue) } | "
      r"ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } }";

  Future<void> _killLeftoverBackendUnix() async {
    // LISTEN only: without it, programs merely connected to the port match too
    final listeners = await _run('lsof', [
      '-nP',
      '-t',
      '-iTCP:$_port',
      '-sTCP:LISTEN',
    ]);
    for (final pid in listeners.stdout.toString().split('\n')) {
      if (pid.trim().isEmpty) continue;
      final info = await _run('ps', ['-o', 'command=', '-p', pid.trim()]);
      final command = info.stdout.toString();
      if (command.contains('madira.asgi') ||
          command.contains('multiprocessing.spawn')) {
        await _run('kill', ['-9', pid.trim()]);
      }
    }
  }

  Future<ProcessResult> _run(String command, List<String> arguments) {
    return Process.run(command, arguments).timeout(const Duration(seconds: 15));
  }

  Future<bool> _isPortBusy() async {
    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        _port,
        timeout: const Duration(seconds: 1),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // RESET CONFIGURATION
  // ═══════════════════════════════════════════════════════════════
  Future<void> resetConfiguration() async {
    print(' Resetting backend configuration...');

    await stopBackend();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('backend_path');

    _backendPath = null;
    _needsConfiguration = true;
    _errorMessage = '';
    _statusMessage = '';

    notifyListeners();
    print(' Configuration reset');
  }

  @override
  void dispose() {
    stopBackend();
    super.dispose();
  }
}
