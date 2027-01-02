import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';
import 'fingerprint.dart';
import 'format.dart';
import 'voice_notes.dart';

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

enum SessionStatus { loading, signedOut, signedIn }

/// What the signed-in login may see, from the server's `account` block.
class Account {
  const Account(this.data);

  final Map<String, dynamic> data;

  /// False for website users (staff, leaders, admins) without a member record: they get the Word, church news and
  /// their account, but no pledges, notes or notifications.
  /// Older servers send no account block; their sign-ins are always members.
  bool get isMember => data.isEmpty ? true : data['is_member'] == true;

  /// Unions the member belongs to: `fathers`, `mothers`.
  List<String> get unions => List<String>.from(data['unions'] as List? ?? const []);

  String get role => '${data['role'] ?? ''}'.trim();
  String get fullName => '${data['full_name'] ?? ''}'.trim();
  String get username => '${data['username'] ?? ''}'.trim();

  /// True after signing in with the starting password, until the member creates their own.
  bool get mustChangePassword => data['must_change_password'] == true;
}

/// A sign-in waiting for the code emailed to the user.
class PendingSignIn {
  const PendingSignIn({required this.challenge, required this.maskedEmail, required this.message});

  final String challenge;
  final String maskedEmail;
  final String message;
}

/// Signed-in state for the whole app.
class Session extends ChangeNotifier {
  Session({required this.api, required this.store, this.fingerprint, this.voice}) {
    api.onUnauthorized = _expire;
  }

  final ApiClient api;
  final TokenStore store;
  final Fingerprint? fingerprint;

  /// Records and plays voice notes; null where the phone cannot.
  final VoiceNotes? voice;

  /// Whether this phone can check a fingerprint, and whether the signed-in user turned it on.
  bool fingerprintAvailable = false;
  bool fingerprintOn = false;

  /// The saved sign-in, waiting for the fingerprint before it is used.
  String? _lockedToken;
  bool get fingerprintReady => _lockedToken != null;

  /// True once after the app opens, so the sign-in page asks for the fingerprint by itself.
  bool promptFingerprint = false;

  /// Ticked on the sign-in page: turn fingerprint sign-in on once signed in.
  bool wantFingerprint = false;

  SessionStatus status = SessionStatus.loading;

  /// Member profile.
  Map<String, dynamic> member = const {};
  Account account = const Account({});

  /// Church name and logo from the website's site settings, once signed in.
  String churchName = '';
  String logoUrl = '';

  /// The background picture uploaded on the website, once it is on the phone; null for the standard graphics.
  ImageProvider? background;

  /// How much of the background colour covers that picture, from 0 (none) to 1.
  double backgroundFade = .75;
  String? _backgroundUrl;

  /// The starting password just typed, needed to replace it. Kept in memory only.
  String? _startingPassword;

  /// Whether the member must also confirm the phone number the church has for them.
  bool confirmPhone = false;

  /// Shown on the sign-in screen after the server ends the session.
  String? notice;

  /// Called each time someone is signed in or a saved sign-in is restored (used to register for push).
  void Function()? onSignedIn;

  /// Name shown in menus and greetings.
  String get displayName {
    final name = '${member['full_name'] ?? ''}'.trim();
    return name.isNotEmpty ? name : (account.fullName.isNotEmpty ? account.fullName : 'Friend');
  }

  /// Loads the background picture set in the website's site settings.
  Future<void> loadBranding() async {
    try {
      final data = await api.get('branding');
      await _loadBackground(asMap(data['church']));
    } on ApiException catch (e) {
      debugPrint('Could not load church branding: ${e.message}');
    }
  }

