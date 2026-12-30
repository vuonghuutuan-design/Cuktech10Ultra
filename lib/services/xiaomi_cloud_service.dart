import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../models/charger_models.dart';
import '../protocol/miot_crypto.dart';

class XiaomiAccountSession {
  const XiaomiAccountSession({
    required this.userId,
    required this.ssecurity,
    required this.serviceToken,
    required this.region,
  });

  final String userId;
  final String ssecurity;
  final String serviceToken;
  final String region;
}

class QrLoginSession {
  const QrLoginSession({
    required this.loginUrl,
    required this.qrImageUrl,
    required this.lpUrl,
    required this.timeoutSeconds,
    required this.deviceId,
    this.qrImageBytes,
  });

  final String loginUrl;
  final String qrImageUrl;
  final String lpUrl;
  final int timeoutSeconds;
  final String deviceId;
  final Uint8List? qrImageBytes;
}

class TwoFactorChallenge {
  const TwoFactorChallenge({
    required this.notificationUrl,
    required this.contextId,
    required this.cookies,
    required this.hasPhone,
    required this.hasEmail,
    required this.maskedPhone,
    required this.maskedEmail,
    required this.deviceId,
    required this.region,
  });

  final String notificationUrl;
  final String contextId;
  final Map<String, String> cookies;
  final bool hasPhone;
  final bool hasEmail;
  final String maskedPhone;
  final String maskedEmail;
  final String deviceId;
  final String region;
}

sealed class QrPollStatus {
  const QrPollStatus();
}

class QrPollWaiting extends QrPollStatus {
  const QrPollWaiting();
}

class QrPollTimeout extends QrPollStatus {
  const QrPollTimeout();
}

class QrPollRequires2FA extends QrPollStatus {
  const QrPollRequires2FA(this.challenge);
  final TwoFactorChallenge challenge;
}

class QrPollSuccess extends QrPollStatus {
  const QrPollSuccess(this.session);
  final XiaomiAccountSession session;
}

class QrPollError extends QrPollStatus {
  const QrPollError(this.message);
  final String message;
}

sealed class PasswordLoginResult {
  const PasswordLoginResult();
}

class PasswordLoginSuccess extends PasswordLoginResult {
  const PasswordLoginSuccess(this.session);
  final XiaomiAccountSession session;
}

class PasswordLoginRequires2FA extends PasswordLoginResult {
  const PasswordLoginRequires2FA(this.challenge);
  final TwoFactorChallenge challenge;
}

class PasswordLoginError extends PasswordLoginResult {
  const PasswordLoginError(this.message);
  final String message;
}

class CloudDiscoveredDevice {
  const CloudDiscoveredDevice({
    required this.did,
    required this.name,
    required this.model,
    required this.mac,
    required this.tokenHex,
    required this.bleKeyHex,
    required this.region,
  });

  final String did;
  final String name;
  final String model;
  final String mac;
  final String tokenHex;
  final String bleKeyHex;
  final String region;

  bool get isCuktech10Ultra =>
      model.toLowerCase().contains('ad1204') ||
      model.toLowerCase().contains('cuktech') ||
      name.toLowerCase().contains('cuktech') ||
      name.contains('酷态科');

  bool get hasValidToken =>
      RegExp(r'^[0-9a-fA-F]{24,32}$').hasMatch(tokenHex);

  ChargerDeviceCredential toCredential() => ChargerDeviceCredential(
        id: 'cloud_${did.isNotEmpty ? did : mac}',
        name: name,
        mac: ChargerDeviceCredential.formatMac(mac),
        tokenHex: tokenHex.toLowerCase(),
        bleKeyHex: bleKeyHex.toLowerCase(),
        did: did,
        model: model.isNotEmpty ? model : 'njcuk.fitting.ad1204',
        region: region,
      );
}

class _HttpResp {
  const _HttpResp({
    required this.statusCode,
    required this.body,
    required this.bytes,
    required this.cookies,
    required this.headers,
  });

  final int statusCode;
  final String body;
  final Uint8List bytes;
  final Map<String, String> cookies;
  final Map<String, List<String>> headers;

  String? get location => headers['location']?.firstOrNull;
}

/// Pure-Dart Xiaomi Cloud API client supporting:
/// 1. QR Code Login (`account.xiaomi.com/longPolling/loginUrl`)
/// 2. Email/Phone/ID + Password + SMS/Email 2FA Login
/// 3. Encrypted RC4-drop[1024] queries for Home Devices + BLE BeaconKey
/// 4. Parsing exported JSON from `Xiaomi-cloud-tokens-extractor`
class XiaomiCloudService {
  static const List<String> supportedRegions = [
    'cn',
    'sg',
    'tw',
    'us',
    'de',
    'ru',
    'in',
    'i2',
  ];

