import 'dart:convert';
import 'dart:io';

import 'package:cou_member_app/core/api_client.dart';
import 'package:cou_member_app/core/offline_store.dart';
import 'package:cou_member_app/core/session.dart';
import 'package:cou_member_app/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'app_test.dart';

class MemoryOfflineStore implements OfflineStore {
  final pages = <String, String>{};

  @override
  Future<Map<String, dynamic>?> read(String key) async => pages[key] == null ? null : jsonDecode(pages[key]!) as Map<String, dynamic>;

  @override
  Future<void> write(String key, Map<String, dynamic> value) async => pages[key] = jsonEncode(value);

  @override
  Future<void> clear() async => pages.clear();
}

/// The phone's connection, switched off to test the app without internet.
var online = true;

Session offlineSession(OfflineStore pages, {String? savedToken, FakeFingerprint? fingerprint}) => Session(
      api: ApiClient(
        baseUrl: 'https://example.test/api/member/',
        offline: pages,
        httpClient: MockClient((r) async => online ? fakeApi(r) : throw const SocketException('offline')),
      ),
      store: MemoryTokenStore(savedToken),
      fingerprint: fingerprint,
    );

void main() {
  setUp(() => online = true);

  testWidgets('a member who did not sign out opens the app and saved pages offline', (tester) async {
    final pages = MemoryOfflineStore();
    final first = offlineSession(pages, savedToken: validToken);
    await first.restore();
    await tester.pumpWidget(MemberApp(session: first));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());

    online = false;
    final again = offlineSession(pages, savedToken: validToken);
    await again.restore();
    expect(again.status, SessionStatus.signedIn);
    expect(again.displayName, 'Mary Member');
    await tester.pumpWidget(MemberApp(session: again));
    await tester.pumpAndSettle();
    expect(find.textContaining(', Mary'), findsOneWidget);
    expect(find.textContaining('Showing what was saved on'), findsOneWidget);

    online = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Showing what was saved on'), findsNothing);
  });

  test('signing in is enough to know the member offline, and the token is not kept with the pages', () async {
    final pages = MemoryOfflineStore();
    await offlineSession(pages).signIn('RCOU-2026-0001', 'Member@123');
    expect(pages.pages.values.join(), isNot(contains(validToken)));
    online = false;
    final again = offlineSession(pages, savedToken: validToken);
    await again.restore();
    expect(again.displayName, 'Mary Member');
  });

  test('signing out removes the saved pages, also with fingerprint sign-in on', () async {
    for (final finger in [null, FakeFingerprint()]) {
      final pages = MemoryOfflineStore();
      final session = offlineSession(pages, savedToken: validToken, fingerprint: finger);
      await session.restore();
      if (finger != null) expect(await session.setFingerprint(true), isNull);
      await session.api.get('prayers');
      expect(pages.pages, isNotEmpty);
      await session.signOut();
      expect(pages.pages, isEmpty);
    }
  });

  test('a sign-in the server ended removes the saved pages', () async {
    final pages = MemoryOfflineStore()..pages['me'] = '{}';
    final session = offlineSession(pages, savedToken: 'b' * 64);
    await session.restore();
    expect(session.status, SessionStatus.signedOut);
    expect(pages.pages, isEmpty);
  });

  test('a page that arrives after sign-out is not saved', () async {
    final pages = MemoryOfflineStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api/member/',
      offline: pages,
      httpClient: MockClient((r) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return fakeApi(r);
      }),
    )..token = validToken;
    final page = api.get('prayers');
    api.token = null;
    await page;
    expect(pages.pages, isEmpty);
  });

  test('all songs are downloaded once and open offline without being opened before', () async {
    final pages = MemoryOfflineStore();
    final asked = <String?>[];
    var version = 'v1';
    final api = ApiClient(
      baseUrl: 'https://example.test/api/member/',
      offline: pages,
      httpClient: MockClient((r) async {
        if (!online) throw const SocketException('offline');
        asked.add(r.url.queryParameters['version']);
        if (asked.last == version) return http.Response('{"success":true,"unchanged":true,"version":"$version"}', 200);
        return http.Response('{"success":true,"version":"$version","items":[{"id":7,"title":"Song $version","lyrics":"Words"}]}', 200);
      }),
    )..token = validToken;
    await api.saveSongs();
    await api.saveSongs();
    expect(asked, [null, 'v1']);
    online = false;
    await api.saveSongs();
    expect(((await api.get('hymns'))['items'] as List).single['title'], 'Song v1');
    final song = await api.get('hymn', {'id': '7'});
    expect(song['hymn']['lyrics'], 'Words');
    expect(song[ApiClient.savedAtKey], isNotNull);
    await expectLater(api.get('hymn', {'id': '8'}), throwsA(isA<ApiException>()));
    online = true;
    version = 'v2';
    await api.saveSongs();
    online = false;
    expect((await api.get('hymn', {'id': '7'}))['hymn']['title'], 'Song v2');
  });

  test('songs are not saved after sign-out, nor when the website has no download yet', () async {
    for (final status in [200, 404]) {
      final pages = MemoryOfflineStore();
      final api = ApiClient(
        baseUrl: 'https://example.test/api/member/',
        offline: pages,
        httpClient: MockClient((r) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(status == 200 ? '{"success":true,"version":"v1","items":[]}' : '{"success":false,"message":"Unknown action."}', status);
        }),
      )..token = validToken;
      final saving = api.saveSongs();
      if (status == 200) api.token = null;
      await saving;
      expect(pages.pages, isEmpty);
    }
  });

  test('church collections and money totals are never saved', () async {
    final pages = MemoryOfflineStore();
    final api = ApiClient(
      baseUrl: 'https://example.test/api/member/',
      offline: pages,
      httpClient: MockClient((r) async => online
          ? http.Response('{"success":true,"work":{"offertory":{"this_month":987654}},"items":[]}', 200)
          : throw const SocketException('offline')),
    )..token = validToken;
    expect((await api.get('dashboard'))['work'], isNotNull);
    await api.get('staff_pledges');
    expect(pages.pages.keys, ['dashboard']);
    expect(pages.pages.values.join(), isNot(contains('987654')));
    online = false;
    await expectLater(api.get('staff_pledges'), throwsA(isA<ApiException>()));
  });

  test('pages are kept apart, survive a restart and are cleared from the phone', () async {
    final folder = await Directory.systemTemp.createTemp('offline_test');
    addTearDown(() => folder.delete(recursive: true));
    final store = FileOfflineStore(folder: () async => folder);
    await store.write('hymn?id=1', {'title': 'One'});
    await store.write('hymn?id=2', {'title': 'Two'});
    final reopened = FileOfflineStore(folder: () async => folder);
    expect(await reopened.read('hymn?id=1'), {'title': 'One'});
    expect(await reopened.read('hymn?id=2'), {'title': 'Two'});
    expect(await reopened.read('hymn?id=3'), isNull);
    // Not awaited: the sign-out still wins over a page being saved.
    reopened.write('hymn?id=3', {'title': 'Three'});
    await reopened.clear();
    expect(await reopened.read('hymn?id=1'), isNull);
    expect(await reopened.read('hymn?id=3'), isNull);
  });
}
