import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/services/blocklist_verifier.dart';

void main() {
  final algo = Ed25519();
  late SimpleKeyPair keyPair;
  late String publicKeyBase64;

  const version = 'bl-abc123def456';
  const data = 'doubleclick.net\ngooglesyndication.com';

  setUpAll(() async {
    keyPair = await algo.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    publicKeyBase64 = base64Encode(publicKey.bytes);
  });

  String b64Url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

  Future<String> signatureFor(String canonical) async {
    final signature = await algo.sign(utf8.encode(canonical), keyPair: keyPair);
    return b64Url(signature.bytes);
  }

  String hashOf(String value) => crypto.sha256.convert(utf8.encode(value)).toString();

  test('accepts a correctly signed bundle', () async {
    final hash = hashOf(data);
    final verifier = BlocklistVerifier(publicKeyBase64: publicKeyBase64);

    final ok = await verifier.verify(
      version: version,
      data: data,
      expectedSha256: hash,
      signatureB64Url: await signatureFor('$version\n$hash'),
    );

    expect(ok, isTrue);
  });

  test('rejects data that does not match the advertised hash', () async {
    final hash = hashOf(data);
    final verifier = BlocklistVerifier(publicKeyBase64: publicKeyBase64);

    final ok = await verifier.verify(
      version: version,
      data: 'evil.example.com',
      expectedSha256: hash,
      signatureB64Url: await signatureFor('$version\n$hash'),
    );

    expect(ok, isFalse);
  });

  test('rejects a hash signed with another key', () async {
    final otherKey = await algo.newKeyPair();
    final hash = hashOf(data);
    final signature = await algo.sign(utf8.encode('$version\n$hash'), keyPair: otherKey);

    final verifier = BlocklistVerifier(publicKeyBase64: publicKeyBase64);
    final ok = await verifier.verify(
      version: version,
      data: data,
      expectedSha256: hash,
      signatureB64Url: b64Url(signature.bytes),
    );

    expect(ok, isFalse);
  });

  test('rejects a signature for a different version', () async {
    final hash = hashOf(data);
    final verifier = BlocklistVerifier(publicKeyBase64: publicKeyBase64);

    final ok = await verifier.verify(
      version: 'bl-someotherversion',
      data: data,
      expectedSha256: hash,
      signatureB64Url: await signatureFor('$version\n$hash'),
    );

    expect(ok, isFalse);
  });
}