  static const String _uaBrowser =
      'Mozilla/5.0 (Linux; Android 14; Xiaomi 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  static const String _uaApp =
      'Android-7.1.1-1.0.0-ONEPLUS A3010-136-AAB1020304050607 APP/com.xiaomi.mihome APPV/10.5.201';

  static String getApiBaseUrl(String region) {
    final r = region.trim().toLowerCase();
    if (r.isEmpty || r == 'cn') return 'https://api.io.mi.com/app';
    return 'https://$r.api.io.mi.com/app';
  }

  static String _generateDeviceId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rnd = MiotCrypto.randomBytes(16);
    return List<String>.generate(16, (i) => chars[rnd[i] % chars.length]).join();
  }

  static String _stripPrefix(String text) {
    final t = text.trim();
    if (t.startsWith('&&&START&&&')) {
      return t.substring('&&&START&&&'.length).trim();
    }
    return t;
  }

  // =========================================================================
  // 1. QR CODE LOGIN
  // =========================================================================

  Future<QrLoginSession> startQrLogin() async {
    final deviceId = _generateDeviceId();
    final dc = DateTime.now().millisecondsSinceEpoch;
    final query = {
      '_qrsize': '480',
      'qs': '%3Fsid%3Dxiaomiio%26_json%3Dtrue',
      'callback': 'https://sts.api.io.mi.com/sts',
      '_hasLogo': 'false',
      'sid': 'xiaomiio',
      'serviceParam': '',
      '_locale': 'en_GB',
      '_dc': '$dc',
    };
    final uri = Uri.https('account.xiaomi.com', '/longPolling/loginUrl', query);
    final resp = await _httpRequest(
      uri: uri,
      method: 'GET',
      headers: {
        'User-Agent': _uaBrowser,
        'Cookie': 'deviceId=$deviceId; sdkVersion=3.8.6',
      },
      timeout: const Duration(seconds: 15),
    );
    if (resp.statusCode != 200) {
      throw StateError('Không lấy được mã QR (HTTP ${resp.statusCode})');
    }
    final json = jsonDecode(_stripPrefix(resp.body)) as Map<String, dynamic>;
    final qrUrl = (json['qr'] as String?) ?? '';
    final loginUrl = (json['loginUrl'] as String?) ?? '';
    final lpUrl = (json['lp'] as String?) ?? '';
    final timeout = (json['timeout'] as num?)?.toInt() ?? 300;
    if (qrUrl.isEmpty || lpUrl.isEmpty) {
      throw StateError('Phản hồi QR từ Xiaomi Cloud không hợp lệ');
    }

    Uint8List? qrBytes;
    try {
      final imgResp = await _httpRequest(
        uri: Uri.parse(qrUrl),
        method: 'GET',
        headers: {'User-Agent': _uaBrowser},
        timeout: const Duration(seconds: 15),
      );
      if (imgResp.statusCode == 200 && imgResp.bytes.isNotEmpty) {
        qrBytes = imgResp.bytes;
      }
    } catch (_) {}

    return QrLoginSession(
      loginUrl: loginUrl,
      qrImageUrl: qrUrl,
      lpUrl: lpUrl,
      timeoutSeconds: timeout,
      deviceId: deviceId,
      qrImageBytes: qrBytes,
    );
  }

  Future<QrPollStatus> pollQrLoginOnce(
    QrLoginSession session, {
    String region = 'cn',
  }) async {
    try {
      final resp = await _httpRequest(
        uri: Uri.parse(session.lpUrl),
        method: 'GET',
        headers: {
          'User-Agent': _uaBrowser,
          'Cookie': 'deviceId=${session.deviceId}; sdkVersion=3.8.6',
        },
        timeout: const Duration(seconds: 15),
      );
      if (resp.body.trim().isEmpty) {
        return const QrPollWaiting();
      }
      final json = jsonDecode(_stripPrefix(resp.body)) as Map<String, dynamic>;
      final code = (json['code'] as num?)?.toInt() ?? -1;
      if (code != 0) {
        final desc = (json['desc'] as String?) ?? '';
        if (desc.toLowerCase().contains('timeout')) {
          return const QrPollTimeout();
        }
        return const QrPollWaiting();
      }

      final notificationUrl = (json['notificationUrl'] as String?) ?? '';
      if (notificationUrl.isNotEmpty) {
        final challenge = await _inspect2faChallenge(
          notificationUrl,
          session.deviceId,
          region,
          resp.cookies,
        );
        return QrPollRequires2FA(challenge);
      }

      final userId = json['userId']?.toString() ?? '';
      final ssecurity = (json['ssecurity'] as String?) ?? '';
      final location = (json['location'] as String?) ?? '';
      final passToken = (json['passToken'] as String?) ?? '';
      if (userId.isEmpty || ssecurity.isEmpty || location.isEmpty) {
        return const QrPollError('Thiếu thông tin xác thực từ Xiaomi QR');
      }

      final cookies = Map<String, String>.from(resp.cookies);
      cookies['userId'] = userId;
      if (passToken.isNotEmpty) cookies['passToken'] = passToken;
      final serviceToken = await _completeStsRedirect(
        location,
        session.deviceId,
        cookies,
      );
      if (serviceToken.isEmpty) {
        return const QrPollError('Không lấy được serviceToken từ Xiaomi STS');
      }
      return QrPollSuccess(
        XiaomiAccountSession(
          userId: userId,
          ssecurity: ssecurity,
          serviceToken: serviceToken,
          region: region,
        ),
      );
    } on TimeoutException {
      return const QrPollWaiting();
    } on SocketException {
      return const QrPollWaiting();
    } catch (e) {
      return QrPollError('Lỗi kiểm tra QR: $e');
    }
  }

  // =========================================================================
  // 2. PASSWORD + 2FA LOGIN
  // =========================================================================

  Future<PasswordLoginResult> loginWithPassword({
    required String username,
    required String password,
    String region = 'cn',
  }) async {
    try {
      final deviceId = _generateDeviceId();
      final cookies = <String, String>{
        'deviceId': deviceId,
        'sdkVersion': 'accountsdk-18.8.15',
        'userId': username.trim(),
      };

      final step1Resp = await _httpRequest(
        uri: Uri.https('account.xiaomi.com', '/pass/serviceLogin', {
          '_json': 'true',
          'sid': 'xiaomiio',
          '_locale': 'en_US',
        }),
        method: 'GET',
        headers: {
          'User-Agent': _uaApp,
          'Cookie': _formatCookies(cookies),
        },
      );
      cookies.addAll(step1Resp.cookies);
      final step1Json =
          jsonDecode(_stripPrefix(step1Resp.body)) as Map<String, dynamic>;
      final sign = (step1Json['_sign'] as String?) ?? '';
      final qs = (step1Json['qs'] as String?) ?? '%3Fsid%3Dxiaomiio%26_json%3Dtrue';
      final callback =
          (step1Json['callback'] as String?) ?? 'https://sts.api.io.mi.com/sts';

      final md5Hash = md5.convert(utf8.encode(password)).toString().toUpperCase();
      final form = <String, String>{
        '_json': 'true',
        'callback': callback,
        'sid': 'xiaomiio',
        'qs': qs,
        '_sign': sign,
        'user': username.trim(),
        'hash': md5Hash,
        'cc': '',
        '_locale': 'en_US',
      };

      final step2Resp = await _httpRequest(
        uri: Uri.https('account.xiaomi.com', '/pass/serviceLoginAuth2'),
        method: 'POST',
        headers: {
          'User-Agent': _uaApp,
          'Content-Type': 'application/x-www-form-urlencoded',
          'Cookie': _formatCookies(cookies),
        },
        body: _encodeForm(form),
        followRedirects: false,
      );
      cookies.addAll(step2Resp.cookies);
      final step2Json =
          jsonDecode(_stripPrefix(step2Resp.body)) as Map<String, dynamic>;

      final captchaUrl = (step2Json['captchaUrl'] as String?) ?? '';
      if (captchaUrl.isNotEmpty) {
        return const PasswordLoginError(
          'Tài khoản yêu cầu Captcha. Vui lòng dùng đăng nhập bằng Mã QR Mi Home!',
        );
      }

      final notificationUrl = (step2Json['notificationUrl'] as String?) ?? '';
      if (notificationUrl.isNotEmpty) {
        final fullUrl = notificationUrl.startsWith('http')
            ? notificationUrl
            : 'https://account.xiaomi.com$notificationUrl';
        final challenge = await _inspect2faChallenge(
          fullUrl,
          deviceId,
          region,
          cookies,
        );
        return PasswordLoginRequires2FA(challenge);
      }

      final code = (step2Json['code'] as num?)?.toInt() ?? -1;
      final ssecurity = (step2Json['ssecurity'] as String?) ?? '';
      final userId = step2Json['userId']?.toString() ?? '';
      final location = (step2Json['location'] as String?) ?? '';
      if (code != 0 || ssecurity.isEmpty || location.isEmpty) {
        final desc = (step2Json['description'] as String?) ??
            (step2Json['desc'] as String?) ??
            'Sai tài khoản hoặc mật khẩu (code=$code)';
        return PasswordLoginError(desc);
      }

      final serviceToken =
          await _completeStsRedirect(location, deviceId, cookies);
      if (serviceToken.isEmpty) {
        return const PasswordLoginError('Không lấy được serviceToken');
      }

      return PasswordLoginSuccess(
        XiaomiAccountSession(
          userId: userId,
          ssecurity: ssecurity,
          serviceToken: serviceToken,
          region: region,
        ),
      );
    } catch (e) {
      return PasswordLoginError('Lỗi đăng nhập: $e');
    }
  }

  Future<TwoFactorChallenge> _inspect2faChallenge(
    String notificationUrl,
    String deviceId,
    String region,
    Map<String, String> initialCookies,
  ) async {
    final cookies = Map<String, String>.from(initialCookies);
    cookies['deviceId'] = deviceId;
    final parsed = Uri.tryParse(notificationUrl);
    final contextId = parsed?.queryParameters['context'] ?? '';
    var hasPhone = true;
    var hasEmail = false;
    var maskedPhone = '';
    var maskedEmail = '';

    try {
      final notifResp = await _httpRequest(
        uri: Uri.parse(notificationUrl),
        method: 'GET',
        headers: {
          'User-Agent': _uaBrowser,
          'Cookie': _formatCookies(cookies),
        },
        followRedirects: true,
      );
      cookies.addAll(notifResp.cookies);

      if (contextId.isNotEmpty) {
        final listResp = await _httpRequest(
          uri: Uri.https('account.xiaomi.com', '/identity/list', {
            'sid': 'xiaomiio',
            'ticketType': '',
            '_json': 'true',
            'context': contextId,
            '_locale': 'en_US',
          }),
          method: 'GET',
          headers: {
            'User-Agent': _uaBrowser,
            'Cookie': _formatCookies(cookies),
          },
        );
        cookies.addAll(listResp.cookies);
        final listJson =
            jsonDecode(_stripPrefix(listResp.body)) as Map<String, dynamic>;
        maskedPhone = (listJson['maskedPhone'] as String?) ?? '';
        maskedEmail = (listJson['maskedEmail'] as String?) ?? '';
        hasPhone = maskedPhone.isNotEmpty;
        hasEmail = maskedEmail.isNotEmpty;
      }
    } catch (_) {}

    return TwoFactorChallenge(
      notificationUrl: notificationUrl,
      contextId: contextId,
      cookies: cookies,
      hasPhone: hasPhone || !hasEmail,
      hasEmail: hasEmail,
      maskedPhone: maskedPhone,
      maskedEmail: maskedEmail,
      deviceId: deviceId,
      region: region,
    );
  }

  Future<void> send2faCode(
    TwoFactorChallenge challenge, {
    bool useEmail = false,
  }) async {
    final path = useEmail
        ? '/identity/auth/sendEmailTicket'
        : '/identity/auth/sendPhoneTicket';
    final cookies = Map<String, String>.from(challenge.cookies);
    final resp = await _httpRequest(
      uri: Uri.https('account.xiaomi.com', path, {
        '_dc': '${DateTime.now().millisecondsSinceEpoch}',
      }),
      method: 'POST',
      headers: {
        'User-Agent': _uaBrowser,
        'Content-Type': 'application/x-www-form-urlencoded',
        'Cookie': _formatCookies(cookies),
      },
      body: _encodeForm({
        'retry': '0',
        'ick': cookies['ick'] ?? '',
        '_json': 'true',
        'context': challenge.contextId,
        '_locale': 'en_US',
      }),
    );
    final json = jsonDecode(_stripPrefix(resp.body)) as Map<String, dynamic>;
    final code = (json['code'] as num?)?.toInt() ?? -1;
    if (code != 0) {
      final msg = (json['tips'] as String?) ??
          (json['desc'] as String?) ??
          'Gửi mã OTP thất bại (code=$code)';
      throw StateError(msg);
    }
  }

  Future<PasswordLoginResult> verify2faCode(
    TwoFactorChallenge challenge,
    String otpCode, {
    bool useEmail = false,
  }) async {
    try {
      final path =
          useEmail ? '/identity/auth/verifyEmail' : '/identity/auth/verifyPhone';
      final cookies = Map<String, String>.from(challenge.cookies);
      final resp = await _httpRequest(
        uri: Uri.https('account.xiaomi.com', path, {
          '_dc': '${DateTime.now().millisecondsSinceEpoch}',
        }),
        method: 'POST',
        headers: {
          'User-Agent': _uaApp,
          'Content-Type': 'application/x-www-form-urlencoded',
          'Cookie': _formatCookies(cookies),
        },
        body: _encodeForm({
          '_flag': useEmail ? '8' : '4',
          'ticket': otpCode.trim(),
          'trust': 'true',
          '_json': 'true',
          'ick': cookies['ick'] ?? '',
          'context': challenge.contextId,
          '_locale': 'en_US',
        }),
      );
      cookies.addAll(resp.cookies);
      final json = jsonDecode(_stripPrefix(resp.body)) as Map<String, dynamic>;
      final code = (json['code'] as num?)?.toInt() ?? -1;
      var finishLoc = (json['location'] as String?) ?? resp.location ?? '';
      if (finishLoc.isEmpty) {
        final match = RegExp(
          r'https://account\.xiaomi\.com/identity/result/check\?[^"\x27]+',
        ).firstMatch(resp.body);
        finishLoc = match?.group(0) ?? '';
      }
      if (code != 0 && finishLoc.isEmpty) {
        final msg = (json['tips'] as String?) ??
            (json['desc'] as String?) ??
            'Mã xác minh không hợp lệ (code=$code)';
        return PasswordLoginError(msg);
      }
      if (finishLoc.isEmpty) {
        finishLoc =
            'https://account.xiaomi.com/identity/result/check?sid=xiaomiio&context=${Uri.encodeQueryComponent(challenge.contextId)}&_locale=en_US';
      }

      var currentUrl = finishLoc.startsWith('http')
          ? finishLoc
          : 'https://account.xiaomi.com$finishLoc';
      var ssecurity = '';
      var serviceToken = cookies['serviceToken'] ?? '';
      var userId = cookies['userId'] ?? '';

      if (currentUrl.contains('identity/result/check')) {
        final checkResp = await _httpRequest(
          uri: Uri.parse(currentUrl),
          method: 'GET',
          headers: {
            'User-Agent': _uaApp,
            'Cookie': _formatCookies(cookies),
          },
          followRedirects: false,
        );
        cookies.addAll(checkResp.cookies);
        if ((checkResp.location ?? '').isNotEmpty) {
          currentUrl = Uri.parse(currentUrl).resolve(checkResp.location!).toString();
        }
      }

      var endResp = await _httpRequest(
        uri: Uri.parse(currentUrl),
        method: 'GET',
        headers: {
          'User-Agent': _uaApp,
          'Cookie': _formatCookies(cookies),
        },
        followRedirects: false,
      );
      cookies.addAll(endResp.cookies);
      if (endResp.statusCode == 200 && endResp.body.contains('Xiaomi Account - Tips')) {
        endResp = await _httpRequest(
          uri: Uri.parse(currentUrl),
          method: 'GET',
          headers: {
            'User-Agent': _uaApp,
            'Cookie': _formatCookies(cookies),
          },
          followRedirects: false,
        );
        cookies.addAll(endResp.cookies);
      }

      final pragma = endResp.headers['extension-pragma']?.firstOrNull;
      if (pragma != null && pragma.isNotEmpty) {
        try {
          final pJson = jsonDecode(pragma) as Map<String, dynamic>;
          ssecurity = (pJson['ssecurity'] as String?) ?? ssecurity;
        } catch (_) {}
      }
      if (ssecurity.isEmpty && endResp.body.contains('ssecurity')) {
        try {
          final bJson = jsonDecode(_stripPrefix(endResp.body)) as Map<String, dynamic>;
          ssecurity = (bJson['ssecurity'] as String?) ?? ssecurity;
          userId = bJson['userId']?.toString() ?? userId;
        } catch (_) {}
      }

      var stsUrl = endResp.location ?? '';
      if (stsUrl.isEmpty && endResp.body.contains('https://sts.api.io.mi.com/sts')) {
        final idx = endResp.body.indexOf('https://sts.api.io.mi.com/sts');
        final endIdx = endResp.body.indexOf('"', idx);
        stsUrl = endIdx > idx
            ? endResp.body.substring(idx, endIdx)
            : endResp.body.substring(idx);
      }
      if (stsUrl.isNotEmpty) {
        final resolvedSts = Uri.parse(currentUrl).resolve(stsUrl);
        final stsResp = await _httpRequest(
          uri: resolvedSts,
          method: 'GET',
          headers: {
            'User-Agent': _uaApp,
            'Cookie': _formatCookies(cookies),
          },
          followRedirects: true,
        );
        cookies.addAll(stsResp.cookies);
        serviceToken = stsResp.cookies['serviceToken'] ?? serviceToken;
        userId = stsResp.cookies['userId'] ?? userId;
      }

      if (userId.isEmpty) userId = cookies['cUserId'] ?? '';
      if (userId.isNotEmpty && ssecurity.isNotEmpty && serviceToken.isNotEmpty) {
        return PasswordLoginSuccess(
          XiaomiAccountSession(
            userId: userId,
            ssecurity: ssecurity,
            serviceToken: serviceToken,
            region: challenge.region,
          ),
        );
      }
      return const PasswordLoginError(
        'Xác minh 2FA xong nhưng không trích xuất đủ token. Hãy thử đăng nhập bằng Mã QR Mi Home!',
      );
    } catch (e) {
      return PasswordLoginError('Lỗi xác minh 2FA: $e');
    }
  }

  Future<String> _completeStsRedirect(
    String location,
    String deviceId,
    Map<String, String> cookiesIn,
  ) async {
    final cookies = Map<String, String>.from(cookiesIn);
    cookies['deviceId'] = deviceId;
    final resp = await _httpRequest(
      uri: Uri.parse(location),
      method: 'GET',
      headers: {
        'User-Agent': _uaApp,
        'Content-Type': 'application/x-www-form-urlencoded',
        'Cookie': _formatCookies(cookies),
      },
      followRedirects: true,
    );
    return resp.cookies['serviceToken'] ?? cookies['serviceToken'] ?? '';
  }

  // =========================================================================
  // 3. ENCRYPTED MI CLOUD DEVICE + BEACONKEY DISCOVERY
  // =========================================================================

  Future<List<CloudDiscoveredDevice>> fetchDevicesAndBleKeys(
    XiaomiAccountSession session, {
    bool scanFallbackRegions = true,
  }) async {
    final primary = session.region.isEmpty ? 'cn' : session.region.toLowerCase();
    final regions = scanFallbackRegions
        ? [primary, ...supportedRegions.where((r) => r != primary)]
        : [primary];

    final found = <CloudDiscoveredDevice>[];
    final seen = <String>{};

    for (final region in regions) {
      final list = await _fetchRegionDevices(session, region);
      for (final dev in list) {
        final key = '${dev.did}_${dev.mac}';
        if (seen.add(key)) {
          found.add(dev);
        }
      }
      if (found.any((d) => d.isCuktech10Ultra && d.hasValidToken)) {
        break;
      }
    }

    found.sort((a, b) {
      final scoreA = (a.isCuktech10Ultra ? 2 : 0) + (a.hasValidToken ? 1 : 0);
      final scoreB = (b.isCuktech10Ultra ? 2 : 0) + (b.hasValidToken ? 1 : 0);
      return scoreB.compareTo(scoreA);
    });
    return found;
  }

  Future<List<CloudDiscoveredDevice>> _fetchRegionDevices(
    XiaomiAccountSession session,
    String region,
  ) async {
    final rawMap = <String, Map<String, dynamic>>{};

    try {
      final homeResp = await _apiPostEncrypted(
        session: session,
        region: region,
        uriPath: '/v2/homeroom/gethome',
        dataObj: {
          'fg': true,
          'fetch_share': true,
          'fetch_share_dev': true,
          'limit': 300,
          'app_ver': 7,
        },
      );
      final homeList =
          (homeResp?['result'] as Map<String, dynamic>?)?['homelist'] as List<dynamic>? ??
              [];
      for (final item in homeList.whereType<Map<String, dynamic>>()) {
        final homeId = item['id'];
        final ownerUid = item['uid'] ?? session.userId;
        if (homeId == null) continue;
        final devResp = await _apiPostEncrypted(
          session: session,
          region: region,
          uriPath: '/v2/home/home_device_list',
          dataObj: {
            'home_owner': int.tryParse(ownerUid.toString()) ?? ownerUid,
            'home_id': int.tryParse(homeId.toString()) ?? homeId,
            'limit': 200,
            'get_split_device': true,
            'support_smart_home': true,
          },
        );
        final res = devResp?['result'] as Map<String, dynamic>?;
        final devInfo =
            (res?['device_info'] as List<dynamic>?) ?? (res?['list'] as List<dynamic>?) ?? [];
        for (final d in devInfo.whereType<Map<String, dynamic>>()) {
          final did = d['did']?.toString() ?? '';
          if (did.isNotEmpty) rawMap[did] = d;
        }
      }
    } catch (_) {}

    try {
      final listResp = await _apiPostEncrypted(
        session: session,
        region: region,
        uriPath: '/home/device_list',
        dataObj: {
          'getVirtualModel': true,
          'getHuamiDevices': 1,
          'get_split_device': false,
          'support_smart_home': true,
        },
      );
      final res = listResp?['result'] as Map<String, dynamic>?;
      final arr =
          (res?['list'] as List<dynamic>?) ?? (res?['device_info'] as List<dynamic>?) ?? [];
      for (final d in arr.whereType<Map<String, dynamic>>()) {
        final did = d['did']?.toString() ?? '';
        if (did.isNotEmpty && !rawMap.containsKey(did)) {
          rawMap[did] = d;
        }
      }
    } catch (_) {}

    final out = <CloudDiscoveredDevice>[];
    for (final entry in rawMap.entries) {
      final did = entry.key;
      final d = entry.value;
      final rawName = d['name']?.toString() ?? 'Mi Device';
      final model = d['model']?.toString() ?? '';
      final mac = ChargerDeviceCredential.formatMac(d['mac']?.toString() ?? '');
      final token = (d['token']?.toString() ?? '').toLowerCase().trim();

      var bleKey = '';
      if (did.startsWith('blt.') ||
          model.toLowerCase().contains('ad1204') ||
          model.toLowerCase().contains('cuktech') ||
          rawName.toLowerCase().contains('cuktech') ||
          rawName.contains('酷态科')) {
        bleKey = await fetchBleBeaconKey(session, region, did);
      }

      final resolvedToken = _pickBestToken([
        token,
        bleKey,
        d['key']?.toString() ?? '',
        d['bindkey']?.toString() ?? '',
        d['beaconkey']?.toString() ?? '',
      ]);

      if (mac.isNotEmpty || resolvedToken.isNotEmpty) {
        final cleanName = rawName
            .replaceAll('酷态科10号超级电能充', 'CUKTECH 10 Ultra')
            .replaceAll('酷态科', 'CUKTECH ')
            .trim();
        out.add(
          CloudDiscoveredDevice(
            did: did,
            name: cleanName.isEmpty ? 'CUKTECH 10 Ultra' : cleanName,
            model: model,
            mac: mac,
            tokenHex: resolvedToken,
            bleKeyHex: bleKey,
            region: region,
          ),
        );
      }
    }
    return out;
  }

  String _pickBestToken(List<String> candidates) {
    final cleaned = candidates.map((e) => e.trim().toLowerCase()).toList();
    for (final c in cleaned) {
      if (RegExp(r'^[0-9a-f]{24}$').hasMatch(c)) return c;
    }
    for (final c in cleaned) {
      if (RegExp(r'^[0-9a-f]{32}$').hasMatch(c)) return c.substring(0, 24);
    }
    return cleaned.firstWhere((e) => e.isNotEmpty, orElse: () => '');
  }

  Future<String> fetchBleBeaconKey(
    XiaomiAccountSession session,
    String region,
    String did,
  ) async {
    try {
      final resp = await _apiPostEncrypted(
        session: session,
        region: region,
        uriPath: '/v2/device/blt_get_beaconkey',
        dataObj: {'did': did, 'pdid': 1},
      );
      final res = resp?['result'] as Map<String, dynamic>?;
      final key = (res?['beaconkey'] ?? res?['key'] ?? '').toString().toLowerCase().trim();
      return key;
    } catch (_) {
      return '';
    }
  }

  Future<Map<String, dynamic>?> _apiPostEncrypted({
    required XiaomiAccountSession session,
    required String region,
    required String uriPath,
    required Map<String, dynamic> dataObj,
  }) async {
    final millis = DateTime.now().millisecondsSinceEpoch;
    final randBytes = MiotCrypto.randomBytes(8);
    final mins = millis ~/ 60000;
    final timeBytes = [
      (mins >> 24) & 0xFF,
      (mins >> 16) & 0xFF,
      (mins >> 8) & 0xFF,
      mins & 0xFF,
    ];
    final nonce = base64Encode([...randBytes, ...timeBytes]);
    final snonce = _signedNonce(session.ssecurity, nonce);
    final snonceKey = Uint8List.fromList(base64Decode(snonce));

    final params = <String, String>{
      'data': jsonEncode(dataObj),
    };
    params['rc4_hash__'] = _generateEncSignature(uriPath, 'POST', snonce, params);
    for (final key in params.keys.toList()) {
      final plainBytes = Uint8List.fromList(utf8.encode(params[key]!));
      params[key] = base64Encode(MiotCrypto.rc4Drop1024(snonceKey, plainBytes));
    }
    params['signature'] = _generateEncSignature(uriPath, 'POST', snonce, params);
    params['_nonce'] = nonce;
    params['ssecurity'] = session.ssecurity;

    final baseUrl = getApiBaseUrl(region);
    final fullUri = Uri.parse('$baseUrl$uriPath').replace(queryParameters: params);

    final cookies = {
      'userId': session.userId,
      'yetAnotherServiceToken': session.serviceToken,
      'serviceToken': session.serviceToken,
      'locale': 'en_GB',
      'timezone': 'GMT+07:00',
      'is_daylight': '0',
      'dst_offset': '0',
      'channel': 'MI_APP_STORE',
    };

    final resp = await _httpRequest(
      uri: fullUri,
      method: 'POST',
      headers: {
        'User-Agent': _uaApp,
        'Accept-Encoding': 'identity',
        'x-xiaomi-protocal-flag-cli': 'PROTOCAL-HTTP2',
        'Content-Type': 'application/x-www-form-urlencoded',
        'MIOT-ENCRYPT-ALGORITHM': 'ENCRYPT-RC4',
        'Cookie': _formatCookies(cookies),
      },
      timeout: const Duration(seconds: 15),
    );
    if (resp.statusCode != 200) return null;
    final trimmed = resp.body.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('{')) {
      return jsonDecode(trimmed) as Map<String, dynamic>;
    }
    final decodedBytes =
        MiotCrypto.rc4Drop1024(snonceKey, Uint8List.fromList(base64Decode(trimmed)));
    return jsonDecode(utf8.decode(decodedBytes)) as Map<String, dynamic>;
  }

  static String _signedNonce(String ssecurityB64, String nonceB64) {
    final ssec = base64Decode(ssecurityB64);
    final nonce = base64Decode(nonceB64);
    final digest = sha256.convert([...ssec, ...nonce]).bytes;
    return base64Encode(digest);
  }

  static String _generateEncSignature(
    String uriPath,
    String method,
    String snonce,
    Map<String, String> params,
  ) {
    final parts = <String>[method.toUpperCase(), uriPath];
    params.forEach((k, v) => parts.add('$k=$v'));
    parts.add(snonce);
    final joined = parts.join('&');
    final digest = sha1.convert(utf8.encode(joined)).bytes;
    return base64Encode(digest);
  }

  // =========================================================================
  // 4. IMPORT FROM TOKEN EXTRACTOR JSON / TEXT
  // =========================================================================

  static List<ChargerDeviceCredential> parseImportedJsonOrText(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return [];

    // Try JSON array or object (output of Xiaomi-cloud-tokens-extractor)
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        final list = <ChargerDeviceCredential>[];
        void scanNode(dynamic node, String region) {
          if (node is List) {
            for (final item in node) {
              scanNode(item, region);
            }
          } else if (node is Map) {
            final server = node['server']?.toString() ?? region;
            if (node.containsKey('homes') && node['homes'] is List) {
              for (final home in node['homes'] as List) {
                scanNode(home, server);
              }
            } else if (node.containsKey('devices') && node['devices'] is List) {
              for (final dev in node['devices'] as List) {
                scanNode(dev, server);
              }
            } else if (node.containsKey('mac') || node.containsKey('token')) {
              final mac = (node['mac'] ?? '').toString();
              final bleData = node['BLE_DATA'] as Map?;
              final beaconKey =
                  (bleData?['beaconkey'] ?? node['ble_key'] ?? node['bleKey'] ?? '')
                      .toString();
              final token = (node['token'] ?? beaconKey).toString();
              if (mac.isNotEmpty || token.isNotEmpty) {
                list.add(
                  ChargerDeviceCredential(
                    id: 'imp_${DateTime.now().microsecondsSinceEpoch}_${list.length}',
                    name: (node['name'] ?? 'CUKTECH 10 Ultra').toString(),
                    mac: ChargerDeviceCredential.formatMac(mac),
                    tokenHex: token.toLowerCase(),
                    bleKeyHex: beaconKey.toLowerCase(),
                    did: (node['did'] ?? '').toString(),
                    model: (node['model'] ?? 'njcuk.fitting.ad1204').toString(),
                    region: server,
                  ),
                );
              }
            }
          }
        }

        scanNode(decoded, 'cn');
        return list;
      } catch (_) {}
    }

    // Fallback: parse key-value text snippet from token_extractor CLI output
    final macMatch =
        RegExp(r'([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}').firstMatch(trimmed);
    final tokenMatch = RegExp(r'\b[0-9a-fA-F]{24}\b').firstMatch(trimmed);
    final keyMatch = RegExp(r'\b[0-9a-fA-F]{32}\b').firstMatch(trimmed);
    if (macMatch != null || tokenMatch != null || keyMatch != null) {
      return [
        ChargerDeviceCredential(
          id: 'imp_${DateTime.now().microsecondsSinceEpoch}',
          name: 'CUKTECH 10 Ultra',
          mac: macMatch?.group(0)?.toUpperCase() ?? '',
          tokenHex: (tokenMatch?.group(0) ?? keyMatch?.group(0) ?? '').toLowerCase(),
          bleKeyHex: (keyMatch?.group(0) ?? '').toLowerCase(),
        ),
      ];
    }
    return [];
  }

  // =========================================================================
  // HTTP HELPER
  // =========================================================================

  Future<_HttpResp> _httpRequest({
    required Uri uri,
    required String method,
    Map<String, String> headers = const {},
    String? body,
    bool followRedirects = true,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.openUrl(method, uri).timeout(timeout);
      req.followRedirects = followRedirects;
      headers.forEach((k, v) => req.headers.set(k, v));
      if (body != null) {
        final bytes = utf8.encode(body);
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final resp = await req.close().timeout(timeout);
      final respBytes = await resp.fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (b, chunk) => b..add(chunk),
      );
      final rawBytes = respBytes.toBytes();
      final bodyText = utf8.decode(rawBytes, allowMalformed: true);
      final respHeaders = <String, List<String>>{};
      resp.headers.forEach((name, values) {
        respHeaders[name.toLowerCase()] = values;
      });
      final cookies = <String, String>{};
      for (final c in resp.cookies) {
        cookies[c.name] = c.value;
      }
      return _HttpResp(
        statusCode: resp.statusCode,
        body: bodyText,
        bytes: rawBytes,
        cookies: cookies,
        headers: respHeaders,
      );
    } finally {
      client.close(force: true);
    }
  }

  static String _formatCookies(Map<String, String> cookies) =>
      cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  static String _encodeForm(Map<String, String> params) => params.entries
      .map((e) =>
          '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
      .join('&');
}
