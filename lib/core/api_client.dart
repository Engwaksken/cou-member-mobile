import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'offline_store.dart';

/// Error returned by the member API, with a message that is safe to show to the member.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode = 0});

  final String message;
  final int statusCode;

  bool get isUnauthorized => statusCode == 401;

  /// The phone is offline or the server is down, so a saved page may be shown instead.
  bool get isUnavailable => statusCode == 0 || statusCode >= 500;

  @override
  String toString() => message;
}

/// Thin client for the church member API (`api/member/?action=...`).
class ApiClient {
  ApiClient({required this.baseUrl, this.offline, http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  /// Pages saved on the phone for when there is no internet.
  final OfflineStore? offline;

  /// What is saved for offline: the church's content and the user's own records. Church collections and other
  /// people's pledges are left out on purpose, so they are never kept on a phone.
  static const offlineActions = {
    'branding', 'me', 'dashboard', 'announcements', 'programs', 'tips', 'grow', 'fellowship', 'giving', 'pledges', 'notes',
    'notifications', 'family_church', 'prayers', 'daily_word', 'service_summaries', 'order_of_service', 'hymns', 'hymn',
  };

  /// Added to a page that came from the phone: when it was saved.
  static const savedAtKey = '_saved_at';

  /// Bearer token for signed-in requests.
  String? token;

  /// Called when the server rejects the token, so the app can return to sign-in.
  void Function()? onUnauthorized;

  static const _timeout = Duration(seconds: 20);

  /// Loads a page. Without internet, returns the copy saved on the phone (marked with [savedAtKey]) if there is one.
  Future<Map<String, dynamic>> get(String action, [Map<String, String> params = const {}]) async {
    Future<Map<String, dynamic>> load() => _send(() => _http.get(_uri(action, params), headers: _headers()));
    final pages = offline;
    if (pages == null || !offlineActions.contains(action)) return load();
    final key = params.isEmpty ? action : '$action?${Uri(queryParameters: params).query}';
    final owner = token;
    // A page that arrives after signing out, or for someone else, is neither saved nor shown from the phone.
    bool sameUser() => action == 'branding' || token == owner;
    try {
      final data = await load();
      if (sameUser()) unawaited(_save(pages, key, data));
      if (action == 'hymns') unawaited(saveSongs());
      return data;
    } on ApiException catch (e) {
      if (!e.isUnavailable) rethrow;
      final saved = await pages.read(key) ?? await _savedSong(pages, action, params);
      if (saved == null || !sameUser()) rethrow;
      return saved;
    }
  }

  static const _songsKey = 'hymn_texts';
  bool _savingSongs = false;

  /// Downloads every song with its words, so all of them open offline. The server sends them again only when a song changed.
  Future<void> saveSongs() async {
    final pages = offline;
    final owner = token;
    if (pages == null || owner == null || _savingSongs) return;
    _savingSongs = true;
    try {
      final version = (await pages.read(_songsKey))?['version'];
      final data = await _send(
        () => _http.get(_uri(_songsKey, {if (version is String) 'version': version}), headers: _headers()),
        timeout: const Duration(seconds: 90),
      );
      if (token == owner && data['unchanged'] != true) await _save(pages, _songsKey, data);
    } on ApiException {
      // Offline, or a website without this download yet: tried again when the app or the song list is next opened.
    } finally {
      _savingSongs = false;
    }
  }

  /// The song list or one song from the downloaded songs, for a page that was never opened online.
  Future<Map<String, dynamic>?> _savedSong(OfflineStore pages, String action, Map<String, String> params) async {
    if (action != 'hymns' && action != 'hymn') return null;
    final songs = await pages.read(_songsKey);
    final items = songs?['items'];
    if (songs == null || items is! List) return null;
    if (action == 'hymns') return {'items': items, savedAtKey: songs[savedAtKey]};
    for (final song in items) {
      if (song is Map && '${song['id']}' == params['id']) return {'hymn': song, savedAtKey: songs[savedAtKey]};
    }
    return null;
  }

  static const _pictureKey = 'background_picture';

  /// The picture at [url]: the copy on the phone when it is the same one, otherwise downloaded and kept for offline.
  /// Null when it cannot be loaded.
  Future<Uint8List?> picture(String url) async {
    final saved = await offline?.read(_pictureKey);
    if (saved != null && saved['url'] == url) return base64Decode('${saved['data']}');
    try {
      // No sign-in token: the picture is public.
      final response = await _http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      await offline?.write(_pictureKey, {'url': url, 'data': base64Encode(response.bodyBytes)});
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// Saves the profile that came with a sign-in, so the app knows the user offline straight away.
  Future<void> saveProfile(Map<String, dynamic> profile) async {
    if (offline != null) await _save(offline!, 'me', profile);
  }

  Future<void> _save(OfflineStore pages, String key, Map<String, dynamic> data) => pages.write(key, {
        for (final e in data.entries)
          // The church's money totals on the staff home page stay on the server.
          if (e.key != 'work') e.key: e.value,
        savedAtKey: DateTime.now().toIso8601String(),
      });

  Future<Map<String, dynamic>> post(String action, Map<String, dynamic> body) {
    return _send(() => _http.post(_uri(action), headers: _headers(json: true), body: jsonEncode(body)));
  }

  /// Uploads one file as multipart form data under [field], with any other form [values].
  Future<Map<String, dynamic>> upload(String action, String field, List<int> bytes, String filename,
      {Map<String, String> values = const {}, Duration timeout = const Duration(seconds: 60)}) {
    return _send(() async {
      final request = http.MultipartRequest('POST', _uri(action))
        ..headers.addAll(_headers())
        ..fields.addAll(values)
        ..files.add(http.MultipartFile.fromBytes(field, bytes, filename: filename));
      return http.Response.fromStream(await _http.send(request));
    }, timeout: timeout);
  }

  /// Downloads a private file, such as a voice note. It is not kept for offline.
  Future<Uint8List> download(String action, Map<String, String> params) async {
    final response = await _reach(() => _http.get(_uri(action, params), headers: _headers()), const Duration(seconds: 90));
    if (response.statusCode == 200 && !(response.headers['content-type'] ?? '').contains('json')) return response.bodyBytes;
    _read(response);
    throw ApiException('That could not be opened. Please try again.');
  }

  Uri _uri(String action, [Map<String, String> params = const {}]) {
    final base = Uri.parse(baseUrl);
    return base.replace(queryParameters: {...base.queryParameters, 'action': action, ...params});
  }

  Map<String, String> _headers({bool json = false}) => {
        'Accept': 'application/json',
        if (json) 'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
        // Some shared hosts strip Authorization; the API also accepts this header.
        'X-Auth-Token': ?token,
      };

  Future<Map<String, dynamic>> _send(Future<http.Response> Function() request, {Duration timeout = _timeout}) async =>
      _read(await _reach(request, timeout));

  /// The server's answer, or an [ApiException] saying why it could not be reached.
  Future<http.Response> _reach(Future<http.Response> Function() request, Duration timeout) async {
    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw ApiException('The church server took too long to respond. Please try again.');
    } on SocketException {
      throw ApiException('No internet connection. Check your connection and try again.');
    } on HandshakeException {
      throw ApiException("Could not make a secure connection to the church server. Check the phone's date and time.");
    } on http.ClientException {
      throw ApiException('Could not reach the church server. Please try again.');
    } on IOException {
      throw ApiException('Could not reach the church server. Please try again.');
    }
  }

  /// The data in a JSON answer; throws the server's message when it refused.
  Map<String, dynamic> _read(http.Response response) {
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } on FormatException {
      data = null;
    }

    if (response.statusCode == 200 && data != null && data['success'] == true) return data;

    final message = (data?['message'] as String?) ??
        (response.statusCode == 404
            ? 'The church server does not have the member app service yet (error 404).'
            : 'Something went wrong (error ${response.statusCode}).');
    if (response.statusCode == 401 && token != null) onUnauthorized?.call();
    throw ApiException(message, statusCode: response.statusCode);
  }
}
