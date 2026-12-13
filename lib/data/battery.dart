import 'package:flutter/services.dart';

/// Android's battery optimisation for Nurday. Some phones stop scheduled
/// alerts for apps that are "optimised"; the user can exempt Nurday in
/// Android's own settings. No permission is needed to check or to open them.
abstract interface class BatteryHelper {
  /// True when Nurday is exempt from battery optimisation; null when unknown
  /// (not Android, or the check failed).
  Future<bool?> unrestricted();

  /// Opens Android's settings where Nurday's battery use can be changed.
  /// Call only on a tap. Returns false if nothing could be opened.
  Future<bool> openSettings();
}

class AndroidBatteryHelper implements BatteryHelper {
  static const _channel = MethodChannel('nurday/battery');

  @override
  Future<bool?> unrestricted() async {
    try {
      return await _channel.invokeMethod<bool>('isIgnoring');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> openSettings() async {
    try {
      return await _channel.invokeMethod<bool>('open') ?? false;
    } catch (_) {
      return false;
    }
  }
}
