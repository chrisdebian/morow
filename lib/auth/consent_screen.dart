import 'dart:async';

import 'package:flutter/material.dart';
import 'package:morow/auth/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// URL of the full privacy notice, hosted alongside the source code.
const _privacyNoticeUrl =
    'https://codeberg.org/morow/morow/src/branch/main/docs/privacy_notice.md';

/// First-run GDPR consent screen.
///
/// The user must accept before any personal data is collected.
/// Declining shows a notice that MOROW cannot function without consent.
class ConsentScreen extends StatelessWidget {
  const ConsentScreen({super.key});

  Future<void> _accept(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('gdpr_consent', true);
    await prefs.setInt('gdpr_consent_version', 1);
    if (!context.mounted) return;
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      ),
    );
  }

  Future<void> _openPrivacyNotice() => launchUrl(
    Uri.parse(_privacyNoticeUrl),
    mode: LaunchMode.externalApplication,
  );

  Future<void> _decline(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Consent required'),
        content: const Text(
          'MOROW cannot function without your consent to collect location '
          'and walk data. You can close the app or review the privacy notice '
          'and return when you are ready.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Back'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Before you start')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Why your journey matters',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            const Text(
              'Not every public right of way is accurately recorded in '
              'OpenStreetMap, the open map data MOROW and many other apps '
              'rely on. A path that is missing, mistagged, or hard to find '
              'risks looking unmapped, being left off routing apps, or '
              'being harder to defend if its status is ever challenged.\n\n'
              'Every journey you complete and upload, whether on foot, by '
              'bike, on horseback, or by 4x4, becomes real, dated evidence '
              'that a path exists and is in use, helping keep it correctly '
              'mapped for everyone, not just MOROW users.',
            ),
            const SizedBox(height: 32),
            const Text(
              'Your data and privacy',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            const Text(
              'MOROW records your GPS location during a journey, then '
              'uploads a GPS trace to OpenStreetMap afterwards.\n\n'
              'We collect only what is needed:\n'
              '  •  Your OSM username\n'
              '  •  GPS location during journeys\n'
              '  •  Journey records (path, distance, points earned)\n\n'
              'We do not sell your data, show you adverts, or share your '
              'information with third parties other than OpenStreetMap and '
              'our UK hosting provider (Mythic Beasts).\n\n'
              'You can withdraw consent and delete your data at any time '
              'by contacting cjhandrew@gmail.com.',
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () => unawaited(_openPrivacyNotice()),
              child: Text(
                'Read the full privacy notice',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => unawaited(_accept(context)),
                child: const Text('I understand and accept'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => unawaited(_decline(context)),
                child: const Text('Decline'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
