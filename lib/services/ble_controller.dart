import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/charger_models.dart';
import '../protocol/cuktech_protocol.dart';
import '../protocol/miot_crypto.dart';

class ScannedBleCharger {
  const ScannedBleCharger({
    required this.device,
    required this.remoteId,
    required this.name,
    required this.rssi,
    required this.isCuktech10Ultra,
    this.embeddedMac,
    this.productId,
  });

  final BluetoothDevice device;
  final String remoteId;
  final String name;
  final int rssi;
  final bool isCuktech10Ultra;
  final String? embeddedMac;
  final int? productId;

  String get displayMac => embeddedMac ?? remoteId;
}

class _AsyncQueue<T> {
  final _items = Queue<T>();
  final _waiters = Queue<Completer<T?>>();

  void add(T item) {
    if (_waiters.isNotEmpty) {
      final waiter = _waiters.removeFirst();
      if (!waiter.isCompleted) {
        waiter.complete(item);
      }
      return;
    }
    if (_items.length >= 1024) {
      _items.removeFirst();
    }
    _items.addLast(item);
  }

  void clear() {
    _items.clear();
  }

  Future<T?> take({Duration timeout = const Duration(seconds: 3)}) async {
    if (_items.isNotEmpty) {
      return _items.removeFirst();
    }
    final completer = Completer<T?>();
    _waiters.addLast(completer);
    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      _waiters.remove(completer);
      return null;
    }
  }

  void cancelAll() {
    while (_waiters.isNotEmpty) {
      final w = _waiters.removeFirst();
      if (!w.isCompleted) w.complete(null);
    }
    _items.clear();
  }
}

/// Direct BLE controller for CUKTECH 10 GaN Charger Ultra (`AD1204U`).
///
/// Implements the full MiOT BLE v5 + CUKTECH v2 protocol:
/// - `0xFE95` / `0x660E` scanning & MAC matching (Android + iOS CoreBluetooth)
/// - Phase A (`0xA4`) + Phase B (`0x24` `CMD_LOGIN`, HKDF-SHA256, mutual HMAC)
/// - AES-128-CCM encrypted transport with 16-bit `it` rollover tracking
/// - Sequential command mutex queue
/// - Push + adaptive C3/A polling + keepalive + health score
class CuktechBleController {
  CuktechBleController({
    required this.onPortUpdate,
    required this.onHwProtocolUpdate,
    required this.onSettingsRead,
    required this.onConnectionChanged,
    required this.onQualityUpdated,
    required this.onLog,
  });

  final void Function(int portId, DecodedPortTelemetry data) onPortUpdate;
  final void Function(int portId, int hwProtoCode, int? pdoMaxW) onHwProtocolUpdate;
  final void Function(Map<int, int> piidValues, {String? model, String? firmware})
      onSettingsRead;
  final void Function(bool connected, bool authenticated, String statusText)
      onConnectionChanged;
  final void Function(BleQualityMetrics quality) onQualityUpdated;
  final void Function(String level, String message) onLog;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _charAuthCtrl;
  BluetoothCharacteristic? _charAuthData;
  BluetoothCharacteristic? _charCmdSend;
  BluetoothCharacteristic? _charCmdRecv;
  BluetoothCharacteristic? _charDeviceInfo;
  BluetoothCharacteristic? _charFwVersion;

  final _authCtrlQ = _AsyncQueue<Uint8List>();
  final _authDataQ = _AsyncQueue<Uint8List>();
  final _cmdSendQ = _AsyncQueue<Uint8List>();
  final _cmdRecvQ = _AsyncQueue<Uint8List>();
  final _devInfoQ = _AsyncQueue<Uint8List>();

  final List<StreamSubscription> _subs = [];
  Timer? _mainLoopTimer;
  Timer? _settingsRefreshTimer;

  bool _connected = false;
  bool _authenticated = false;
  bool _disconnectRequested = false;
  MiotSessionKeys? _sessionKeys;

  int _sendIt = 0;
  int _devItHi = 0;
  int _lastDevItLo = 0;
  int _miotSeq = 1;
  int _mtu = 247;
  int _decryptOk = 0;
  int _decryptFail = 0;
  int _consecutiveDecryptFail = 0;
  int _txCount = 0;
  int _rxCount = 0;
  int _reconnectCount = 0;
  int _rssi = -60;
  int? _connectedAtMs;
  int? _lastPushMs;

  final Map<int, int> _hwProtocols = {};
  final Map<int, DateTime> _lastC3APoll = {};
  final List<Uint8List> _initPushFrames = [];

  // Sequential mutex for GATT command roundtrips
  Future<void> _cmdLock = Future.value();

  Future<T> _withCommandMutex<T>(Future<T> Function() action) {
    final prev = _cmdLock;
    final completer = Completer<void>();
    _cmdLock = completer.future;
    return prev.then((_) => action()).whenComplete(() {
      if (!completer.isCompleted) completer.complete();
    });
  }

  bool get isConnected => _connected;
  bool get isAuthenticated => _authenticated;

