import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/network/dio_client.dart';

enum DeviceMode { notSelected, master, slave }

/// Fully manual: no discovery, no broadcasting, no sockets listening.
/// - Master: its own IP is detected automatically and shown on screen.
/// - Slave: user types the master IP, can test if it is reachable.
///
/// This service also owns the API address: every mode or IP change goes
/// through [_applyApiAddress], so the saved mode and the address actually used
/// can never disagree.
class NetworkService extends ChangeNotifier {
  DeviceMode _mode = DeviceMode.notSelected;
  String? _localIp; // master's own IP (typed)
  String? _masterIp; // IP the slave connects to / master IP

  bool _masterConfirmed = false; // slave: the master answered

  static const int masterPort = 8000;

  DeviceMode get mode => _mode;
  String? get localIp => _localIp;
  String? get masterIp => _masterIp;
  bool get isMaster => _mode == DeviceMode.master;
  bool get isSlave => _mode == DeviceMode.slave;

  /// Slave with no master IP yet, or whose master did not answer at startup.
  bool get needsMasterIp => isSlave && !_masterConfirmed;

  // Kept for compatibility with existing code
  bool get isListening => false;
  bool get isBroadcasting => false;
  List<String> get connectedSlaves => const [];

  // Initialization - detect this device's IP (used by the master) and load saved data
  Future<void> initialize() async {
    _localIp = await _getLocalIp();
    print(' Local IP selected: $_localIp');
    await loadSavedMode();
    await loadSavedMasterIp();

    if (isSlave && _masterIp != null) {
      _masterConfirmed = await testMasterConnection(_masterIp!);
    }
    _applyApiAddress();
    notifyListeners();
  }

  /// Slave: talk to the master. Master (or no mode yet): talk to this PC.
  void _applyApiAddress() {
    if (isSlave && _masterIp != null) {
      DioClient().updateBaseUrl('http://$_masterIp:$masterPort');
    } else {
      DioClient().resetToLocalhost();
    }
  }

  /// Turns what the user typed ("http://192.168.1.10:8000/", " 192.168.1.10 ")
  /// into a plain IPv4 address or PC name. Returns null when it is not valid.
  static String? normalizeMasterAddress(String input) {
    var value = input.trim();
    value = value.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    value = value.split('/').first;
    value = value.replaceFirst(RegExp(r':\d+$'), '').trim();
    if (value.isEmpty) return null;

    // Only digits and dots: it must be a complete IPv4 address
    if (RegExp(r'^[\d.]+$').hasMatch(value)) {
      final address = InternetAddress.tryParse(value);
      return address?.type == InternetAddressType.IPv4 ? value : null;
    }

    final isHostName = RegExp(
      r'^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9-]+)*$',
    ).hasMatch(value);
    return isHostName ? value : null;
  }

  // Adapters created by virtual machines, containers and VPNs. Their addresses
  // cannot be reached by the other PCs, so they are only a last resort.
  static final RegExp _virtualAdapter = RegExp(
    r'virtual|vbox|vmware|vmnet|vethernet|hyper-v|wsl|docker|vpn|tailscale|'
    r'zerotier|hamachi|wireguard|bluetooth|^(utun|tun|tap|bridge|veth)',
    caseSensitive: false,
  );

