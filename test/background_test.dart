import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cou_member_app/core/api_client.dart';
import 'package:cou_member_app/core/offline_store.dart';
import 'package:cou_member_app/core/session.dart';
import 'package:cou_member_app/core/theme.dart';

class _Pages implements OfflineStore {
  final pages = <String, String>{};
  @override
  Future<Map<String, dynamic>?> read(String key) async =>
      pages[key] == null ? null : jsonDecode(pages[key]!) as Map<String, dynamic>;
  @override
  Future<void> write(String key, Map<String, dynamic> value) async => pages[key] = jsonEncode(value);
  @override
  Future<void> clear() async => pages.clear();
}

class _NoToken implements TokenStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String token) async {}
  @override
  Future<void> clear() async {}
}

/// A 1 x 1 red picture.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==');

void main() {
  late _Pages pages;
  late String url;
  late bool online;
  late List<int> picture;
  late int downloads;

  setUp(() {
    pages = _Pages();
    url = 'https://church.test/a.png';
    online = true;
    picture = _png;
    downloads = 0;
  });

  Session session() => Session(
        store: _NoToken(),
        api: ApiClient(
          baseUrl: 'https://church.test/api/',
          offline: pages,
          httpClient: MockClient((request) async {
            if (!online) throw http.ClientException('offline');
            if (request.url.path.endsWith('.png')) {
              downloads++;
              return http.Response.bytes(picture, 200);
            }
            if (request.url.queryParameters['action'] == 'login') {
              return http.Response(jsonEncode({'success': true, 'token': 't', 'member': {}, 'account': {}}), 200);
            }
            return http.Response(jsonEncode({'success': true, 'church': {'background_url': url, 'background_fade': 50}}), 200);
          }),
        ),
      );

  test('the uploaded background is downloaded once, opens offline and can be removed', () async {
    final first = session();
    await first.loadBranding();
    expect(first.background, isNotNull);
    expect(first.backgroundFade, .5);

    online = false;
    final offline = session();
    await offline.loadBranding();
    expect(offline.background, isNotNull);
    expect(downloads, 1);

    online = true;
    url = 'https://church.test/b.png';
    await offline.loadBranding();
    expect(downloads, 2);

    url = '';
    await offline.loadBranding();
    expect(offline.background, isNull);
  });

  test('signing in keeps the background on the phone for offline', () async {
    final church = session();
    await church.loadBranding();
    await church.signIn('M1', 'secret');
    await pumpEventQueue();
    expect(church.background, isNotNull);

    online = false;
    final offline = session();
    await offline.loadBranding();
    expect(offline.background, isNotNull);
  });

  for (final broken in [false, true]) {
    testWidgets(broken ? 'a broken picture gives the standard graphics' : 'an open page changes to the uploaded picture', (tester) async {
      if (broken) picture = [1, 2, 3];
      final church = session();
      Widget app() => MaterialApp(theme: buildAppTheme(church.background, church.backgroundFade), home: const Scaffold(body: Text('Page')));
      await tester.pumpWidget(app());
      expect(find.byType(Image), findsNothing);

      await tester.runAsync(() async {
        await church.loadBranding();
        await tester.pumpWidget(app());
        await tester.pump(const Duration(milliseconds: 400));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(RawImage), broken ? findsNothing : findsOneWidget);
      expect(find.text('Page'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