  void _emitQuality() {
    onQualityUpdated(
      BleQualityMetrics(
        connected: _connected,
        authenticated: _authenticated,
        rssi: _rssi,
        mtu: _mtu,
        decryptOkCount: _decryptOk,
        decryptFailCount: _decryptFail,
        connectedAtMs: _connectedAtMs,
        lastPushMs: _lastPushMs,
        reconnectCount: _reconnectCount,
        txCount: _txCount,
        rxCount: _rxCount,
      ),
    );
  }

  /// Scans nearby BLE peripherals and identifies Xiaomi `0xFE95` / CUKTECH `0x660E` chargers.
  static Stream<List<ScannedBleCharger>> scanChargers({
    Duration timeout = const Duration(seconds: 10),
  }) async* {
    await FlutterBluePlus.startScan(
      timeout: timeout,
      androidScanMode: AndroidScanMode.lowLatency,
    );
    final fe95Guid = Guid(CuktechProtocol.uuidServiceFe95);

    await for (final results in FlutterBluePlus.scanResults) {
      final list = <ScannedBleCharger>[];
      for (final r in results) {
        final adv = r.advertisementData;
        final serviceData = adv.serviceData[fe95Guid];
        final fe95 = CuktechProtocol.parseFe95Advertisement(serviceData);
        final advName = adv.advName.isNotEmpty
            ? adv.advName
            : r.device.platformName;
        final looksLikeCuktech = (fe95?.isCuktech10Ultra ?? false) ||
            advName.toUpperCase().contains('CUKTECH') ||
            advName.toUpperCase().contains('AD1204');
        if (fe95 != null || looksLikeCuktech || adv.serviceUuids.contains(fe95Guid)) {
          list.add(
            ScannedBleCharger(
              device: r.device,
              remoteId: r.device.remoteId.str,
              name: advName.isNotEmpty
                  ? advName
                  : (looksLikeCuktech ? 'CUKTECH 10 Ultra' : 'Xiaomi BLE Device'),
              rssi: r.rssi,
              isCuktech10Ultra: looksLikeCuktech,
              embeddedMac: fe95?.embeddedMac,
              productId: fe95?.productId,
            ),
          );
        }
      }
      list.sort((a, b) {
        if (a.isCuktech10Ultra != b.isCuktech10Ultra) {
          return a.isCuktech10Ultra ? -1 : 1;
        }
        return b.rssi.compareTo(a.rssi);
      });
      yield list;
    }
  }

  static Future<void> stopScan() => FlutterBluePlus.stopScan();

  /// Connects and runs the full MiOT Phase A + Phase B encrypted handshake.
  Future<bool> connectAndAuthenticate(ChargerDeviceCredential cred) async {
    await disconnect(userInitiated: false);
    _disconnectRequested = false;

    if (!cred.hasValidToken) {
      onLog('ERR', 'Token BLE không hợp lệ (cần 24 ký tự hex / 12 bytes).');
      onConnectionChanged(false, false, 'Thiếu hoặc sai định dạng BLE Token');
      return false;
    }

    try {
      onConnectionChanged(false, false, 'Đang tìm củ sạc ${cred.normalizedMac}...');
      onLog('BLE', 'Bắt đầu quét 0xFE95 cho MAC ${cred.normalizedMac}...');

      BluetoothDevice? target = await _findTargetDevice(cred);
      if (target == null) {
        onLog('WARN', 'Không thấy củ sạc trong tầm Bluetooth.');
        onConnectionChanged(false, false, 'Không tìm thấy củ sạc trong tầm BLE');
        return false;
      }

      _device = target;
      onConnectionChanged(false, false, 'Đang kết nối GATT...');
      await target.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 20),
        mtu: Platform.isAndroid ? 512 : null,
      );
      _connected = true;
      _connectedAtMs = DateTime.now().millisecondsSinceEpoch;
      _decryptOk = 0;
      _decryptFail = 0;
      _consecutiveDecryptFail = 0;

      // Monitor disconnect events
      _subs.add(
        target.connectionState.listen((state) {
          if (state == BluetoothConnectionState.disconnected && _connected) {
            onLog('WARN', 'Kết nối BLE bị ngắt từ thiết bị.');
            _handleLinkLost();
          }
        }),
      );

      if (Platform.isAndroid) {
        try {
          _mtu = await target.requestMtu(512);
          onLog('BLE', 'Negotiated MTU = $_mtu');
        } catch (e) {
          onLog('WARN', 'MTU request fallback: $e');
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: 500));
      final services = await target.discoverServices();
      final fe95 = services.where(
        (s) => s.uuid.str.toLowerCase() == CuktechProtocol.uuidServiceFe95,
      ).firstOrNull;
      if (fe95 == null) {
        onLog('ERR', 'Không tìm thấy MiOT Service 0xFE95 trên thiết bị.');
        await disconnect(userInitiated: false);
        return false;
      }

      BluetoothCharacteristic? findChar(String uuid) => fe95.characteristics
          .where((c) => c.uuid.str.toLowerCase() == uuid)
          .firstOrNull;

      _charAuthCtrl = findChar(CuktechProtocol.uuidCharAuthCtrl);
      _charAuthData = findChar(CuktechProtocol.uuidCharAuthData);
      _charCmdSend = findChar(CuktechProtocol.uuidCharCmdSend);
      _charCmdRecv = findChar(CuktechProtocol.uuidCharCmdRecv);
      _charDeviceInfo = findChar(CuktechProtocol.uuidCharDeviceInfo);
      _charFwVersion = findChar(CuktechProtocol.uuidCharFwVersion);

