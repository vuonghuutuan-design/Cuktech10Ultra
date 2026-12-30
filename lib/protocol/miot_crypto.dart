import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

class MiotSessionKeys {
  const MiotSessionKeys({
    required this.devKey,
    required this.appKey,
    required this.devIv,
    required this.appIv,
  });

  final Uint8List devKey; // 16 bytes: Device -> App AES-CCM key
  final Uint8List appKey; // 16 bytes: App -> Device AES-CCM key
  final Uint8List devIv; // 4 bytes: Device -> App IV prefix
  final Uint8List appIv; // 4 bytes: App -> Device IV prefix
}

/// Cryptographic primitives for Xiaomi MiOT BLE v5 & Xiaomi Cloud RC4-drop[1024].
///
/// Validated against `kairui1108/cuktech-ble-server` and `CuktechProtocol.kt`:
/// - HKDF-SHA256 (`mible-login-info`)
/// - HMAC-SHA256 mutual verification
/// - RFC 3610 AES-128-CCM (12-byte nonce, 4-byte tag)
/// - RC4-drop[1024] for Xiaomi Cloud `/v2/` encrypted endpoints
class MiotCrypto {
  static final Random _secureRandom = Random.secure();

  static Uint8List randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _secureRandom.nextInt(256);
    }
    return out;
  }

  static Uint8List hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'[\s:\-]'), '').toLowerCase();
    if (clean.length.isOdd) {
      throw ArgumentError('Hex string must have even length: $hex');
    }
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static String bytesToHex(List<int> bytes, {bool upper = false}) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write((b & 0xFF).toRadixString(16).padLeft(2, '0'));
    }
    final s = sb.toString();
    return upper ? s.toUpperCase() : s;
  }

  static bool constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= (a[i] ^ b[i]);
    }
    return diff == 0;
  }

  static Uint8List hmacSha256(List<int> key, List<int> data) {
    final effectiveKey = key.isEmpty ? Uint8List(32) : key;
    final mac = Hmac(sha256, effectiveKey);
    return Uint8List.fromList(mac.convert(data).bytes);
  }

  static Uint8List hkdfSha256({
    required List<int> ikm,
    required List<int> salt,
    required List<int> info,
    int length = 64,
  }) {
    final actualSalt = salt.isEmpty ? Uint8List(32) : salt;
    final prk = hmacSha256(actualSalt, ikm);
    var t = Uint8List(0);
    final okm = Uint8List(length);
    var offset = 0;
    var counter = 1;
    while (offset < length) {
      final input = BytesBuilder(copy: false)
        ..add(t)
        ..add(info)
        ..addByte(counter & 0xFF);
      t = hmacSha256(prk, input.toBytes());
      final copyLen = min(t.length, length - offset);
      okm.setRange(offset, offset + copyLen, t);
      offset += copyLen;
      counter++;
    }
    return okm;
  }

  /// Derives MiOT session keys from 12-byte device token + 16-byte app random + 16-byte device random.
  static MiotSessionKeys deriveSessionKeys({
    required Uint8List token,
    required Uint8List appRandom,
    required Uint8List devRandom,
  }) {
    final salt = Uint8List.fromList([...appRandom, ...devRandom]);
    final info = ascii.encode('mible-login-info');
    final okm = hkdfSha256(ikm: token, salt: salt, info: info, length: 64);
    return MiotSessionKeys(
      devKey: Uint8List.sublistView(okm, 0, 16),
      appKey: Uint8List.sublistView(okm, 16, 32),
      devIv: Uint8List.sublistView(okm, 32, 36),
      appIv: Uint8List.sublistView(okm, 36, 40),
    );
  }

  static Uint8List computeDeviceExpectedHmac({
    required Uint8List devKey,
    required Uint8List devRandom,
    required Uint8List appRandom,
  }) {
    return hmacSha256(devKey, [...devRandom, ...appRandom]);
  }

  static Uint8List computeAppHmac({
    required Uint8List appKey,
    required Uint8List appRandom,
    required Uint8List devRandom,
  }) {
    return hmacSha256(appKey, [...appRandom, ...devRandom]);
  }

  /// Constructs 12-byte MiOT nonce: ivPrefix(4B) + 0x00000000(4B) + counter(4B LE).
  static Uint8List buildNonce(Uint8List ivPrefix, int counter) {
    if (ivPrefix.length != 4) {
      throw ArgumentError('IV prefix must be 4 bytes');
    }
    final nonce = Uint8List(12);
    nonce.setRange(0, 4, ivPrefix);
    // bytes 4..7 are 0
    nonce[8] = counter & 0xFF;
    nonce[9] = (counter >> 8) & 0xFF;
    nonce[10] = (counter >> 16) & 0xFF;
    nonce[11] = (counter >> 24) & 0xFF;
    return nonce;
  }

  /// Pure RFC 3610 AES-128-CCM encryption (12-byte nonce, 4-byte tag).
  static Uint8List aesCcmEncrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List plaintext,
    Uint8List? aad,
    int tagLen = 4,
  }) {
    if (nonce.length < 7 || nonce.length > 13) {
      throw ArgumentError('Invalid CCM nonce size: ${nonce.length}');
    }
    if (!const [4, 6, 8, 10, 12, 14, 16].contains(tagLen)) {
      throw ArgumentError('Invalid CCM tagLen: $tagLen');
    }
    final aes = AESEngine()..init(true, KeyParameter(key));
    final effAad = aad ?? Uint8List(0);
    final macBlock = _computeCcmCbcMac(aes, nonce, plaintext, effAad, tagLen);
    final s0 = _aesBlock(aes, _buildCcmCounterBlock(nonce, 0));
    final tag = Uint8List(tagLen);
    for (var i = 0; i < tagLen; i++) {
      tag[i] = (macBlock[i] ^ s0[i]) & 0xFF;
    }
    final ciphertext = _xorCcmCtr(aes, nonce, plaintext);
    return Uint8List.fromList([...ciphertext, ...tag]);
  }

  /// Pure RFC 3610 AES-128-CCM decryption with constant-time tag verification.
  static Uint8List aesCcmDecrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List ciphertextWithTag,
    Uint8List? aad,
    int tagLen = 4,
  }) {
    if (ciphertextWithTag.length < tagLen) {
      throw const FormatException('Ciphertext shorter than CCM tag length');
    }
    final cipherLen = ciphertextWithTag.length - tagLen;
    final ciphertext = Uint8List.sublistView(ciphertextWithTag, 0, cipherLen);
    final receivedTag = Uint8List.sublistView(ciphertextWithTag, cipherLen);

    final aes = AESEngine()..init(true, KeyParameter(key));
    final effAad = aad ?? Uint8List(0);
    final plaintext = _xorCcmCtr(aes, nonce, ciphertext);
    final macBlock = _computeCcmCbcMac(aes, nonce, plaintext, effAad, tagLen);
    final s0 = _aesBlock(aes, _buildCcmCounterBlock(nonce, 0));

    var diff = 0;
    for (var i = 0; i < tagLen; i++) {
      final expectedByte = (macBlock[i] ^ s0[i]) & 0xFF;
      diff |= (expectedByte ^ receivedTag[i]);
    }
    if (diff != 0) {
      throw const FormatException('AES-CCM authentication tag mismatch');
    }
    return plaintext;
  }

  static Uint8List _aesBlock(AESEngine aes, Uint8List input) {
    final out = Uint8List(16);
    aes.processBlock(input, 0, out, 0);
    return out;
  }

  static Uint8List _computeCcmCbcMac(
    AESEngine aes,
    Uint8List nonce,
    Uint8List plaintext,
    Uint8List aad,
    int tagLen,
  ) {
    final qLen = 15 - nonce.length;
    final flags = (aad.isNotEmpty ? 0x40 : 0x00) |
        (((tagLen - 2) ~/ 2) << 3) |
        (qLen - 1);

    final b0 = Uint8List(16);
    b0[0] = flags & 0xFF;
    b0.setRange(1, 1 + nonce.length, nonce);
    var msgLen = plaintext.length;
    for (var i = 0; i < qLen; i++) {
      b0[15 - i] = msgLen & 0xFF;
      msgLen >>= 8;
    }

    var x = _aesBlock(aes, b0);

    if (aad.isNotEmpty) {
      final aadEncoded = Uint8List(2 + aad.length);
      aadEncoded[0] = (aad.length >> 8) & 0xFF;
      aadEncoded[1] = aad.length & 0xFF;
      aadEncoded.setRange(2, 2 + aad.length, aad);
      x = _cbcMacFeedPadded(aes, x, aadEncoded);
    }

    if (plaintext.isNotEmpty) {
      x = _cbcMacFeedPadded(aes, x, plaintext);
    }
    return x;
  }

  static Uint8List _cbcMacFeedPadded(
    AESEngine aes,
    Uint8List initialX,
    Uint8List data,
  ) {
    var x = initialX;
    var offset = 0;
    while (offset < data.length) {
      final block = Uint8List(16);
      final copyLen = min(16, data.length - offset);
      for (var i = 0; i < copyLen; i++) {
        block[i] = (x[i] ^ data[offset + i]) & 0xFF;
      }
      for (var i = copyLen; i < 16; i++) {
        block[i] = x[i];
      }
      x = _aesBlock(aes, block);
      offset += 16;
    }
    return x;
  }

  static Uint8List _xorCcmCtr(
    AESEngine aes,
    Uint8List nonce,
    Uint8List input,
  ) {
    final output = Uint8List(input.length);
    var offset = 0;
    var counterIdx = 1;
    while (offset < input.length) {
      final sBlock = _aesBlock(aes, _buildCcmCounterBlock(nonce, counterIdx));
      final copyLen = min(16, input.length - offset);
      for (var i = 0; i < copyLen; i++) {
        output[offset + i] = (input[offset + i] ^ sBlock[i]) & 0xFF;
      }
      offset += 16;
      counterIdx++;
    }
    return output;
  }

  static Uint8List _buildCcmCounterBlock(Uint8List nonce, int counterIdx) {
    final qLen = 15 - nonce.length;
    final block = Uint8List(16);
    block[0] = (qLen - 1) & 0xFF;
    block.setRange(1, 1 + nonce.length, nonce);
    var c = counterIdx;
    for (var i = 0; i < qLen; i++) {
      block[15 - i] = c & 0xFF;
      c >>= 8;
    }
    return block;
  }

  /// RC4-drop[1024] for Xiaomi Cloud API encryption/decryption.
  static Uint8List rc4Drop1024(Uint8List key, Uint8List payload) {
    final s = List<int>.generate(256, (i) => i);
    var j = 0;
    for (var i = 0; i < 256; i++) {
      j = (j + s[i] + key[i % key.length]) & 0xFF;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
    }

    var iIdx = 0;
    var jIdx = 0;
    for (var k = 0; k < 1024; k++) {
      iIdx = (iIdx + 1) & 0xFF;
      jIdx = (jIdx + s[iIdx]) & 0xFF;
      final tmp = s[iIdx];
      s[iIdx] = s[jIdx];
      s[jIdx] = tmp;
    }

    final out = Uint8List(payload.length);
    for (var idx = 0; idx < payload.length; idx++) {
      iIdx = (iIdx + 1) & 0xFF;
      jIdx = (jIdx + s[iIdx]) & 0xFF;
      final tmp = s[iIdx];
      s[iIdx] = s[jIdx];
      s[jIdx] = tmp;
      final kByte = s[(s[iIdx] + s[jIdx]) & 0xFF];
      out[idx] = (payload[idx] ^ kByte) & 0xFF;
    }
    return out;
  }
}
