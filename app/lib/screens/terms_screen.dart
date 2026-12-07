import 'package:flutter/material.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Terms')),
      body: const SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Text(
          'FocusShield is provided "as is". The one-time unlock is a non-consumable '
          'purchase tied to your store account. Refunds follow the Apple/Google store '
          'policies. System-wide blocking on iOS is limited to Safari and in-app WebView. '
          'Do not use FocusShield as a substitute for parental controls or security software.',
        ),
      ),
    );
  }
}
