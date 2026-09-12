import 'package:flutter_test/flutter_test.dart';
import 'package:morow/settings/whats_new.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('fresh install (no stored version) never shows a sheet', () async {
    final result = await nextWhatsNewVersion('0.8.13');
    expect(result, isNull);
  });

  test('fresh install still records the current version as seen', () async {
    await nextWhatsNewVersion('0.8.13');
    // Same version again — no stored-version change should trigger a show.
    final result = await nextWhatsNewVersion('0.8.13');
    expect(result, isNull);
  });

  test('shows the sheet when the version changed and notes exist', () async {
    SharedPreferences.setMockInitialValues({
      'whats_changed_last_seen_version': '0.8.12',
    });
    final result = await nextWhatsNewVersion('0.8.13');
    expect(result, '0.8.13');
  });

  test(
    'does not re-show once the new version has been recorded seen',
    () async {
      SharedPreferences.setMockInitialValues({
        'whats_changed_last_seen_version': '0.8.12',
      });
      await nextWhatsNewVersion('0.8.13'); // first call marks 0.8.13 as seen
      final second = await nextWhatsNewVersion('0.8.13');
      expect(second, isNull);
    },
  );

  test(
    'does not show a sheet for a version with no curated notes, '
    'but still records it as seen',
    () async {
      SharedPreferences.setMockInitialValues({
        'whats_changed_last_seen_version': '0.8.12',
      });
      final result = await nextWhatsNewVersion('9.9.9');
      expect(result, isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('whats_changed_last_seen_version'), '9.9.9');
    },
  );
}
