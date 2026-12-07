import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'models.dart';

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = join(dir.path, 'focusshield.db');
    _db = await openDatabase(path, version: 1, onCreate: _onCreate);
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        started_at INTEGER NOT NULL,
        ended_at INTEGER,
        planned_minutes INTEGER NOT NULL,
        actual_seconds INTEGER NOT NULL,
        completed INTEGER NOT NULL,
        mode TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE custom_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        host TEXT NOT NULL,
        allow INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE blocklist_meta (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        version TEXT NOT NULL,
        sha256 TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        host_count INTEGER NOT NULL
      )
    ''');
  }

  // Sessions
  Future<int> insertSession(SessionRecord r) async {
    final db = await database;
    return db.insert('sessions', r.toMap());
  }

  Future<void> updateSession(SessionRecord r) async {
    final db = await database;
    await db.update('sessions', r.toMap(), where: 'id = ?', whereArgs: [r.id]);
  }

  Future<List<SessionRecord>> recentSessions({int limit = 50}) async {
    final db = await database;
    final rows = await db.query('sessions', orderBy: 'started_at DESC', limit: limit);
    return rows.map(SessionRecord.fromMap).toList();
  }

  Future<Map<String, int>> statsByDay({int days = 7}) async {
    final db = await database;
    final since = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    final rows = await db.rawQuery(
      'SELECT date(started_at/1000, "unixepoch") as d, SUM(actual_seconds) as s, COUNT(*) as c '
      'FROM sessions WHERE started_at >= ? GROUP BY d ORDER BY d',
      [since],
    );
    final out = <String, int>{};
    for (final r in rows) {
      out[r['d'] as String] = (r['s'] as int?) ?? 0;
    }
    return out;
  }

  // Custom rules
  Future<int> insertRule(CustomRule r) async {
    final db = await database;
    return db.insert('custom_rules', r.toMap());
  }

  Future<void> deleteRule(int id) async {
    final db = await database;
    await db.delete('custom_rules', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<CustomRule>> listRules() async {
    final db = await database;
    final rows = await db.query('custom_rules', orderBy: 'created_at DESC');
    return rows.map(CustomRule.fromMap).toList();
  }

  // Blocklist meta
  Future<void> saveBlocklistMeta(BlocklistMeta m) async {
    final db = await database;
    await db.insert('blocklist_meta', {'id': 1, ...m.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<BlocklistMeta?> loadBlocklistMeta() async {
    final db = await database;
    final rows = await db.query('blocklist_meta', where: 'id = 1');
    if (rows.isEmpty) return null;
    return BlocklistMeta.fromMap(rows.first);
  }
}
