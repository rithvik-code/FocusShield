import '../data/db.dart';
import '../data/models.dart';

class HostsMatcher {
  HostsMatcher({required this.db});

  final AppDatabase db;
  List<String> _blocked = const [];
  List<CustomRule> _rules = const [];

  Future<void> load() async {
    // hosts loaded by caller; rules from db
    _rules = await db.listRules();
  }

  void setBlockedHosts(List<String> hosts) {
    _blocked = hosts;
  }

  void setRules(List<CustomRule> rules) {
    _rules = rules;
  }

  /// Returns true if the host should be blocked.
  bool shouldBlock(String host) {
    final h = host.toLowerCase().trim().replaceFirst(RegExp(r'\.$'), '');
    if (h.isEmpty) return false;

    // Custom rules take precedence.
    for (final r in _rules) {
      if (_hostMatches(h, r.host)) {
        return !r.allow; // allow rule -> not blocked
      }
    }

    for (final b in _blocked) {
      if (_hostMatches(h, b)) return true;
    }
    return false;
  }

  bool _hostMatches(String host, String pattern) {
    final p = pattern.toLowerCase().trim().replaceFirst(RegExp(r'\.$'), '');
    if (p.isEmpty) return false;
    if (host == p) return true;
    if (host.endsWith('.$p')) return true;
    // wildcard support: *.example.com
    if (p.startsWith('*.')) {
      final suffix = p.substring(2);
      return host == suffix || host.endsWith('.$suffix');
    }
    return false;
  }
}
