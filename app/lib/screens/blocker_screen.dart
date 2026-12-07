import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../providers/providers.dart';
import '../services/blocker_bridge.dart';
import '../widgets/shield_status_card.dart';

class BlockerScreen extends ConsumerStatefulWidget {
  const BlockerScreen({super.key});

  @override
  ConsumerState<BlockerScreen> createState() => _BlockerScreenState();
}

class _BlockerScreenState extends ConsumerState<BlockerScreen> {
  BlockerStatus _status = const BlockerStatus.idle();
  int _hostCount = 0;
  List<CustomRule> _rules = const [];
  Timer? _poll;
  bool _busy = false;
  String _upstream = '1.1.1.1';
  final _hostCtrl = TextEditingController();
  bool _allowMode = true;

  static const _upstreams = <String, String>{
    '1.1.1.1': 'Cloudflare',
    '8.8.8.8': 'Google',
    '9.9.9.9': 'Quad9',
  };

  @override
  void initState() {
    super.initState();
    _load();
    _syncNative();
    if (ref.read(blockerBridgeProvider).isSupported) {
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refreshStatus());
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _hostCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = ref.read(appDatabaseProvider);
    final blocklist = ref.read(blocklistServiceProvider);
    await blocklist.ensureSeeded();
    final count = await blocklist.hostCount();
    final rules = await db.listRules();
    if (mounted) {
      setState(() {
        _hostCount = count;
        _rules = rules;
      });
    }
  }

  /// Pushes the local blocklist and custom rules into the native sinkhole.
  Future<void> _syncNative() async {
    final bridge = ref.read(blockerBridgeProvider);
    if (!bridge.isSupported) return;
    try {
      final blocklist = ref.read(blocklistServiceProvider);
      await blocklist.ensureSeeded();
      await bridge.syncBlocklist(await blocklist.loadHosts());
      await bridge.syncRules(await ref.read(appDatabaseProvider).listRules());
    } catch (_) {
      // Native side not ready yet (or iOS); the next sync will retry.
    }
  }

  Future<void> _refreshStatus() async {
    final bridge = ref.read(blockerBridgeProvider);
    if (!bridge.isSupported) return;
    try {
      final s = await bridge.status();
      if (mounted) setState(() => _status = s);
    } catch (_) {
      // Channel unavailable (e.g. widget test); keep the last known status.
    }
  }

  Future<void> _toggleShield() async {
    final bridge = ref.read(blockerBridgeProvider);
    if (!bridge.isSupported) {
      _snack('On-device DNS filtering is Android-only. On iOS, enable FocusShield in Settings › Safari › Extensions.');
      return;
    }
    setState(() => _busy = true);
    try {
      if (_status.running) {
        await bridge.stop();
      } else {
        final result = await bridge.start();
        if (result == 'needs_permission') {
          _snack('Approve the VPN request to start blocking.');
        } else if (result.startsWith('error:')) {
          _snack('Could not start the filter: ${result.substring(6)}');
        }
      }
      await _refreshStatus();
    } catch (e) {
      _snack('Blocker error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setUpstream(String host) async {
    setState(() => _upstream = host);
    await ref.read(blockerBridgeProvider).setUpstream(host);
  }

  Future<void> _addRule() async {
    final unlocked = ref.read(unlockedProvider).valueOrNull ?? false;
    if (!unlocked) {
      _showLocked();
      return;
    }
    final host = _hostCtrl.text.trim();
    if (host.isEmpty) return;
    await ref.read(appDatabaseProvider).insertRule(
          CustomRule(host: host, allow: _allowMode, createdAt: DateTime.now()),
        );
    _hostCtrl.clear();
    await _load();
    await _syncNative();
  }

  Future<void> _deleteRule(CustomRule rule) async {
    await ref.read(appDatabaseProvider).deleteRule(rule.id!);
    await _load();
    await _syncNative();
  }

  void _showLocked() {
    _snack('Custom rules require FocusShield unlock.');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final unlocked = ref.watch(unlockedProvider).valueOrNull ?? false;
    final supported = ref.read(blockerBridgeProvider).isSupported;
    return Scaffold(
      appBar: AppBar(title: const Text('Blocker')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ShieldStatusCard(
            blocking: _status.running,
            hostCount: _hostCount,
            warning: _status.error,
            onToggle: _busy ? null : _toggleShield,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _Counter(label: 'Blocked', value: _status.blocked),
              _Counter(label: 'Allowed', value: _status.allowed),
              _Counter(label: 'Hosts', value: _hostCount),
            ],
          ),
          if (!supported)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'DNS filtering runs in the Android VPN service. On iOS, FocusShield filters Safari through its content blocker extension.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.neutral400),
              ),
            ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Upstream DNS', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final entry in _upstreams.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: _upstream == entry.key,
                          onSelected: supported && !_busy ? (_) => _setUpstream(entry.key) : null,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Blocked hostnames never leave the device. Allowed lookups are forwarded to ${_upstreams[_upstream] ?? _upstream}.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.neutral400),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: SwitchListTile(
              title: const Text('Restart after reboot'),
              subtitle: const Text('Android only. Requires the VPN permission granted above.'),
              value: _status.autoStart,
              onChanged: !supported
                  ? null
                  : (v) async {
                      await ref.read(blockerBridgeProvider).setAutoStart(v);
                      await _refreshStatus();
                    },
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Custom rules', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (!unlocked)
                    Text('Unlock to add custom allow/block lists.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.neutral400)),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _hostCtrl,
                          decoration: const InputDecoration(hintText: 'example.com'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: true, label: Text('Allow')),
                          ButtonSegment(value: false, label: Text('Block')),
                        ],
                        selected: {_allowMode},
                        onSelectionChanged: (s) => setState(() => _allowMode = s.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton(onPressed: _addRule, child: const Text('Add rule')),
                  const SizedBox(height: 12),
                  ..._rules.map(
                    (r) => ListTile(
                      dense: true,
                      title: Text(r.host),
                      subtitle: Text(r.allow ? 'Allow' : 'Block'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _deleteRule(r),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text('$value', style: Theme.of(context).textTheme.headlineSmall),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
