class SessionRecord {
  final int? id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int plannedMinutes;
  final int actualSeconds;
  final bool completed;
  final String mode; // focus | deep | pomodoro

  SessionRecord({
    this.id,
    required this.startedAt,
    this.endedAt,
    required this.plannedMinutes,
    required this.actualSeconds,
    required this.completed,
    required this.mode,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'started_at': startedAt.millisecondsSinceEpoch,
        'ended_at': endedAt?.millisecondsSinceEpoch,
        'planned_minutes': plannedMinutes,
        'actual_seconds': actualSeconds,
        'completed': completed ? 1 : 0,
        'mode': mode,
      };

  factory SessionRecord.fromMap(Map<String, Object?> m) => SessionRecord(
        id: m['id'] as int?,
        startedAt: DateTime.fromMillisecondsSinceEpoch(m['started_at'] as int),
        endedAt: m['ended_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['ended_at'] as int),
        plannedMinutes: m['planned_minutes'] as int,
        actualSeconds: m['actual_seconds'] as int,
        completed: (m['completed'] as int) == 1,
        mode: m['mode'] as String,
      );
}

class BlocklistMeta {
  final String version;
  final String sha256;
  final int updatedAt;
  final int hostCount;

  BlocklistMeta({required this.version, required this.sha256, required this.updatedAt, required this.hostCount});

  Map<String, Object?> toMap() => {
        'version': version,
        'sha256': sha256,
        'updated_at': updatedAt,
        'host_count': hostCount,
      };

  factory BlocklistMeta.fromMap(Map<String, Object?> m) => BlocklistMeta(
        version: m['version'] as String,
        sha256: m['sha256'] as String,
        updatedAt: m['updated_at'] as int,
        hostCount: m['host_count'] as int,
      );
}

class CustomRule {
  final int? id;
  final String host;
  final bool allow; // true allow, false block
  final DateTime createdAt;

  CustomRule({this.id, required this.host, required this.allow, required this.createdAt});

  Map<String, Object?> toMap() => {
        'id': id,
        'host': host,
        'allow': allow ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory CustomRule.fromMap(Map<String, Object?> m) => CustomRule(
        id: m['id'] as int?,
        host: m['host'] as String,
        allow: (m['allow'] as int) == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
      );
}
