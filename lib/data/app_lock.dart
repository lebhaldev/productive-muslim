import 'package:local_auth/local_auth.dart';

/// How an unlock attempt ended.
enum UnlockResult {
  unlocked,

  /// Cancelled or not recognised; trying again may work.
  failed,

  /// The phone has no screen lock (any more), so nothing can be checked.
  noScreenLock,
}

/// The phone's own fingerprint, face, PIN or pattern; faked in tests.
class AppLock {
  AppLock([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  /// False when the phone has no screen lock set up.
  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<UnlockResult> unlock(String reason) async {
    if (!await available()) return UnlockResult.noScreenLock;
    try {
      return await _auth.authenticate(localizedReason: reason)
          ? UnlockResult.unlocked
          : UnlockResult.failed;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware => UnlockResult.noScreenLock,
        _ => UnlockResult.failed,
      };
    } catch (_) {
      return UnlockResult.failed;
    }
  }
}
