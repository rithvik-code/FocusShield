import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app.dart';
import '../core/theme.dart';
import '../data/db.dart';
import '../providers/providers.dart';
import '../widgets/pro_badge.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _export(BuildContext context) async {
    final sessions = await AppDatabase.instance.recentSessions(limit: 10000);
    final rules = await AppDatabase.instance.listRules();
    final payload = jsonEncode({
      'exportedAt': DateTime.now().toIso8601String(),
      'sessions': sessions.map((s) => s.toMap()).toList(),
      'rules': rules.map((r) => r.toMap()).toList(),
    });
    await Clipboard.setData(ClipboardData(text: payload));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              'Copied ${sessions.length} sessions and ${rules.length} rules as JSON')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final unlocked = ref.watch(unlockedProvider).valueOrNull ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          if (unlocked)
            const ListTile(
              leading: ProBadge(compact: true),
              title: Text('Pro member'),
              subtitle: Text('Founding member · one-time unlock, yours forever'),
              trailing: Icon(Icons.check_circle, color: AppTheme.accent),
            )
          else
            ListTile(
              leading: const Icon(Icons.lock_open),
              title: const Text('Free plan'),
              subtitle: const Text('Unlock modes, rules, analytics and export'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/paywall'),
            ),
          SwitchListTile(
            title: const Text('Dark mode'),
            value: mode == ThemeMode.dark,
            onChanged: (v) => ref
                .read(themeModeProvider.notifier)
                .set(v ? ThemeMode.dark : ThemeMode.light),
          ),
          const Divider(),
          ListTile(
            title: const Text('Restore purchases'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go('/restore'),
          ),
          ListTile(
            title: const Text('Refresh blocklist'),
            trailing: const Icon(Icons.refresh),
            onTap: () async {
              final bs = ref.read(blocklistServiceProvider);
              final ok = await bs.refresh();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                      content:
                          Text(ok ? 'Blocklist updated' : 'Update failed (offline?)')),
                );
              }
            },
          ),
          const Divider(),
          ListTile(
            title: const Row(
              children: [
                Expanded(child: Text('Export my data')),
                ProBadge(compact: true),
              ],
            ),
            subtitle: const Text('Sessions and custom rules as JSON'),
            onTap: () =>
                unlocked ? _export(context) : context.go('/paywall'),
          ),
          ListTile(
            title: const Text('Delete all local data'),
            textColor: AppTheme.danger,
            onTap: () async {
              final db = ref.read(appDatabaseProvider);
              await (await db.database).delete('sessions');
              await (await db.database).delete('custom_rules');
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Local data deleted.')));
              }
            },
          ),
          const Divider(),
          ListTile(
              title: const Text('Privacy policy'),
              onTap: () => context.go('/privacy')),
          ListTile(
              title: const Text('Terms of service'),
              onTap: () => context.go('/terms')),
          ListTile(
              title: const Text('Open source licenses'),
              onTap: () => context.go('/licenses')),
        ],
      ),
    );
  }
}
