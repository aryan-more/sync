import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _storage = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);

bool validGuestCode(String code) =>
    RegExp(r'^sypha_guest_[A-Za-z0-9_-]{43}$').hasMatch(code);

String _key(String owner) => 'sypha.guest.v1.$owner';

final guestCredentialProvider = FutureProvider.family<String, String>((
  ref,
  owner,
) async {
  final key = _key(owner);
  final saved = await _storage.read(key: key);
  if (saved != null) return saved;
  final random = Random.secure();
  final secret = base64UrlEncode(
    List<int>.generate(32, (_) => random.nextInt(256)),
  ).replaceAll('=', '');
  final token = 'sypha_guest_$secret';
  await _storage.write(key: key, value: token);
  return token;
});

Future<void> forgetGuestCredential(String owner) =>
    _storage.delete(key: _key(owner));

Future<bool> linkGuestCredential(String owner, String code) async {
  final key = _key(owner);
  final saved = await _storage.read(key: key);
  if (saved != null) return saved == code;
  await _storage.write(key: key, value: code);
  return true;
}

Future<String> guestWorkspaceId(String token) async {
  final hash = await Sha256().hash(utf8.encode(token));
  return hash.bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
}
