import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// SharedPreferences key: set once the one-time "keep recording with the
/// screen locked?" question has been answered (roadmap item 11.6).
const kBatteryPromptShownKey = 'battery_prompt_shown';

/// Android's battery setting for MOROW.
///
/// The default ("Optimised") holds back GPS fixes while the screen is
/// locked, which leaves long straight lines in recorded walks (roadmap
/// item 11). Abstracted so screens can be tested without a phone.
abstract class BatterySettingService {
  /// False where the platform has no such setting (not Android), so
  /// screens can leave the subject out.
  bool get hasSetting;

  /// True when MOROW may run unrestricted (or the platform has no such
  /// setting). False if the answer can't be read.
  Future<bool> isUnrestricted();

  /// Shows Android's "let this app run in the background?" request.
  /// Returns false if the request couldn't be shown.
  Future<bool> requestUnrestricted();

  /// Opens Android's battery optimisation list, so the user can change the
  /// setting later (an app can't take the exemption back itself).
  /// Returns false if the screen couldn't be opened.
  Future<bool> openBatterySettings();
}

/// Production implementation: talks to `MainActivity.kt` over a method
/// channel. On anything but Android it reports "unrestricted" and does
/// nothing, so no question is ever asked there.
class PlatformBatterySettingService implements BatterySettingService {
  /// Creates the service. [isAndroid] is for tests.
  PlatformBatterySettingService({bool? isAndroid})
    : _isAndroid = isAndroid ?? Platform.isAndroid;

  /// Channel name; must match `BATTERY_CHANNEL` in `MainActivity.kt`.
  static const channel = MethodChannel('org.morow.morow/battery');

  final bool _isAndroid;

  @override
  bool get hasSetting => _isAndroid;

  @override
  Future<bool> isUnrestricted() async {
    if (!_isAndroid) return true;
    return _call('isUnrestricted');
  }

  @override
  Future<bool> requestUnrestricted() async {
    if (!_isAndroid) return false;
    return _call('requestUnrestricted');
  }

  @override
  Future<bool> openBatterySettings() async {
    if (!_isAndroid) return false;
    return _call('openBatterySettings');
  }

  Future<bool> _call(String method) async {
    try {
      return await channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
