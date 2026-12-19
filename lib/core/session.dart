import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';
import 'format.dart';

/// Where the sign-in token is kept between app launches.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

/// Stores the token in the device keychain/keystore.
class SecureTokenStore implements TokenStore {
  static const _key = 'member_api_token';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// A sign-in waiting for the code emailed to the member.
class PendingSignIn {
  const PendingSignIn({required this.challenge, required this.maskedEmail, required this.message});

  final String challenge;
  final String maskedEmail;
  final String message;
}

enum SessionStatus { loading, signedOut, signedIn }

/// Signed-in state for the whole app.
class Session extends ChangeNotifier {
  Session({required this.api, required this.store}) {
    api.onUnauthorized = _expire;
  }

  final ApiClient api;
  final TokenStore store;

  SessionStatus status = SessionStatus.loading;
  Map<String, dynamic> member = const {};

  /// Shown on the sign-in screen after the server ends the session.
  String? notice;

  /// Called each time a member is signed in or a saved sign-in is restored (used to register for push).
  void Function()? onSignedIn;

  /// Restores a saved sign-in, checking with the server that it is still valid.
  Future<void> restore() async {
    String? saved;
    try {
      saved = await store.read();
    } catch (e) {
      // The keystore can be unreadable on a real device (for example after a backup restore).
      debugPrint('Could not read the saved sign-in: $e');
      await _clearStore();
    }
    if (saved == null || saved.isEmpty) {
      _set(SessionStatus.signedOut);
      return;
    }
    api.token = saved;
    try {
      final data = await api.get('me');
      member = asMap(data['member']);
      _set(SessionStatus.signedIn);
      onSignedIn?.call();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await _forget();
      } else {
        // Offline or server trouble: keep the member signed in and let screens retry.
        _set(SessionStatus.signedIn);
      }
    } catch (e) {
      // Never leave the app on the loading screen.
      debugPrint('Could not restore the sign-in: $e');
      _set(SessionStatus.signedIn);
    }
  }

  /// Signs in with a membership number. Returns a [PendingSignIn] when the server asks for the emailed
  /// code (members who also hold another role), otherwise null once signed in.
  Future<PendingSignIn?> signIn(String identifier, String password) async {
    final data = await api.post('login', {
      'identifier': identifier.trim(),
      'password': password,
      'device_name': 'Mobile app (${defaultTargetPlatform.name})',
    });
    if (data['requires_code'] == true) {
      return PendingSignIn(
        challenge: '${data['challenge']}',
        maskedEmail: '${data['masked_email'] ?? ''}',
        message: '${data['message'] ?? 'We emailed you a sign-in code.'}',
      );
    }
    await _signedIn(data);
    return null;
  }

  /// Finishes a sign-in with the code from the email.
  Future<void> verifyCode(PendingSignIn pending, String code) async {
    final data = await api.post('verify_login_code', {'challenge': pending.challenge, 'code': code.trim()});
    await _signedIn(data);
  }

  /// Emails a new code for a pending sign-in; returns the server's message.
  Future<String> resendCode(PendingSignIn pending) async {
    final data = await api.post('resend_login_code', {'challenge': pending.challenge});
    return '${data['message'] ?? 'A new code was sent.'}';
  }

  Future<void> _signedIn(Map<String, dynamic> data) async {
    final token = data['token'] as String;
    api.token = token;
    try {
      await store.write(token);
    } catch (e) {
      // Stay signed in for this launch even if the device cannot save the token.
      debugPrint('Could not save the sign-in: $e');
    }
    member = asMap(data['member']);
    notice = null;
    _set(SessionStatus.signedIn);
    onSignedIn?.call();
  }

  /// Replaces the signed-in member's details after the member edits their profile.
  void updateMember(Map<String, dynamic> value) {
    member = value;
    notifyListeners();
  }

  Future<void> signOut() async {
    try {
      await api.post('logout', const {});
    } on ApiException {
      // Sign out on this device even if the server cannot be reached.
    }
    await _forget();
  }

  void _expire() {
    notice = 'Your session has ended. Please sign in again.';
    _forget();
  }

  Future<void> _forget() async {
    api.token = null;
    member = const {};
    await _clearStore();
    _set(SessionStatus.signedOut);
  }

  Future<void> _clearStore() async {
    try {
      await store.clear();
    } catch (e) {
      debugPrint('Could not clear the saved sign-in: $e');
    }
  }

  void _set(SessionStatus value) {
    status = value;
    notifyListeners();
  }
}
