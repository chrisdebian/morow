import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/councildata/council_open_data_service.dart';

class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this._contents);

  final String _contents;

  @override
  Future<ByteData> load(String key) async {
    final bytes = utf8.encode(_contents);
    return ByteData.view(Uint8List.fromList(bytes).buffer);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async => _contents;
}

void main() {
  group('CouncilOpenDataEntry.fromJson', () {
    test('parses all fields', () {
      final entry = CouncilOpenDataEntry.fromJson({
        'name': 'Wiltshire',
        'type': 'UTA',
        'isOpen': true,
        'statusNote': 'Data available under an open licence',
      });

      expect(entry.name, 'Wiltshire');
      expect(entry.type, 'UTA');
      expect(entry.isOpen, isTrue);
      expect(entry.statusNote, 'Data available under an open licence');
    });
  });

  group('CouncilOpenDataService.fetchEntries', () {
    test('parses a JSON asset into a list of entries', () async {
      final json = jsonEncode([
        {
          'name': 'Wiltshire',
          'type': 'UTA',
          'isOpen': true,
          'statusNote': 'Data available under an open licence',
        },
        {
          'name': 'Barnet',
          'type': 'LBO',
          'isOpen': false,
          'statusNote': 'Not yet publicly available',
        },
      ]);
      final service = CouncilOpenDataService(bundle: _FakeAssetBundle(json));

      final entries = await service.fetchEntries();

      expect(entries, hasLength(2));
      expect(entries[0].name, 'Wiltshire');
      expect(entries[0].isOpen, isTrue);
      expect(entries[1].name, 'Barnet');
      expect(entries[1].isOpen, isFalse);
    });

    test('returns an empty list for an empty JSON array', () async {
      final service = CouncilOpenDataService(bundle: _FakeAssetBundle('[]'));

      final entries = await service.fetchEntries();

      expect(entries, isEmpty);
    });
  });
}
