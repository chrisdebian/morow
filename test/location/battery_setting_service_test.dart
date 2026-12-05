import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morow/location/battery_setting_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = PlatformBatterySettingService.channel;

  late List<String> calls;

  void answerWith(Object? Function(MethodCall call) answer) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return answer(call);
    });
  }

  setUp(() => calls = []);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('PlatformBatterySettingService on Android', () {
    final service = PlatformBatterySettingService(isAndroid: true);

    test('isUnrestricted passes on the answer', () async {
      answerWith((_) => true);
      expect(await service.isUnrestricted(), isTrue);
      answerWith((_) => false);
      expect(await service.isUnrestricted(), isFalse);
      expect(calls, ['isUnrestricted', 'isUnrestricted']);
    });

    test('requestUnrestricted calls the right method', () async {
      answerWith((_) => true);
      expect(await service.requestUnrestricted(), isTrue);
      expect(calls, ['requestUnrestricted']);
    });

    test('openBatterySettings calls the right method', () async {
      answerWith((_) => true);
      expect(await service.openBatterySettings(), isTrue);
      expect(calls, ['openBatterySettings']);
    });

    test('a platform error reads as false', () async {
      answerWith((_) => throw PlatformException(code: 'oops'));
      expect(await service.isUnrestricted(), isFalse);
      expect(await service.requestUnrestricted(), isFalse);
    });

    test('a missing handler reads as false', () async {
      // No handler set: the call throws MissingPluginException.
      expect(await service.isUnrestricted(), isFalse);
      expect(await service.openBatterySettings(), isFalse);
    });

    test('a null answer reads as false', () async {
      answerWith((_) => null);
      expect(await service.isUnrestricted(), isFalse);
    });
  });

  group('PlatformBatterySettingService elsewhere', () {
    final service = PlatformBatterySettingService(isAndroid: false);

    test('reports unrestricted and never calls the channel', () async {
      answerWith((_) => false);
      expect(await service.isUnrestricted(), isTrue);
      expect(await service.requestUnrestricted(), isFalse);
      expect(await service.openBatterySettings(), isFalse);
      expect(calls, isEmpty);
    });
  });
}
