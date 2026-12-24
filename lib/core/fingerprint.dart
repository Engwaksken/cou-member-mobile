import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Fingerprint check for signing in. The password is never kept: the saved sign-in stays in the phone's
/// secure storage and the app opens it only after the phone has recognised the fingerprint.
abstract class Fingerprint {
  /// True when the phone has a reader and at least one fingerprint is set up on it.
  Future<bool> available();

  /// Asks for the fingerprint. Returns null when it matched, '' when it was cancelled, otherwise what went wrong.
  Future<String?> confirm(String reason);

  /// The account that turned fingerprint sign-in on, or null.
  Future<String?> readOwner();
  Future<void> writeOwner(String? owner);
}

class DeviceFingerprint implements Fingerprint {
  static const _key = 'fingerprint_owner';
  final _storage = const FlutterSecureStorage();
  final _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      return await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (e) {
      debugPrint('Could not check for a fingerprint reader: $e');
      return false;
    }
  }

  @override
  Future<String?> confirm(String reason) async {
    try {
      final ok = await _auth.authenticate(localizedReason: reason, biometricOnly: true, persistAcrossBackgrounding: true);
      return ok ? null : 'Your fingerprint was not recognised. Try again or use your password.';
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout ||
        LocalAuthExceptionCode.authInProgress ||
        LocalAuthExceptionCode.userRequestedFallback =>
          '',
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout =>
          'Too many tries. Unlock your phone with its PIN first, or use your password.',
        _ => 'The fingerprint reader could not be used. Please use your password.',
      };
    } catch (e) {
      debugPrint('Fingerprint check failed: $e');
      return 'The fingerprint reader could not be used. Please use your password.';
    }
  }

  @override
  Future<String?> readOwner() => _storage.read(key: _key);

  @override
  Future<void> writeOwner(String? owner) => owner == null ? _storage.delete(key: _key) : _storage.write(key: _key, value: owner);
}
