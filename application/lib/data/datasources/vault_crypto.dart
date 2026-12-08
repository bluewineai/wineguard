import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Decrypted Wineguard CLI credentials from `~/.wineguard/account.vault`.
class VaultCredentials {
  const VaultCredentials({
    required this.accessToken,
    required this.orgId,
    required this.orgName,
    required this.userEmail,
    required this.plan,
    required this.middlewareUrl,
    required this.portalUrl,
    this.activeWorkspaceId = '',
  });

  final String accessToken;
  final String orgId;
  final String orgName;
  final String userEmail;
  final String plan;
  final String middlewareUrl;
  final String portalUrl;
  final String activeWorkspaceId;
}

/// Pure-Dart RFC 5869 HKDF-SHA256 + NIST FIPS 197 AES-256-GCM decryptor matching
/// `cli/internal/vault/crypto.go` byte-for-byte without external crypto plugins.
abstract final class VaultCrypto {
  static const List<int> _embeddedSalt = <int>[
    0x57, 0x69, 0x6e, 0x65, 0x67, 0x75, 0x61, 0x72,
    0x64, 0x2d, 0x56, 0x61, 0x75, 0x6c, 0x74, 0x2d,
    0x32, 0x30, 0x32, 0x36, 0x2d, 0x42, 0x6c, 0x75,
    0x65, 0x77, 0x69, 0x6e, 0x65, 0x21, 0x23, 0x24,
  ];