  Future<void> _loadBackground(Map<String, dynamic> church) async {
    final url = '${church['background_url'] ?? ''}'.trim();
    backgroundFade = switch (church['background_fade']) { final num n => (n / 100).clamp(0, 1).toDouble(), _ => .75 };
    if (url != _backgroundUrl) {
      final bytes = url.isEmpty ? null : await api.picture(url);
      if (url.isNotEmpty && bytes == null) return;
      _backgroundUrl = url;
      // Decoded no larger than a phone screen needs, whatever size was uploaded.
      background = bytes == null
          ? null
          : ResizeImage(MemoryImage(bytes), width: 2400, height: 2400, policy: ResizeImagePolicy.fit);
    }
    notifyListeners();
  }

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
      fingerprintAvailable = await fingerprint?.available() ?? false;
      _set(SessionStatus.signedOut);
      return;
    }
    String? owner;
    try {
      fingerprintAvailable = await fingerprint?.available() ?? false;
      owner = await fingerprint?.readOwner();
    } catch (e) {
      debugPrint('Could not read the fingerprint setting: $e');
    }
    if (owner != null && owner.isNotEmpty) {
      if (!fingerprintAvailable) {
        // The fingerprints were removed from the phone: only the password opens the app now.
        await _forget();
        return;
      }
      _lockedToken = saved;
      promptFingerprint = true;
      _set(SessionStatus.signedOut);
      return;
    }
    api.token = saved;
    await _resume();
  }

  /// Opens the saved sign-in with the fingerprint. Returns null when it worked, otherwise what to tell the user
  /// ('' when they cancelled).
  Future<String?> unlock() async {
    final saved = _lockedToken;
    if (saved == null || fingerprint == null) return '';
    final problem = await fingerprint!.confirm('Sign in to the church app');
    if (problem != null) return problem;
    // A password sign-in may have finished while the fingerprint was being asked for.
    if (_lockedToken != saved) return '';
    _lockedToken = null;
    notice = null;
    fingerprintOn = true;
    api.token = saved;
    await _resume();
    return null;
  }

  /// Turns fingerprint sign-in on (after checking the fingerprint) or off for the signed-in user.
  Future<String?> setFingerprint(bool on) async {
    if (fingerprint == null) return '';
    if (on) {
      final problem = await fingerprint!.confirm('Turn on fingerprint sign-in');
      if (problem != null) return problem;
      if (status != SessionStatus.signedIn) return '';
    }
    try {
      await fingerprint!.writeOwner(on ? _identity : null);
    } catch (e) {
      debugPrint('Could not save the fingerprint setting: $e');
      return 'This phone could not save the setting. Please try again.';
    }
    fingerprintOn = on;
    notifyListeners();
    return null;
  }

  String get _identity => '${member['id'] ?? ''}|${account.username}';

  /// After a password sign-in: fingerprint sign-in stays on only for the person who turned it on.
  Future<void> _checkFingerprintOwner() async {
    if (fingerprint == null) return;
    try {
      final owner = await fingerprint!.readOwner();
      fingerprintOn = fingerprintAvailable && owner == _identity;
      if (owner != null && !fingerprintOn) await fingerprint!.writeOwner(null);
    } catch (e) {
      fingerprintOn = false;
      debugPrint('Could not read the fingerprint setting: $e');
    }
    final wanted = wantFingerprint;
    wantFingerprint = false;
    if (wanted && !fingerprintOn && fingerprintAvailable) await setFingerprint(true);
  }

  /// Ends the saved sign-in that a password sign-in has replaced.
  Future<void> _revokeLocked() async {
    final old = _lockedToken;
    if (old == null) return;
    _lockedToken = null;
    final expired = api.onUnauthorized;
    api.onUnauthorized = null;
    api.token = old;
    try {
      await api.post('logout', const {});
    } on ApiException catch (e) {
      debugPrint('Could not end the earlier sign-in: ${e.message}');
    } finally {
      api.onUnauthorized = expired;
    }
  }

  /// Checks the token in use with the server and opens the app. Offline, the profile saved on the phone is used.
  Future<void> _resume() async {
    try {
      _apply(await api.get('me'));
      if (account.mustChangePassword) {
        // The app was closed before a password was created: start again from the sign-in screen.
        await _forget();
        return;
      }
      _set(SessionStatus.signedIn);
      onSignedIn?.call();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await _forget();
      } else {
        // Offline or server trouble with no saved profile: stay signed in and let screens retry.
        _set(SessionStatus.signedIn);
      }
    } catch (e) {
      // Never leave the app on the loading screen.
      debugPrint('Could not restore the sign-in: $e');
      _set(SessionStatus.signedIn);
    }
  }

  /// Signs in with a member number or pledge number. Returns a [PendingSignIn] when the server asks for the
  /// emailed code (members who also hold another role), otherwise null once signed in.
  Future<PendingSignIn?> signIn(String identifier, String password) async {
    final data = await api.post('login', {
      'identifier': identifier.trim(),
      'password': password,
      // The website lets the starting password in only for apps that have the page to replace it.
      'can_create_password': true,
      'device_name': 'Mobile app (${defaultTargetPlatform.name})',
    });
    _startingPassword = password;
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
    await _revokeLocked();
    api.token = token;
    try {
      await store.write(token);
    } catch (e) {
      // Stay signed in for this launch even if the device cannot save the token.
      debugPrint('Could not save the sign-in: $e');
    }
    // Nothing saved for an earlier user may be shown to this one.
    await api.offline?.clear();
    // That removed the background picture too: keep it on the phone again.
    _backgroundUrl = null;
    unawaited(loadBranding());
    _apply(data);
    if (!account.mustChangePassword) {
      await api.saveProfile({'member': data['member'], 'account': data['account'], 'church': data['church']});
    }
    confirmPhone = data['confirm_phone'] == true;
    notice = null;
    if (!account.mustChangePassword) _startingPassword = null;
    _set(SessionStatus.signedIn);
    if (account.mustChangePassword) return;
    onSignedIn?.call();
    await _checkFingerprintOwner();
  }

  /// Replaces the starting password with the member's own, which opens the rest of the app.
  Future<void> createPassword(String password, String confirm, {String phone = ''}) async {
    await api.post('change_password', {
      'current_password': _startingPassword ?? '',
      'new_password': password,
      'confirm_password': confirm,
      if (confirmPhone) 'phone': phone.trim(),
    });
    _startingPassword = null;
    confirmPhone = false;
    try {
      // The server sends the full profile only now.
      _apply(await api.get('me'));
      notifyListeners();
    } on ApiException catch (e) {
      debugPrint('Could not load the profile: ${e.message}');
      updateAccount({...account.data, 'must_change_password': false});
    }
    onSignedIn?.call();
    await _checkFingerprintOwner();
  }

  void _apply(Map<String, dynamic> data) {
    member = asMap(data['member']);
    account = Account(asMap(data['account']));
    final church = data['church'];
    if (church is Map) {
      final name = '${church['name'] ?? ''}'.trim();
      if (name.isNotEmpty) churchName = name;
      final logo = '${church['logo_url'] ?? ''}'.trim();
      if (logo.isNotEmpty) logoUrl = logo;
    }
  }

  /// Replaces the signed-in profile after it is edited or reloaded.
  void updateMember(Map<String, dynamic> value) {
    member = value;
    notifyListeners();
  }

  /// Replaces the account block (for example when the profile is reloaded and permissions changed).
  void updateAccount(Object? value) {
    if (value is! Map) return;
    account = Account(Map<String, dynamic>.from(value));
    notifyListeners();
  }

  /// Signs out. With fingerprint sign-in on, the sign-in is kept locked on this phone for the next fingerprint.
  Future<void> signOut() async {
    if (fingerprintOn && api.token != null) {
      _lockedToken = api.token;
      api.token = null;
      _startingPassword = null;
      fingerprintOn = false;
      member = const {};
      account = const Account({});
      await api.offline?.clear();
      _set(SessionStatus.signedOut);
      return;
    }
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
    _lockedToken = null;
    fingerprintOn = false;
    _startingPassword = null;
    member = const {};
    account = const Account({});
    await _clearStore();
    await api.offline?.clear();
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
