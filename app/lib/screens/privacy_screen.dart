import 'package:flutter/material.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: const SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Text(
          'FocusShield filters ads on-device. We do not store browsing history, '
          'DNS queries, or page content. The only data stored locally is your focus '
          'sessions, custom rules, and entitlement token. No analytics or tracking SDKs '
          'are included. Network requests are limited to blocklist updates and purchase '
          'verification. You can export or delete your local data at any time from Settings.',
        ),
      ),
    );
  }
}
