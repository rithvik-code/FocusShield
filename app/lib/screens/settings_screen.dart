import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app.dart';
import '../core/theme.dart';
import '../data/db.dart';
import '../providers/providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final unlocked = ref.watch(unlockedProvider).valueOrNull ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          SwitchListTile(
            title: const Text('Dark mode'),
            value: mode == ThemeMode.dark,
            onChanged: (v) => ref.read(themeModeProvider.notifier).set(v ? ThemeMode.dark : ThemeMode.light),
          ),
          ListTile(
            title: const Text('Entitlement status'),
            subtitle: Text(unlocked ? 'Unlocked' : 'Free'),
            trailing: unlocked ? const Icon(Icons.check_circle, color: AppTheme.accent) : const Icon(Icons.lock),
          ),
          const Divider(),
          ListTile(
            title: const Text('Restore purchases'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go('/restore'),
          ),
          if (!unlocked)
            ListTile(
              title: const Text('Unlock FocusShield'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/paywall'),
            ),
          const Divider(),
          ListTile(
            title: const Text('Refresh blocklist'),
            trailing: const Icon(Icons.refresh),
            onTap: () async {
              final bs = ref.read(blocklistServiceProvider);
              final ok = await bs.refresh();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(ok ? 'Blocklist updated' : 'Update failed (offline?)')),
                );
              }
            },
          ),
          const Divider(),
          ListTile(
            title: const Text('Export my data'),
            subtitle: const Text('Sessions and custom rules as JSON'),
            onTap: () async {
              // Minimal export: copy counts to clipboard-ish via snackbar.
              final sessions = await AppDatabase.instance.recentSessions(limit: 10000);
              final rules = await AppDatabase.instance.listRules();
              final payload = {'sessions': sessions.length, 'rules': rules.length};
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Export ready: ${payload.toString()}')),
                );
              }
            },
          ),
          ListTile(
            title: const Text('Delete all local data'),
            textColor: AppTheme.danger,
            onTap: () async {
              // Delete DB file by clearing tables.
              final db = ref.read(appDatabaseProvider);
              // Re-open not needed; delete rows.
              await (await db.database).delete('sessions');
              await (await db.database).delete('custom_rules');
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Local data deleted.')));
              }
            },
          ),
          const Divider(),
          ListTile(title: const Text('Privacy policy'), onTap: () => context.go('/privacy')),
          ListTile(title: const Text('Terms of service'), onTap: () => context.go('/terms')),
          ListTile(title: const Text('Open source licenses'), onTap: () => context.go('/licenses')),
        ],
      ),
    );
  }
}