  static String? readHardwareId({String? homeOverride}) {
    for (final candidate in const <String>[
      '/etc/machine-id',
      '/var/lib/dbus/machine-id',
    ]) {
      final f = File(candidate);
      if (f.existsSync()) {
        try {
          final s = f.readAsStringSync().trim();
          if (s.isNotEmpty) return s;
        } catch (_) {}
      }
    }
    final home = homeOverride ??
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      return p.basename(home);
    }
    return 'default-hw';
  }

  static String _goOS() => Platform.isMacOS ? 'darwin' : Platform.operatingSystem;

  static List<String> _goArchCandidates() {
    final ver = Platform.version.toLowerCase();
    if (ver.contains('arm64') || ver.contains('aarch64')) {
      return const <String>['arm64', 'amd64'];
    }
    if (ver.contains('x64') || ver.contains('x86_64') || ver.contains('ia32')) {
      return const <String>['amd64', 'arm64', '386'];
    }
    return const <String>['arm64', 'amd64'];
  }

  static List<int> deriveKeyFromSeed(String machineSeed, String purpose) {
    final ikm = utf8.encode(machineSeed);
    final info = utf8.encode('wineguard-vault:$purpose');
    final prk = Hmac(sha256, _embeddedSalt).convert(ikm).bytes;
    final tMac = Hmac(sha256, prk).convert(<int>[...info, 0x01]).bytes;
    return tMac.sublist(0, 32);
  }

  static VaultCredentials? readAccountVault(
    String wineguardHomeDir, {
    Map<String, String>? environment,
  }) {
    final env = environment ?? Platform.environment;
    final envToken = (env['WINEGUARD_ACCESS_TOKEN'] ?? '').trim();
    if (envToken.isNotEmpty) {
      return VaultCredentials(
        accessToken: envToken,
        orgId: (env['WINEGUARD_WORKSPACE_ID'] ?? '').trim(),
        orgName: '',
        userEmail: '',
        plan: '',
        middlewareUrl: (env['WINEGUARD_API_URL'] ??
                env['WINEGUARD_MIDDLEWARE_URL'] ??
                '')
            .trim(),
        portalUrl: (env['WINEGUARD_PORTAL_URL'] ?? '').trim(),
        activeWorkspaceId: (env['WINEGUARD_WORKSPACE_ID'] ?? '').trim(),
      );
    }

    final file = File(p.join(wineguardHomeDir, 'account.vault'));
    if (!file.existsSync()) return null;

    Uint8List encrypted;
    try {
      encrypted = file.readAsBytesSync();
    } catch (_) {
      return null;
    }

    final home = p.dirname(wineguardHomeDir);
    final hwId = readHardwareId(homeOverride: home) ?? 'default-hw';
    final rawHost = Platform.localHostname;
    final shortHost = rawHost.contains('.') ? rawHost.split('.').first : rawHost;
    final hosts = <String>{rawHost, shortHost}.toList(growable: false);
    final os = _goOS();
    final archs = _goArchCandidates();

    for (final host in hosts) {
      for (final arch in archs) {
        final seed = '$host|$os|$arch|$hwId';
        final pt = decryptWithSeed(encrypted, 'account', seed);
        if (pt != null) {
          try {
            final map = jsonDecode(utf8.decode(pt)) as Map<String, dynamic>;
            final workspaces =
                map['workspaces'] as List<dynamic>? ?? const <dynamic>[];
            var activeWsId = (map['org_id'] as String? ?? '').trim();
            for (final item in workspaces.whereType<Map>()) {
              if (item['current'] == true && item['id'] is String) {
                activeWsId = (item['id'] as String).trim();
                break;
              }
            }
            return VaultCredentials(
              accessToken: (map['access_token'] as String? ?? '').trim(),
              orgId: (map['org_id'] as String? ?? '').trim(),
              orgName: (map['org_name'] as String? ?? '').trim(),
              userEmail: (map['user_email'] as String? ?? '').trim(),
              plan: (map['plan'] as String? ?? '').trim(),
              middlewareUrl: (map['middleware_url'] as String? ?? '').trim(),
              portalUrl: (map['portal_url'] as String? ?? '').trim(),
              activeWorkspaceId: activeWsId,
            );
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }

  /// Decrypts Go `vault.Encrypt(purpose, plaintext)` bytes using exact machine seed.
  static Uint8List? decryptWithSeed(
    Uint8List data,
    String purpose,
    String machineSeed,
  ) {
    final key = Uint8List.fromList(deriveKeyFromSeed(machineSeed, purpose));
    return decryptAes256Gcm(
      key: key,
      data: data,
      aad: Uint8List.fromList(utf8.encode(purpose)),
    );
  }

  /// Standard NIST SP 800-38D AES-256-GCM decryption (`nonce[12] || ciphertext || tag[16]`).
  static Uint8List? decryptAes256Gcm({
    required Uint8List key,
    required Uint8List data,
    required Uint8List aad,
  }) {
    if (key.length != 32 || data.length < 12 + 16) return null;
    final nonce = data.sublist(0, 12);
    final cipherLen = data.length - 12 - 16;
    final ciphertext = data.sublist(12, 12 + cipherLen);
    final tag = data.sublist(12 + cipherLen);

    final aes = _Aes256(key);
    final h = aes.encryptBlock(Uint8List(16));

    // J0 = nonce || 0x00000001
    final j0 = Uint8List(16)
      ..setRange(0, 12, nonce)
      ..[15] = 1;

    final expectedTag = _computeGcmTag(aes, h, j0, aad, ciphertext);
    var diff = 0;
    for (var i = 0; i < 16; i++) {
      diff |= expectedTag[i] ^ tag[i];
    }
    if (diff != 0) return null;

    // GCTR starting at inc32(J0)
    final out = Uint8List(cipherLen);
    final counter = Uint8List.fromList(j0);
    for (var offset = 0; offset < cipherLen; offset += 16) {
      _inc32(counter);
      final keystream = aes.encryptBlock(counter);
      final chunk = (cipherLen - offset) < 16 ? (cipherLen - offset) : 16;
      for (var i = 0; i < chunk; i++) {
        out[offset + i] = ciphertext[offset + i] ^ keystream[i];
      }
    }
    return out;
  }

  static Uint8List _computeGcmTag(
    _Aes256 aes,
    Uint8List h,
    Uint8List j0,
    Uint8List aad,
    Uint8List ciphertext,
  ) {
    final s = Uint8List(16);

    void ghashUpdate(Uint8List bytes) {
      for (var offset = 0; offset < bytes.length; offset += 16) {
        final end = (offset + 16) <= bytes.length ? (offset + 16) : bytes.length;
        for (var i = offset; i < end; i++) {
          s[i - offset] ^= bytes[i];
        }
        _gf128Mul(s, h);
      }
    }

    if (aad.isNotEmpty) ghashUpdate(aad);
    if (ciphertext.isNotEmpty) ghashUpdate(ciphertext);

    final lenBlock = Uint8List(16);
    final bd = ByteData.sublistView(lenBlock);
    bd.setUint64(0, aad.length * 8);
    bd.setUint64(8, ciphertext.length * 8);
    for (var i = 0; i < 16; i++) {
      s[i] ^= lenBlock[i];
    }
    _gf128Mul(s, h);

    final eJ0 = aes.encryptBlock(j0);
    for (var i = 0; i < 16; i++) {
      s[i] ^= eJ0[i];
    }
    return s;
  }

  static void _inc32(Uint8List counter) {
    for (var i = 15; i >= 12; i--) {
      counter[i] = (counter[i] + 1) & 0xff;
      if (counter[i] != 0) break;
    }
  }

  static void _gf128Mul(Uint8List x, Uint8List y) {
    final z = Uint8List(16);
    final v = Uint8List.fromList(y);

    for (var i = 0; i < 128; i++) {
      final bit = (x[i >> 3] >> (7 - (i & 7))) & 1;
      if (bit != 0) {
        for (var j = 0; j < 16; j++) {
          z[j] ^= v[j];
        }
      }
      final lsb = v[15] & 1;
      for (var j = 15; j > 0; j--) {
        v[j] = ((v[j] >> 1) | ((v[j - 1] & 1) << 7)) & 0xff;
      }
      v[0] = (v[0] >> 1) & 0xff;
      if (lsb != 0) {
        v[0] ^= 0xe1;
      }
    }
    x.setAll(0, z);
  }
}

class _Aes256 {
  _Aes256(Uint8List key) : _rk = _expandKey(key);

  final Uint32List _rk;

  static const List<int> _sbox = <int>[
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const List<int> _rcon = <int>[
    0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40,
  ];

  static int _subWord(int w) {
    return (_sbox[(w >> 24) & 0xff] << 24) |
        (_sbox[(w >> 16) & 0xff] << 16) |
        (_sbox[(w >> 8) & 0xff] << 8) |
        _sbox[w & 0xff];
  }

  static int _rotWord(int w) => ((w << 8) & 0xffffffff) | ((w >> 24) & 0xff);

  static Uint32List _expandKey(Uint8List key) {
    final rk = Uint32List(60);
    for (var i = 0; i < 8; i++) {
      rk[i] = (key[i * 4] << 24) |
          (key[i * 4 + 1] << 16) |
          (key[i * 4 + 2] << 8) |
          key[i * 4 + 3];
    }
    for (var i = 8; i < 60; i++) {
      var temp = rk[i - 1];
      if (i % 8 == 0) {
        temp = _subWord(_rotWord(temp)) ^ (_rcon[i ~/ 8] << 24);
      } else if (i % 8 == 4) {
        temp = _subWord(temp);
      }
      rk[i] = rk[i - 8] ^ temp;
    }
    return rk;
  }

  static int _xtime(int b) => ((b << 1) ^ (((b & 0x80) != 0) ? 0x1b : 0)) & 0xff;

  Uint8List encryptBlock(Uint8List input) {
    final s = Uint8List.fromList(input);

    void addRoundKey(int round) {
      final base = round * 4;
      for (var c = 0; c < 4; c++) {
        final w = _rk[base + c];
        s[c * 4] ^= (w >> 24) & 0xff;
        s[c * 4 + 1] ^= (w >> 16) & 0xff;
        s[c * 4 + 2] ^= (w >> 8) & 0xff;
        s[c * 4 + 3] ^= w & 0xff;
      }
    }

    addRoundKey(0);
    for (var round = 1; round <= 14; round++) {
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      // ShiftRows (column-major storage: row r, col c -> c*4 + r)
      var t = s[1];
      s[1] = s[5];
      s[5] = s[9];
      s[9] = s[13];
      s[13] = t;

      t = s[2];
      s[2] = s[10];
      s[10] = t;
      t = s[6];
      s[6] = s[14];
      s[14] = t;

      t = s[15];
      s[15] = s[11];
      s[11] = s[7];
      s[7] = s[3];
      s[3] = t;

      if (round < 14) {
        for (var c = 0; c < 4; c++) {
          final i = c * 4;
          final a0 = s[i];
          final a1 = s[i + 1];
          final a2 = s[i + 2];
          final a3 = s[i + 3];
          final u = a0 ^ a1 ^ a2 ^ a3;
          s[i] ^= u ^ _xtime(a0 ^ a1);
          s[i + 1] ^= u ^ _xtime(a1 ^ a2);
          s[i + 2] ^= u ^ _xtime(a2 ^ a3);
          s[i + 3] ^= u ^ _xtime(a3 ^ a0);
        }
      }
      addRoundKey(round);
    }
    return s;
  }
}