  // Detect this device's IP on the local network
  Future<String?> _getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );

      String? best;
      var bestRank = 99;
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          final rank = lanAddressRank(interface.name, addr.address);
          if (rank != null && rank < bestRank) {
            best = addr.address;
            bestRank = rank;
          }
        }
      }
      return best;
    } catch (e) {
      print(' Error getting local IP: $e');
    }
    return null;
  }

  /// Lower is better; null means the address is never usable.
  @visibleForTesting
  static int? lanAddressRank(String adapterName, String ip) {
    if (ip.startsWith('127.') || ip.startsWith('169.254.')) return null;

    final int rank;
    if (ip.startsWith('192.168.')) {
      rank = 0;
    } else if (ip.startsWith('10.') ||
        (ip.startsWith('172.') && _isClassB(ip))) {
      rank = 1;
    } else {
      rank = 2;
    }

    // 192.168.56.x is VirtualBox's default host-only network
    final isVirtual =
        _virtualAdapter.hasMatch(adapterName) || ip.startsWith('192.168.56.');
    return isVirtual ? rank + 10 : rank;
  }

  static bool _isClassB(String ip) {
    final parts = ip.split('.');
    if (parts.length < 2) return false;
    final second = int.tryParse(parts[1]);
    return second != null && second >= 16 && second <= 31;
  }

  // Re-detect the IP (e.g. network changed)
  Future<void> refreshLocalIp() async {
    _localIp = await _getLocalIp();
    if (_mode == DeviceMode.master && _localIp != null) {
      await saveMasterIp(_localIp!);
    }
    notifyListeners();
  }

  Future<DeviceMode> loadSavedMode() async {
    final prefs = await SharedPreferences.getInstance();
    final savedMode = prefs.getString('device_mode');
    if (savedMode == null) {
      _mode = DeviceMode.notSelected;
      return _mode;
    }
    _mode = DeviceMode.values.firstWhere(
      (e) => e.toString() == savedMode,
      orElse: () => DeviceMode.notSelected,
    );
    print(' Loaded saved mode: $_mode');
    notifyListeners();
    return _mode;
  }

  Future<void> _saveMode(DeviceMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('device_mode', mode.toString());
    print(' Saved mode: $mode');
  }

  Future<void> saveMasterIp(String ip) async {
    final cleaned = normalizeMasterAddress(ip);
    if (cleaned == null) throw FormatException('Invalid master IP', ip);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('master_ip', cleaned);
    _masterIp = cleaned;
    _masterConfirmed = true;
    _applyApiAddress();
    print(' Saved master IP: $cleaned');
    notifyListeners();
  }

  Future<void> loadSavedMasterIp() async {
    final prefs = await SharedPreferences.getInstance();
    _masterIp = normalizeMasterAddress(prefs.getString('master_ip') ?? '');
    if (_masterIp != null) {
      print(' Loaded saved master IP: $_masterIp');
      notifyListeners();
    }
  }

  Future<void> setMasterMode() async {
    print(' Setting Master mode...');
    _mode = DeviceMode.master;
    await _saveMode(DeviceMode.master);
    _localIp ??= await _getLocalIp();
    if (_localIp != null) {
      await saveMasterIp(_localIp!);
    }
    _applyApiAddress();
    notifyListeners();
  }

  Future<void> setSlaveMode() async {
    print(' Setting Slave mode...');
    _mode = DeviceMode.slave;
    await _saveMode(DeviceMode.slave);
    // Always start blank: the slave must enter the master IP itself
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('master_ip');
    _masterIp = null;
    _masterConfirmed = false;
    _applyApiAddress();
    notifyListeners();
  }

  /// Checks that a Madira backend really answers at [address]
  /// (not just that some program has the port open).
  Future<bool> testMasterConnection(String address) async {
    final host = normalizeMasterAddress(address);
    if (host == null) return false;
    return isMadiraBackend(host);
  }

  static Future<bool> isMadiraBackend(String host) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      return await _askBackend(
        client,
        host,
      ).timeout(const Duration(seconds: 6));
    } catch (e) {
      print(' No Madira backend at $host: $e');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> _askBackend(HttpClient client, String host) async {
    final request = await client.getUrl(
      Uri.parse('http://$host:$masterPort/api/test/'),
    );
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    return response.statusCode == 200 && body.contains('API is working');
  }

  // ---- No-op stubs so existing callers keep compiling ----
  Future<void> startBroadcastingAfterBackend() async {}
  Future<void> connectToMaster() async {}
  void confirmAndStart() {}

  Future<void> stop() async {
    notifyListeners();
  }

  Future<void> resetMode() async {
    print(' Resetting mode...');
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('device_mode');
    await prefs.remove('master_ip');
    _mode = DeviceMode.notSelected;
    _masterIp = null;
    _masterConfirmed = false;
    _applyApiAddress();
    notifyListeners();
    print(' Mode reset');
  }
}
