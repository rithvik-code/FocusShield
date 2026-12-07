import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/db.dart';
import '../data/models.dart';
import 'api_client.dart';
import 'blocklist_verifier.dart';

class BlocklistService {
  BlocklistService({required this.api, required this.db, BlocklistVerifier? verifier})
      : _verifier = verifier ?? BlocklistVerifier();

  final ApiClient api;
  final AppDatabase db;
  final BlocklistVerifier _verifier;

  static const String bundledAsset = 'assets/blocklists/base.txt';

  Future<int> hostCount() async => (await db.loadBlocklistMeta())?.hostCount ?? 0;

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'blocklist.txt'));
  }

  /// First-run seed so the shield protects before the first network refresh.
  Future<void> ensureSeeded() async {
    final file = await _file();
    if (await file.exists()) return;
    final data = await rootBundle.loadString(bundledAsset);
    await _writeAtomically(file, data);
    final hosts = _parse(data);
    await db.saveBlocklistMeta(
      BlocklistMeta(
        version: 'bundled-1',
        sha256: sha256.convert(utf8.encode(data)).toString(),
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        hostCount: hosts.length,
      ),
    );
  }

  /// Downloads, verifies (SHA-256 + Ed25519 signature) and atomically swaps the
  /// list. Any verification failure leaves the previous list untouched.
  Future<bool> refresh() async {
    final bundle = await api.fetchBlocklist();
    if (bundle == null) return false;

    final data = bundle['data'] as String? ?? '';
    final version = bundle['version'] as String? ?? '';
    final expectedSha256 = bundle['sha256'] as String? ?? '';
    final signature = bundle['signature'] as String? ?? '';
    if (data.isEmpty || version.isEmpty) return false;

    final trusted = await _verifier.verify(
      version: version,
      data: data,
      expectedSha256: expectedSha256,
      signatureB64Url: signature,
    );
    if (!trusted) return false;

    final file = await _file();
    await _writeAtomically(file, data);

    await db.saveBlocklistMeta(
      BlocklistMeta(
        version: version,
        sha256: expectedSha256,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        hostCount: _parse(data).length,
      ),
    );
    return true;
  }

  Future<List<String>> loadHosts() async {
    final file = await _file();
    if (!await file.exists()) return const [];
    return _parse(await file.readAsString());
  }

  List<String> _parse(String data) => data
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();

  /// Writes to a sibling temp file first, then renames, so a crash or a corrupt
  /// download can never leave a half-written blocklist in place.
  Future<void> _writeAtomically(File target, String data) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    if (await target.exists()) await target.delete();
    await tmp.rename(target.path);
  }
}