      if (_charAuthCtrl == null ||
          _charAuthData == null ||
          _charCmdSend == null ||
          _charCmdRecv == null) {
        onLog('ERR', 'Thiếu characteristic MiOT (0010/0019/001a/001b).');
        await disconnect(userInitiated: false);
        return false;
      }

      // Subscribe batch 1: cmd_recv, cmd_send, dev_info, auth_data
      await _subscribeChar(_charCmdRecv!, _cmdRecvQ, 'cmd_recv');
      await _subscribeChar(_charCmdSend!, _cmdSendQ, 'cmd_send');
      if (_charDeviceInfo != null) {
        await _subscribeChar(_charDeviceInfo!, _devInfoQ, 'dev_info');
      }
      await _subscribeChar(_charAuthData!, _authDataQ, 'auth_data');

      await Future<void>.delayed(const Duration(milliseconds: 800));
      final info = await _readDeviceInfo();

      onConnectionChanged(true, false, 'Đang xác thực MiOT ECDH/HMAC...');
      final tokenBytes = MiotCrypto.hexToBytes(cred.effective12ByteTokenHex);
      final authOk = await _authenticate(tokenBytes);
      if (!authOk) {
        onLog('ERR', 'Xác thực MiOT BLE thất bại — kiểm tra lại Token hoặc thử cắm lại nguồn củ sạc.');
        onConnectionChanged(false, false, 'Xác thực Token BLE thất bại');
        await disconnect(userInitiated: false);
        return false;
      }

      _authenticated = true;
      onConnectionChanged(true, true, 'Đã kết nối & xác thực BLE');
      onLog('INFO', 'MiOT BLE xác thực thành công! Model=${info.$1} FW=${info.$2}');
      _emitQuality();

      // Fetch initial settings (PIID 5..21) before processing init pushes
      await refreshAllSettings(model: info.$1, firmware: info.$2);

      // Process any inline frames captured during post-auth drain
      for (final frame in _initPushFrames) {
        await _tryProcessInlineFrame(frame);
      }
      _initPushFrames.clear();

      // Initial C1/C2/C3/A poll so all 4 cards have live state immediately
      for (var p = 1; p <= 4; p++) {
        await verifyPort(p);
      }

      _startLoops();
      return true;
    } catch (e) {
      onLog('ERR', 'Lỗi kết nối BLE: $e');
      onConnectionChanged(false, false, 'Lỗi kết nối: $e');
      await disconnect(userInitiated: false);
      return false;
    }
  }

  Future<BluetoothDevice?> _findTargetDevice(ChargerDeviceCredential cred) async {
    final targetMac = cred.normalizedMac;
    if (Platform.isAndroid &&
        RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$').hasMatch(targetMac)) {
      // Quick scan to wake/cache or match via 0xFE95
      BluetoothDevice? matched;
      final fe95Guid = Guid(CuktechProtocol.uuidServiceFe95);
      final sub = FlutterBluePlus.scanResults.listen((results) {
        for (final r in results) {
          if (r.device.remoteId.str.toUpperCase() == targetMac) {
            matched = r.device;
            _rssi = r.rssi;
            return;
          }
          final fe95 = CuktechProtocol.parseFe95Advertisement(
            r.advertisementData.serviceData[fe95Guid],
          );
          if (fe95?.embeddedMac?.toUpperCase() == targetMac) {
            matched = r.device;
            _rssi = r.rssi;
            return;
          }
        }
      });
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 6),
        androidScanMode: AndroidScanMode.lowLatency,
      );
      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (matched == null && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      await FlutterBluePlus.stopScan();
      await sub.cancel();
      return matched ?? BluetoothDevice.fromId(targetMac);
    }

    // iOS/macOS CoreBluetooth: match via 0xFE95 trailing MAC or cached remoteId
    BluetoothDevice? matched;
    final fe95Guid = Guid(CuktechProtocol.uuidServiceFe95);
    final sub = FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        if (cred.platformRemoteId.isNotEmpty &&
            r.device.remoteId.str == cred.platformRemoteId) {
          matched = r.device;
          _rssi = r.rssi;
          return;
        }
        final fe95 = CuktechProtocol.parseFe95Advertisement(
          r.advertisementData.serviceData[fe95Guid],
        );
        if (fe95?.embeddedMac?.toUpperCase() == targetMac) {
          matched = r.device;
          _rssi = r.rssi;
          return;
        }
      }
    });
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 7));
    final deadline = DateTime.now().add(const Duration(seconds: 7));
    while (matched == null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    await FlutterBluePlus.stopScan();
    await sub.cancel();
    return matched;
  }

  Future<void> _subscribeChar(
    BluetoothCharacteristic char,
    _AsyncQueue<Uint8List> queue,
    String label,
  ) async {
    try {
      await char.setNotifyValue(true);
      _subs.add(
        char.onValueReceived.listen((bytes) {
          if (bytes.isNotEmpty) {
            queue.add(Uint8List.fromList(bytes));
          }
        }),
      );
    } catch (e) {
      onLog('WARN', 'Subscribe $label cảnh báo: $e');
    }
  }

  Future<(String, String)> _readDeviceInfo() async {
    var model = 'njcuk.fitting.ad1204';
    var fw = '';
    if (_charDeviceInfo != null) {
      try {
        await _charDeviceInfo!.write([0x00], withoutResponse: true);
        final ver = await _devInfoQ.take(timeout: const Duration(seconds: 2));
        if (ver != null && ver.length >= 3) {
          onLog('BLE', 'MiOT Protocol v${ver[1]}.${ver[2]}');
        }
        await _charDeviceInfo!.write([0x03], withoutResponse: true);
        final chip = await _devInfoQ.take(timeout: const Duration(seconds: 2));
        if (chip != null && chip.length > 2) {
          final len = chip[1];
          if (chip.length >= 2 + len) {
            final chipName = String.fromCharCodes(chip.sublist(2, 2 + len));
            model = 'njcuk.fitting.ad1204_$chipName';
          }
        }
        await _charDeviceInfo!.setNotifyValue(false);
      } catch (_) {}
    }
    if (_charFwVersion != null) {
      try {
        final rawFw = await _charFwVersion!.read();
        fw = String.fromCharCodes(rawFw.takeWhile((b) => b != 0));
      } catch (_) {}
    }
    return (model, fw);
  }

  Future<bool> _authenticate(Uint8List tokenBytes) async {
    _authDataQ.clear();
    _authCtrlQ.clear();

    // Phase A: 0xA4 init
    onLog('CRYPTO', '[1/5] Khởi tạo Phase A (0xA4)...');
    await _charAuthCtrl!.write(CuktechProtocol.cmdInitA4, withoutResponse: true);
    final initResp = await _authDataQ.take(timeout: const Duration(seconds: 3));
    if (initResp == null || initResp.length < 3) {
      onLog('ERR', 'Không nhận được phản hồi khởi tạo 0xA4.');
      return false;
    }

    final ack = Uint8List.fromList(initResp);
    ack[2] = (ack[2] + 1) & 0xFF;
    await _charAuthData!.write(ack, withoutResponse: true);

    var keyData = await _authDataQ.take(timeout: const Duration(seconds: 5));
    if (keyData != null && keyData.length < 20 && keyData.length >= 3 && keyData[2] == 0x04) {
      onLog('WARN', 'Phát hiện desync từ thiết bị, chờ frame phục hồi...');
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      Uint8List? recovered;
      while (DateTime.now().isBefore(deadline)) {
        final extra = await _authDataQ.take(timeout: const Duration(seconds: 3));
        if (extra != null && extra.length >= 20 && extra[2] == 0x04) {
          recovered = extra;
          break;
        }
      }
      if (recovered == null) return false;
      keyData = recovered;
    }
    if (keyData == null) return false;

    final padLen = (keyData.length - 4).clamp(0, 512);
    final placeholder = Uint8List.fromList([
      0x00,
      0x00,
      0x05,
      0x01,
      ...List<int>.filled(padLen, 0xF2),
    ]);
    await _charAuthData!.write(placeholder, withoutResponse: true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _authDataQ.clear();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _authDataQ.clear();

    // Subscribe auth_ctrl after key exchange placeholder (matching MiHome timing)
    await _subscribeChar(_charAuthCtrl!, _authCtrlQ, 'auth_ctrl');
    await Future<void>.delayed(const Duration(milliseconds: 60));

    // Phase B: CMD_LOGIN (0x24)
    onLog('CRYPTO', '[2/5] Gửi CMD_LOGIN (0x24)...');
    await _charAuthCtrl!.write(CuktechProtocol.cmdLogin, withoutResponse: true);

    onLog('CRYPTO', '[3/5] Gửi 16-byte app random...');
    final appRandom = MiotCrypto.randomBytes(16);
    await _charAuthData!.write(CuktechProtocol.cmdSendKey, withoutResponse: true);

    var gotRdy = false;
    for (var i = 0; i < 5; i++) {
      final r = await _authDataQ.take(timeout: const Duration(seconds: 3));
      if (r != null && MiotCrypto.constantTimeEquals(r, CuktechProtocol.rcvRdy)) {
        gotRdy = true;
        break;
      }
    }
    if (!gotRdy) {
      onLog('ERR', 'Không nhận được RCV_RDY khi gửi khóa.');
      return false;
    }

    await _charAuthData!.write([0x01, 0x00, ...appRandom], withoutResponse: true);
    final rcvOk = await _authDataQ.take(timeout: const Duration(seconds: 3));
    if (rcvOk == null || !MiotCrypto.constantTimeEquals(rcvOk, CuktechProtocol.rcvOk)) {
      onLog('ERR', 'Không nhận được RCV_OK.');
      return false;
    }

    onLog('CRYPTO', '[4/5] Nhận phản hồi random & HMAC từ củ sạc...');
    final devRandomRaw = await _recvAuthResponse();
    if (devRandomRaw == null || devRandomRaw.length < 16) return false;
    final devRandom = Uint8List.sublistView(devRandomRaw, 0, 16);

    final devHmacRaw = await _recvAuthResponse();
    if (devHmacRaw == null || devHmacRaw.length < 32) return false;
    final devHmac = Uint8List.sublistView(devHmacRaw, 0, 32);

    final keys = MiotCrypto.deriveSessionKeys(
      token: tokenBytes,
      appRandom: appRandom,
      devRandom: devRandom,
    );
    _sessionKeys = keys;

    final expectedDevHmac = MiotCrypto.computeDeviceExpectedHmac(
      devKey: keys.devKey,
      devRandom: devRandom,
      appRandom: appRandom,
    );
    if (!MiotCrypto.constantTimeEquals(expectedDevHmac, devHmac)) {
      onLog('ERR', 'Xác minh HMAC từ củ sạc thất bại (sai Token!).');
      return false;
    }
    onLog('CRYPTO', 'HMAC củ sạc hợp lệ! Đang gửi xác nhận...');

    final appHmac = MiotCrypto.computeAppHmac(
      appKey: keys.appKey,
      appRandom: appRandom,
      devRandom: devRandom,
    );
    await _charAuthData!.write(CuktechProtocol.cmdSendInfo, withoutResponse: true);
    final rdy2 = await _authDataQ.take(timeout: const Duration(seconds: 3));
    if (rdy2 == null || !MiotCrypto.constantTimeEquals(rdy2, CuktechProtocol.rcvRdy)) {
      return false;
    }
    await _charAuthData!.write([0x01, 0x00, ...appHmac], withoutResponse: true);
    await _authDataQ.take(timeout: const Duration(seconds: 2));

    // Round 2 challenge-response (Phase 6 in controller.py)
    final phase6Deadline = DateTime.now().add(const Duration(seconds: 4));
    Uint8List? secondResp;
    while (DateTime.now().isBefore(phase6Deadline)) {
      final d = await _authDataQ.take(timeout: const Duration(milliseconds: 900));
      if (d == null) break;
      if (d.length >= 3 && d[2] == 0x0D) {
        await _charAuthData!.write(CuktechProtocol.rcvAck, withoutResponse: true);
      } else if (d.length >= 3 && d[2] == 0x0C) {
        secondResp = d;
        await _charAuthData!.write(CuktechProtocol.rcvAck, withoutResponse: true);
        await _charAuthData!.write(CuktechProtocol.cmdSendInfo, withoutResponse: true);
      } else if (MiotCrypto.constantTimeEquals(d, CuktechProtocol.rcvRdy) ||
          MiotCrypto.constantTimeEquals(d, CuktechProtocol.rcvOk)) {
        break;
      }
    }
    if (secondResp != null && secondResp.length > 3) {
      await _charAuthData!.write(
        [0x01, 0x00, 0x0C, ...secondResp.sublist(3)],
        withoutResponse: true,
      );
      await _authDataQ.take(timeout: const Duration(seconds: 2));
    }

    onLog('CRYPTO', '[5/5] Chờ kết quả đăng nhập (0x21)...');
    final authResult = await _authCtrlQ.take(timeout: const Duration(seconds: 5));
    if (authResult == null || authResult.isEmpty) {
      onLog('ERR', 'Timeout chờ kết quả xác thực trên 0x0010.');
      return false;
    }
    final statusByte = authResult[0];
    if (statusByte == 0x21 || statusByte == 0x11) {
      await _setupCommandChannel();
      return true;
    }
    onLog('ERR', 'Thiết bị từ chối đăng nhập: code=0x${statusByte.toRadixString(16)}');
    return false;
  }

  Future<Uint8List?> _recvAuthResponse() async {
    final data = await _authDataQ.take(timeout: const Duration(seconds: 3));
    if (data == null || data.length < 4) return null;
    if (data[2] == 0x02) {
      await _charAuthData!.write(CuktechProtocol.rcvAck, withoutResponse: true);
      return Uint8List.sublistView(data, 4);
    } else if (data[2] == 0x00 && data.length >= 6) {
      final count = (data[4] | (data[5] << 8)).clamp(0, 100);
      await _charAuthData!.write(CuktechProtocol.rcvRdy, withoutResponse: true);
      final builder = BytesBuilder(copy: false);
      for (var i = 0; i < count; i++) {
        final frame = await _authDataQ.take(timeout: const Duration(seconds: 3));
        if (frame == null || frame.length <= 2) break;
        builder.add(frame.sublist(2));
      }
      await _charAuthData!.write(CuktechProtocol.rcvOk, withoutResponse: true);
      return builder.toBytes();
    }
    return null;
  }

  Future<void> _setupCommandChannel() async {
    _sendIt = 0;
    _devItHi = 0;
    _lastDevItLo = 0;
    _miotSeq = 1;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _drainPendingCmdRecv();

    // Drain initial post-auth push burst and store inline frames
    _initPushFrames.clear();
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    for (var i = 0; i < 40 && DateTime.now().isBefore(deadline); i++) {
      final d = await _cmdRecvQ.take(timeout: const Duration(milliseconds: 600));
      if (d == null || d.length < 4) break;
      if (d[2] == 0x02) {
        _initPushFrames.add(d);
        await _charCmdRecv!.write(CuktechProtocol.rcvAck, withoutResponse: true);
      } else if (d[2] == 0x00 && d.length >= 6) {
        final count = (d[4] | (d[5] << 8)).clamp(0, 100);
        await _charCmdRecv!.write(CuktechProtocol.rcvRdy, withoutResponse: true);
        for (var j = 0; j < count; j++) {
          await _cmdRecvQ.take(timeout: const Duration(seconds: 2));
        }
        await _charCmdRecv!.write(CuktechProtocol.rcvOk, withoutResponse: true);
      }
    }
  }

  Future<void> _drainPendingCmdRecv() async {
    while (true) {
      final d = await _cmdRecvQ.take(timeout: const Duration(milliseconds: 10));
      if (d == null) break;
      if (d.length >= 4 && d[2] == 0x02) {
        await _charCmdRecv?.write(CuktechProtocol.rcvAck, withoutResponse: true);
      }
    }
  }

  Uint8List _encrypt(Uint8List plaintext) {
    final keys = _sessionKeys!;
    final nonce = MiotCrypto.buildNonce(keys.appIv, _sendIt);
    final ct = MiotCrypto.aesCcmEncrypt(
      key: keys.appKey,
      nonce: nonce,
      plaintext: plaintext,
      tagLen: 4,
    );
    final itLo = _sendIt & 0xFF;
    final itHi = (_sendIt >> 8) & 0xFF;
    _sendIt++;
    _txCount++;
    return Uint8List.fromList([itLo, itHi, ...ct]);
  }

  Uint8List? _decrypt(Uint8List data) {
    if (data.length < 6 || _sessionKeys == null) return null;
    final keys = _sessionKeys!;
    final itLo = (data[0] & 0xFF) | ((data[1] & 0xFF) << 8);
    if (itLo < _lastDevItLo && (_lastDevItLo - itLo) > 32768) {
      _devItHi += 1;
    }
    _lastDevItLo = itLo;
    final fullIt = (_devItHi << 16) | itLo;
    final nonce = MiotCrypto.buildNonce(keys.devIv, fullIt);
    try {
      final pt = MiotCrypto.aesCcmDecrypt(
        key: keys.devKey,
        nonce: nonce,
        ciphertextWithTag: Uint8List.sublistView(data, 2),
        tagLen: 4,
      );
      _decryptOk++;
      _consecutiveDecryptFail = 0;
      _rxCount++;
      return pt;
    } catch (e) {
      _decryptFail++;
      _consecutiveDecryptFail++;
      onLog('WARN', 'AES-CCM giải mã lỗi (#$_consecutiveDecryptFail): $e');
      return null;
    }
  }

  Future<bool> _sendEncrypted(Uint8List plaintext) async {
    if (_charCmdSend == null || !_authenticated) return false;
    _cmdSendQ.clear();
    final encrypted = _encrypt(plaintext);

    await _charCmdSend!.write(
      CuktechProtocol.cmdWriteHeader1Frame,
      withoutResponse: true,
    );
    final rdy = await _cmdSendQ.take(timeout: const Duration(seconds: 3));
    if (rdy == null || !MiotCrypto.constantTimeEquals(rdy, CuktechProtocol.rcvRdy)) {
      onLog('WARN', 'CMD_SEND không nhận được RCV_RDY');
      return false;
    }

    await _charCmdSend!.write([0x01, 0x00, ...encrypted], withoutResponse: true);
    final ok = await _cmdSendQ.take(timeout: const Duration(seconds: 3));
    if (ok == null || !MiotCrypto.constantTimeEquals(ok, CuktechProtocol.rcvOk)) {
      onLog('WARN', 'CMD_SEND không nhận được RCV_OK');
      return false;
    }
    return true;
  }

  Future<DecodedMiotFrame?> sendMiotCommand({
    required int siid,
    required int piid,
    int? value,
  }) {
    return _withCommandMutex(() async {
      if (!_authenticated || _charCmdRecv == null) return null;
      await _drainPendingCmdRecv();

      final seq = _miotSeq;
      _miotSeq = (_miotSeq + 1) & 0xFF;
      final tlv = CuktechProtocol.buildMiotTlv(
        seq: seq,
        siid: siid,
        piid: piid,
        value: value,
      );
      if (!await _sendEncrypted(tlv)) return null;

      final isSet = value != null;
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      var gotAck = false;

      while (DateTime.now().isBefore(deadline)) {
        final raw = await _cmdRecvQ.take(timeout: const Duration(milliseconds: 1800));
        if (raw == null || raw.length < 4) {
          if (gotAck) break;
          continue;
        }
        final pt = await _decodeNotifyPacket(raw);
        if (pt == null) continue;
        final frame = CuktechProtocol.parseMiotFrame(pt);
        if (frame == null) continue;

        if (isSet) {
          if (frame.opcode == 0x01 && frame.siid == siid && frame.piid == piid) {
            gotAck = true;
            // Short wait for optional Result 0x04 echo
            final echoDeadline = DateTime.now().add(const Duration(milliseconds: 250));
            while (DateTime.now().isBefore(echoDeadline)) {
              final r2 = await _cmdRecvQ.take(timeout: const Duration(milliseconds: 200));
              if (r2 == null) break;
              final pt2 = await _decodeNotifyPacket(r2);
              if (pt2 == null) continue;
              final f2 = CuktechProtocol.parseMiotFrame(pt2);
              if (f2 == null) continue;
              if (f2.opcode == 0x04 && f2.siid == siid && f2.piid == piid) {
                return f2;
              }
              if (f2.opcode == 0x04) {
                _dispatchPushFrame(f2);
              }
            }
            return frame;
          } else if (frame.opcode == 0x04 && frame.siid == siid && frame.piid == piid) {
            return frame;
          } else if (frame.opcode == 0x04) {
            _dispatchPushFrame(frame);
          }
        } else {
          if (frame.opcode == 0x03 && frame.siid == siid && frame.piid == piid) {
            if (frame.errorCode != 0) return null;
            return frame;
          } else if (frame.opcode == 0x04) {
            _dispatchPushFrame(frame);
          }
        }
      }

      if (isSet && gotAck) {
        return DecodedMiotFrame(
          seq: seq,
          opcode: 0x01,
          siid: siid,
          piid: piid,
          errorCode: 0,
          intValue: value,
          plaintext: Uint8List(0),
        );
      }
      return null;
    });
  }

  Future<Uint8List?> _decodeNotifyPacket(Uint8List raw) async {
    if (raw.length < 4 || _charCmdRecv == null) return null;
    if (raw[2] == 0x02) {
      await _charCmdRecv!.write(CuktechProtocol.rcvAck, withoutResponse: true);
      return _decrypt(Uint8List.sublistView(raw, 4));
    } else if (raw[2] == 0x00 && raw.length >= 6) {
      final count = (raw[4] | (raw[5] << 8)).clamp(0, 100);
      await _charCmdRecv!.write(CuktechProtocol.rcvRdy, withoutResponse: true);
      final builder = BytesBuilder(copy: false);
      for (var i = 0; i < count; i++) {
        final f = await _cmdRecvQ.take(timeout: const Duration(seconds: 2));
        if (f == null || f.length <= 2) break;
        builder.add(f.sublist(2));
      }
      await _charCmdRecv!.write(CuktechProtocol.rcvOk, withoutResponse: true);
      return _decrypt(builder.toBytes());
    }
    return null;
  }

  Future<void> _tryProcessInlineFrame(Uint8List raw) async {
    final pt = await _decodeNotifyPacket(raw);
    if (pt == null) return;
    final frame = CuktechProtocol.parseMiotFrame(pt);
    if (frame != null && frame.opcode == 0x04) {
      _dispatchPushFrame(frame);
    }
  }

  void _dispatchPushFrame(DecodedMiotFrame frame) {
    _lastPushMs = DateTime.now().millisecondsSinceEpoch;
    if (frame.piid == CuktechProtocol.piidC1C2Protocol && frame.intValue != null) {
      final val32 = frame.intValue! & 0xFFFFFFFF;
      final c1 = (val32 >> 24) & 0xFF;
      final c2 = (val32 >> 8) & 0xFF;
      if (c1 > 0) _hwProtocols[1] = c1;
      if (c2 > 0) _hwProtocols[2] = c2;
      final caps = CuktechProtocol.decodePdoCaps(val32, 1, 2);
      onHwProtocolUpdate(1, _hwProtocols[1] ?? c1, caps[1]?.powerW);
      onHwProtocolUpdate(2, _hwProtocols[2] ?? c2, caps[2]?.powerW);
      return;
    }
    if (frame.piid == CuktechProtocol.piidC3AProtocol && frame.intValue != null) {
      final val32 = frame.intValue! & 0xFFFFFFFF;
      final c3 = (val32 >> 24) & 0xFF;
      final a = (val32 >> 8) & 0xFF;
      if (c3 > 0) _hwProtocols[3] = c3;
      if (a > 0) _hwProtocols[4] = a;
      final caps = CuktechProtocol.decodePdoCaps(val32, 3, 4);
      onHwProtocolUpdate(3, _hwProtocols[3] ?? c3, caps[3]?.powerW);
      onHwProtocolUpdate(4, _hwProtocols[4] ?? a, caps[4]?.powerW);
      return;
    }
    if (frame.piid >= 1 && frame.piid <= 4) {
      final decoded = CuktechProtocol.decodePortTelemetry(
        frame.piid,
        frame.plaintext,
        hwProtocol: _hwProtocols[frame.piid],
      );
      if (decoded != null) {
        onPortUpdate(frame.piid, decoded);
      }
    }
  }

  void _startLoops() {
    _mainLoopTimer?.cancel();
    _settingsRefreshTimer?.cancel();

    var tick = 0;
    _mainLoopTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (!_authenticated || _disconnectRequested) return;
      tick++;

      // Drain unsolicited BLE pushes when idle
      while (true) {
        final raw = await _cmdRecvQ.take(timeout: const Duration(milliseconds: 10));
        if (raw == null) break;
        await _tryProcessInlineFrame(raw);
      }

      if (_consecutiveDecryptFail >= 3) {
        onLog('ERR', 'Giải mã thất bại liên tiếp, reset kết nối BLE...');
        _handleLinkLost();
        return;
      }

      // Poll C3 and USB-A every 3s (firmware never pushes spontaneous frames for C3/A)
      if (tick % 6 == 0) {
        await verifyPort(3);
        await verifyPort(4);
      }

      // Keepalive + RSSI every 10s
      if (tick % 20 == 0) {
        try {
          await _charCmdRecv?.write(
            CuktechProtocol.keepalivePayload,
            withoutResponse: true,
          );
          if (_device != null) {
            _rssi = await _device!.readRssi();
          }
          _emitQuality();
        } catch (_) {}
      }
    });

    _settingsRefreshTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (_authenticated && !_disconnectRequested) {
        refreshAllSettings();
      }
    });
  }

  Future<void> verifyPort(int portId) async {
    final now = DateTime.now();
    final prev = _lastC3APoll[portId];
    if (prev != null && now.difference(prev).inMilliseconds < 800) return;
    _lastC3APoll[portId] = now;

    final resp = await sendMiotCommand(
      siid: CuktechProtocol.siidCharger,
      piid: portId,
    );
    if (resp != null && resp.plaintext.isNotEmpty) {
      final decoded = CuktechProtocol.decodePortTelemetry(
        portId,
        resp.plaintext,
        hwProtocol: _hwProtocols[portId],
      );
      if (decoded != null) {
        onPortUpdate(portId, decoded);
      }
    }
  }

  Future<void> refreshAllSettings({String? model, String? firmware}) async {
    final map = <int, int>{};
    for (final piid in CuktechProtocol.readableSettingsPiids) {
      if (!_authenticated) break;
      final res = await sendMiotCommand(
        siid: CuktechProtocol.siidCharger,
        piid: piid,
      );
      if (res != null && res.intValue != null) {
        map[piid] = res.intValue!;
        if (piid == CuktechProtocol.piidC1C2Protocol) {
          final v = res.intValue! & 0xFFFFFFFF;
          final c1 = (v >> 24) & 0xFF;
          final c2 = (v >> 8) & 0xFF;
          if (c1 > 0) _hwProtocols[1] = c1;
          if (c2 > 0) _hwProtocols[2] = c2;
        } else if (piid == CuktechProtocol.piidC3AProtocol) {
          final v = res.intValue! & 0xFFFFFFFF;
          final c3 = (v >> 24) & 0xFF;
          final a = (v >> 8) & 0xFF;
          if (c3 > 0) _hwProtocols[3] = c3;
          if (a > 0) _hwProtocols[4] = a;
        }
      }
    }
    if (map.isNotEmpty) {
      onSettingsRead(map, model: model, firmware: firmware);
    }
  }

  Future<bool> setProperty(int piid, int value) async {
    final res = await sendMiotCommand(
      siid: CuktechProtocol.siidCharger,
      piid: piid,
      value: value,
    );
    return res != null;
  }

  Future<int?> setPortEnabled(int portId, bool enabled, int fallbackMask) async {
    final currentResp = await sendMiotCommand(
      siid: CuktechProtocol.siidCharger,
      piid: CuktechProtocol.piidPortCtl,
    );
    final baseMask = currentResp?.intValue ?? fallbackMask;
    final bit = 1 << (portId - 1);
    final newMask = enabled ? (baseMask | bit) : (baseMask & ~bit);
    final res = await sendMiotCommand(
      siid: CuktechProtocol.siidCharger,
      piid: CuktechProtocol.piidPortCtl,
      value: newMask,
    );
    if (res == null) return null;
    return res.intValue ?? newMask;
  }

  Future<bool> softResetPorts({int restoreMask = 0x0F}) async {
    onLog('BLE', 'Soft Port Reset: ghi PIID 16 = 0x00 -> 0x${restoreMask.toRadixString(16)}');
    final offOk = await setProperty(CuktechProtocol.piidPortCtl, 0x00);
    if (!offOk) return false;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final onOk = await setProperty(CuktechProtocol.piidPortCtl, restoreMask);
    return onOk;
  }

  void _handleLinkLost() {
    _connected = false;
    _authenticated = false;
    _reconnectCount++;
    _mainLoopTimer?.cancel();
    _settingsRefreshTimer?.cancel();
    _emitQuality();
    onConnectionChanged(false, false, 'Mất kết nối BLE');
  }

  Future<void> disconnect({bool userInitiated = true}) async {
    if (userInitiated) _disconnectRequested = true;
    _mainLoopTimer?.cancel();
    _settingsRefreshTimer?.cancel();
    _connected = false;
    _authenticated = false;
    _connectedAtMs = null;

    for (final s in _subs) {
      try {
        await s.cancel();
      } catch (_) {}
    }
    _subs.clear();

    for (final c in [
      _charAuthCtrl,
      _charAuthData,
      _charCmdSend,
      _charCmdRecv,
      _charDeviceInfo,
    ]) {
      try {
        if (c != null && _device != null) {
          await c.setNotifyValue(false);
        }
      } catch (_) {}
    }

    try {
      await _device?.disconnect();
    } catch (_) {}
    _device = null;

    _authCtrlQ.cancelAll();
    _authDataQ.cancelAll();
    _cmdSendQ.cancelAll();
    _cmdRecvQ.cancelAll();
    _devInfoQ.cancelAll();
    _emitQuality();
    if (userInitiated) {
      onConnectionChanged(false, false, 'Đã ngắt kết nối BLE');
    }
  }
}
