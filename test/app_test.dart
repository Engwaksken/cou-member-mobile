import 'dart:convert';

import 'package:cou_member_app/core/api_client.dart';
import 'package:cou_member_app/core/fingerprint.dart';
import 'package:cou_member_app/core/push.dart';
import 'package:cou_member_app/core/session.dart';
import 'package:cou_member_app/core/voice_notes.dart';
import 'package:cou_member_app/main.dart';
import 'package:cou_member_app/screens/church_screen.dart';
import 'package:cou_member_app/screens/notes_screen.dart';
import 'package:cou_member_app/screens/word_views.dart';
import 'package:cou_member_app/screens/worship_screen.dart';
import 'package:cou_member_app/widgets/share_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.token]);

  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async => token = value;

  @override
  Future<void> clear() async => token = null;
}

const validToken = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const staffToken = 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
const challenge = 'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd';
const member = {'id': 1, 'member_no': 'RCOU-2026-0001', 'pledge_no': 'P-001', 'full_name': 'Mary Member'};
/// A member who also holds a website role (a zone leader), so signs in with a code but keeps member features.
const leaderToken = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
const leaderChallenge = 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';
const leader = {'id': 2, 'member_no': 'RCOU-2026-0002', 'pledge_no': 'P-002', 'full_name': 'Lydia Leader'};
const leaderAccount = {'user_id': 6, 'username': 'lydia', 'full_name': 'Lydia Leader', 'role': 'Zone Leader', 'is_member': true, 'is_staff': true, 'capabilities': ['member']};
const memberAccount = {'user_id': 5, 'username': 'mary', 'full_name': 'Mary Member', 'role': 'member', 'is_member': true, 'is_staff': false, 'capabilities': ['member'], 'unions': ['mothers']};
const staffProfile = {'id': 0, 'member_no': null, 'full_name': 'Peter Treasurer', 'email': 'peter@example.test', 'assigned_role': 'Treasurer', 'photo_url': null};
const staffAccount = {
  'user_id': 9,
  'username': 'treasurer',
  'full_name': 'Peter Treasurer',
  'role': 'Treasurer',
  'is_member': false,
  'is_staff': true,
  'capabilities': ['offertory', 'pledge_payment', 'pledges'],
};

/// Bodies sent to update_profile, for assertions.
final updatedProfiles = <Map<String, dynamic>>[];

/// Bodies sent to update_notification_settings, for assertions.
final savedNotificationSettings = <Map<String, dynamic>>[];
final recordedCollections = <Map<String, dynamic>>[];
final savedPledges = <Map<String, dynamic>>[];
final pledgeQueries = <Map<String, String>>[];

/// Whether the fake server treats staff as top leaders, who see money totals.
var seesFinances = true;

/// Whether the saved sign-in still has the starting password, and the passwords sent to change_password.
var mustChange = false;
final changedPasswords = <Map<String, dynamic>>[];

/// What the fake server says about the prayer time popup, and the answers it was sent.
Map<String, dynamic>? prayerReminder;
final prayerAnswers = <String>[];

/// Whether the fake member has read their notifications.
var notificationsRead = false;

/// Mary's password on the fake server; reset_password changes it.
var memberPassword = 'Member@123';

const pledgeA = {
  'id': 11, 'pledge_no': 'P-012', 'full_name': 'John Twelve', 'member_no': 'RCOU-2026-0012', 'purpose': 'Annual Pledge 2026', 'status': 'Partial',
  'amount_pledged': 500000.0, 'amount_paid': 200000.0, 'balance': 300000.0, 'zone_name': 'Zone A', 'service_attended': 'First Service',
};
const pledgeB = {
  'id': 12, 'pledge_no': 'P-120', 'full_name': 'Anna Hundred', 'member_no': 'RCOU-2026-0120', 'purpose': 'Church roof', 'status': 'Pending',
  'amount_pledged': 100000.0, 'amount_paid': 0.0, 'balance': 100000.0, 'zone_name': '', 'service_attended': '',
};

/// Fake API: member Mary signs in with RCOU-2026-0001 or her pledge number P-001 and [memberPassword]
/// (reset code 123456); staff "treasurer" / Staff@123 gets an emailed code 654321; member Lydia, a zone
/// leader, signs in with RCOU-2026-0002 / Leader@123 and an emailed code 246810.
http.Response fakeApi(http.Request request, {bool expireToken = false}) {
  final action = request.url.queryParameters['action'];
  http.Response json(int status, Map<String, dynamic> body) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  if (action == 'login') {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    if (body['identifier'] == 'P-777' && body['password'] == '12345678') {
      return json(200, {'success': true, 'token': validToken, 'member': member, 'confirm_phone': true, 'account': {...memberAccount, 'must_change_password': true}});
    }
    final okId = ['RCOU-2026-0001', 'P-001', 'mary'].contains(body['identifier']);
    if (okId && body['password'] == memberPassword) return json(200, {'success': true, 'token': validToken, 'member': member, 'account': memberAccount});
    if (body['identifier'] == 'RCOU-2026-0002' && body['password'] == 'Leader@123') {
      return json(200, {'success': true, 'requires_code': true, 'challenge': leaderChallenge, 'masked_email': 'ly***@example.test', 'message': 'We emailed a 6-digit sign-in code to ly***@example.test.'});
    }
    if (body['identifier'] == 'treasurer' && body['password'] == 'Staff@123') {
      return json(200, {'success': true, 'requires_code': true, 'challenge': challenge, 'masked_email': 'pe***@example.test', 'message': 'We emailed a 6-digit sign-in code to pe***@example.test.'});
    }
    return json(401, {'success': false, 'message': 'The sign-in details or password are incorrect.'});
  }
  if (action == 'verify_login_code') {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    if (body['challenge'] == leaderChallenge && body['code'] == '246810') {
      return json(200, {'success': true, 'token': leaderToken, 'member': leader, 'account': {...leaderAccount, 'must_change_password': mustChange}});
    }
    if (body['challenge'] != challenge) return json(410, {'success': false, 'message': 'This sign-in has expired. Please sign in again.'});
    if (body['code'] != '654321') return json(422, {'success': false, 'message': 'Incorrect code. 4 attempt(s) remaining.'});
    return json(200, {'success': true, 'token': staffToken, 'member': staffProfile, 'account': staffAccount});
  }
  if (action == 'forgot_password') {
    return json(200, {'success': true, 'message': 'A 6-digit code has been sent.'});
  }
  if (action == 'reset_password') {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    if (body['code'] != '123456') return json(422, {'success': false, 'message': 'The code is incorrect or has expired. Check the code or request a new one.'});
    memberPassword = body['new_password'] as String;
    return json(200, {'success': true, 'message': 'Your password was reset.'});
  }
  final auth = request.headers['Authorization'];
  final staff = auth == 'Bearer $staffToken';
  final isLeader = auth == 'Bearer $leaderToken';
  if (expireToken || (auth != 'Bearer $validToken' && !staff && !isLeader)) {
    return json(401, {'success': false, 'message': 'Your session has expired. Please sign in again.'});
  }
  final profile = staff ? staffProfile : (isLeader ? leader : member);
  final account = staff ? staffAccount : (isLeader ? leaderAccount : memberAccount);
  return switch (action) {
    'me' => json(200, {'success': true, 'member': profile, 'account': {...account, 'must_change_password': mustChange}, 'church': {'name': 'St Paul Kyebando'}}),
    'dashboard' => json(200, {
        'success': true,
        'member': profile,
        'account': account,
        'verses': [
          {'reference': 'Psalm 118:24', 'verse_text': 'This is the day which the LORD hath made.', 'translation': 'KJV', 'display_date': null, 'reflection': 'Rejoice today.', 'prayer_point': 'Lord, thank You for today.'},
          {'reference': 'Psalm 2:1', 'verse_text': 'Second verse', 'translation': 'KJV', 'display_date': null},
        ],
        'word_reading': staff ? null : wordReading(false),
        'word_amen': staff ? null : {'count': 0, 'mine': false},
        'prayer': prayers.first,
        'service_summary': serviceSummary,
        'pledges': staff ? {'total_pledged': 0.0, 'total_paid': 0.0, 'balance': 0.0, 'open': 0} : {'total_pledged': 300000.0, 'total_paid': 100000.0, 'balance': 200000.0, 'open': 1},
        'work': staff && seesFinances
            ? {
                'pledges': {'total_pledged': 600000.0, 'total_paid': 200000.0, 'balance': 400000.0, 'open': 2, 'paid_this_month': 75000.0},
                'offertory': {'last_date': '2026-11-08', 'last_service': 'Sunday Service', 'last_total': 450000.0, 'this_month': 450000.0},
              }
            // The real server is PHP, which sends an empty array as [] rather than {}.
            : <Object>[],
        'announcements': [
          {'id': 1, 'title': 'Harvest Sunday', 'message': 'Bring your harvest gifts', 'priority': 'Important'},
        ],
        'programs': <Object>[],
      }),
    'daily_word' => json(200, {
        'success': true,
        'today': {'reference': 'Psalm 118:24', 'verse_text': 'This is the day which the LORD hath made.', 'translation': 'KJV', 'reflection': 'Rejoice today.', 'prayer_point': ''},
        'items': [{'reference': 'Psalm 2:1', 'verse_text': 'Second verse', 'translation': 'KJV', 'reflection': '', 'prayer_point': ''}],
      }),
    'prayers' => json(200, {'success': true, 'now': 'morning', 'items': prayers}),
    'change_password' => () {
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        if (sent['phone'] == '0700000000') return json(422, {'success': false, 'message': 'This is not the phone number the church has for you.'});
        changedPasswords.add(sent);
        mustChange = false;
        return json(200, {'success': true, 'message': 'Your password was changed.'});
      }(),
    'prayer_reminder' => () {
        if (request.method == 'POST') {
          prayerAnswers.add((jsonDecode(request.body) as Map<String, dynamic>)['answer'] as String);
          if (prayerReminder != null) prayerReminder = {...prayerReminder!, 'due': false, 'next_in': 600};
        }
        return json(200, {'success': true, 'reminder': prayerReminder});
      }(),
    'amen' => json(200, {'success': true, 'amen': {'count': 5, 'mine': true}}),
    'mark_word_read' => json(200, {'success': true, 'reading': wordReading(true)}),
    'grow' => json(200, {
        'success': true,
        'empty': 'No Bible study lesson has been published yet.',
        'items': request.url.queryParameters['type'] == 'study'
            ? <Object>[]
            : [
                {'id': 7, 'type': 'devotional', 'title': 'Abide in Him', 'series': '', 'lesson_no': 0, 'date': '2026-12-24', 'reference': 'John 15:4', 'body': 'Stay close to Jesus.', 'questions': '', 'prayer_point': 'Keep me near', 'amen': {'count': 0, 'mine': false}},
              ],
      }),
    'fellowship' => json(200, {
        'success': true,
        'items': [
          {'id': 3, 'title': 'God provided', 'body': 'I found work.', 'by': 'A church member', 'date': '2026-12-20', 'amen': {'count': 1, 'mine': false}},
        ],
        if (takesVoice) ...{'voice': true, 'voice_max_seconds': 300},
        'mine': sentFellowship.isEmpty
            ? <Object>[]
            : [
                {'id': 9, 'title': sentFellowship.last['title'], 'body': '', 'status': 'Pending', 'status_text': 'Sent to the church leaders', 'date': '2026-12-24', 'reply': '', 'share': false, 'voice_seconds': sentFellowship.last.containsKey('voice') ? 3 : 0},
              ],
      }),
    'fellowship_voice' => request.url.queryParameters['id'] == '9'
        ? http.Response.bytes([7, 7, 7], 200, headers: {'content-type': 'audio/mp4'})
        : json(404, {'success': false, 'message': 'That voice note is no longer available.'}),
    'family_church' => json(200, {'success': true, 'items': familyRecords[request.url.queryParameters['section']] ?? <Object>[]}),
    'send_fellowship' => () {
        if (request.headers['content-type']!.startsWith('multipart/')) {
          final fields = {for (final m in RegExp(r'name="(\w+)"(?:; filename="[^"]*")?\r\n(?:content-[^\r]*\r\n)*\r\n(.*?)\r\n--', dotAll: true, caseSensitive: false).allMatches(latin1.decode(request.bodyBytes))) m[1]!: m[2]!};
          sentFellowship.add(fields);
          return json(200, {'success': true, 'message': 'Your request has reached the church leaders.'});
        }
        sentFellowship.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json(200, {'success': true, 'message': 'Your request has reached the church leaders.'});
      }(),
    'notes' => json(200, {'success': true, 'items': notes, 'can_pin': true, 'today': '2026-12-26'}),
    'save_note' => () {
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        notes.removeWhere((n) => n['id'] == sent['id']);
        notes.add({'pinned': false, ...sent, 'id': sent['id'] ?? notes.length + 1});
        return json(200, {'success': true, 'id': notes.last['id'], 'message': 'Note saved.'});
      }(),
    'pin_note' => () {
        final note = notes.firstWhere((n) => n['id'] == (jsonDecode(request.body) as Map)['id']);
        note['pinned'] = note['pinned'] != true;
        return json(200, {'success': true});
      }(),
    'delete_note' => () {
        notes.removeWhere((n) => n['id'] == (jsonDecode(request.body) as Map)['id']);
        return json(200, {'success': true, 'message': 'Note deleted.'});
      }(),
    'service_summaries' => json(200, {'success': true, 'items': [serviceSummary]}),
    'logout' => json(200, {'success': true}),
    'notification_settings' => json(200, {
        'success': true,
        'categories': [
          {'key': 'prayer', 'label': 'Prayer time', 'description': 'A reminder on your phone', 'channels': ['push'], 'push': true, 'email': false, 'sms': false},
          {'key': 'announcements', 'label': 'Announcements', 'description': 'New church announcements', 'push': true, 'email': true, 'sms': false},
          {'key': 'payments', 'label': 'Payments received', 'description': 'Pledge payments and project contributions', 'push': true, 'email': true, 'sms': false},
        ],
        'channels': {
          'push': {'available': true, 'note': null},
          'email': {'available': false, 'note': 'Add an email address to your profile to get emails.'},
          'sms': {'available': true, 'note': '0772 123456'},
        },
        'prayer': {'popup': true, 'times': ['06:30', '20:00'], 'days': [0, 1, 2, 3, 4, 5, 6]},
      }),
    'update_notification_settings' => () {
        savedNotificationSettings.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json(200, {'success': true, 'message': 'Your notification settings were saved.'});
      }(),
    'notifications' => json(200, {
        'success': true,
        'unread': notificationsRead ? 0 : 1,
        'items': [
          {'id': 1, 'category': 'payments', 'title': 'Pledge payment received', 'body': 'We received UGX 50,000 for your pledge.', 'created_at': '2026-10-31 09:00:00', 'read_at': notificationsRead ? '2026-10-31 10:00:00' : null},
        ],
      }),
    'mark_notifications_read' => () {
        notificationsRead = true;
        return json(200, {'success': true});
      }(),
    'pledges' => json(200, {'success': true, 'items': <Object>[]}),
    'role_tools' => staff
        ? json(200, {
            'success': true,
            'items': ['offertory', 'pledge_payment'],
            'users': [
              {'id': 1, 'full_name': 'Peter Treasurer'},
              {'id': 2, 'full_name': 'Grace Witness'},
              {'id': 3, 'full_name': '12'}, // pledge number saved as the name: John Twelve
              {'id': 4, 'full_name': 'RCOU-2026-0120'}, // member number: Anna Hundred
              {'id': 5, 'full_name': '999'}, // no matching record
            ],
            'services': ['Sunday Service', 'Revival'],
            'methods': ['Cash', 'Mobile Money'],
            'me': 'Peter Treasurer',
            'pledges': [pledgeA, pledgeB],
          })
        : json(200, {'success': true, 'items': <String>[], 'tools': <String, bool>{}}),
    'record_collection' => () {
        recordedCollections.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json(200, {'success': true, 'message': 'Collection recorded.', 'receipt_no': ''});
      }(),
    'pledge_options' => json(200, {
        'success': true,
        'types': ['Annual', 'Project', 'Harvest Items', 'Event', 'Other'],
        'types_ready': true,
        'statuses': ['Pending', 'Partial', 'Fulfilled', 'Cancelled'],
        'years': [2026, 2025],
        'current_year': 2026,
        'zones': [
          {'id': 1, 'name': 'Zone A'},
        ],
        'services': ['First Service'],
        'members': [member],
        'projects': <Object>[],
        'events': <Object>[],
      }),
    'staff_pledges' => () {
        pledgeQueries.add(request.url.queryParameters);
        final search = request.url.queryParameters['search'] ?? '';
        final items = search == '12' ? [pledgeA] : [pledgeA, pledgeB];
        return json(200, {
          'success': true,
          'items': items,
          'total': items.length,
          'page': 1,
          'pages': 1,
          'stats': {
            if (seesFinances) ...{'total': 600000.0, 'paid': 200000.0, 'balance': 400000.0, 'paid_this_month': 75000.0, 'this_year': 500000.0},
            'open': 2,
            'overdue': 0,
          },
        });
      }(),
    'save_pledge' => () {
        savedPledges.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json(200, {'success': true, 'message': 'Pledge recorded successfully.', 'id': 99, 'pledge_no': 'P-001'});
      }(),
    'pledge_payments' => json(200, {'success': true, 'items': <Object>[], 'total': 0.0, 'month': '2026-11', 'sunday': seesFinances ? null : '2026-12-20'}),
    'giving' => switch (request.url.queryParameters['type']) {
        'contributions' => json(200, {
            'success': true,
            'items': [
              {'date': '2026-10-18', 'amount': 15000.0, 'reference': 'C-1', 'description': 'Roof Project', 'payment_method': 'Cash'},
            ],
          }),
        'events' => json(200, {
            'success': true,
            'items': [
              {'date': '2026-10-18', 'amount': 20000.0, 'reference': null, 'description': 'Family Convention', 'payment_method': null, 'kind': 'Pledge', 'amount_pledged': 50000.0},
            ],
          }),
        _ => json(403, {'success': false, 'message': 'Not shown to members.'}),
      },
    'zones' => json(200, {
        'success': true,
        'items': [
          {'id': 3, 'name': 'Central Zone'},
        ],
      }),
    'update_profile' => () {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        updatedProfiles.add(body);
        return json(200, {
          'success': true,
          'message': 'Your profile was updated.',
          'member': {...member, 'phone': body['phone'], 'email': body['email'], 'service_attended': body['service_attended'], 'church_zone_id': body['church_zone_id'], 'church_zone': 'Central Zone'},
        });
      }(),
    _ => json(404, {'success': false, 'message': 'Unknown action.'}),
  };
}

const prayers = [
  {'key': 'morning', 'category': 'Morning', 'title': 'Begin the day with God', 'text': 'Thank you for this new day.', 'reference': 'Psalm 5:3', 'amen': {'count': 4, 'mine': false}},
  {'key': 'healing', 'category': 'Healing', 'title': 'For those who are sick', 'text': 'Lay your healing hand on them.', 'reference': 'James 5:15', 'amen': {'count': 0, 'mine': false}},
];

const serviceSummary = {
  'id': 1, 'title': 'Third Sunday', 'service_date': '2026-12-20', 'preacher': 'Rev Test', 'theme': 'Walking by faith',
  'readings': 'Hebrews 11', 'lessons': 'Faith trusts God.', 'recommendations': 'Read Hebrews 11 together.', 'recording_url': '',
  'sermon_title': 'Trust Him', 'memory_verse': 'Now faith is the substance', 'questions': '1. Whom do I trust?\n2. Why?', 'prayer_points': '- More faith',
};

Map<String, dynamic> wordReading(bool readToday) => {
      'read_today': readToday,
      'streak': readToday ? 3 : 2,
      'message': readToday ? '3 days in a row. Keep going!' : '2 days in a row. Read today to keep going.',
      'week': [
        for (var d = 20; d <= 26; d++) {'date': '2026-12-$d', 'read': d == 22 || d == 23 || (d == 24 && readToday), 'today': d == 24},
      ],
    };

/// Whether the fake website takes voice notes, and its My Family & Church records.
var takesVoice = false;
const familyRecords = {
  'baptism': [
    {'baptism_no': 'B-9', 'candidate_name': 'Grace Child', 'baptism_type': 'Infant', 'baptism_date': '2026-04-05', 'fee_amount': '50000.00', 'amount_paid': '20000.00', 'payment_status': 'Partly paid', 'balance': 30000.0, 'certificate': 'Locked until the fee is paid'},
  ],
  'zones': [
    {'zone_name': 'Kyebando Central', 'zone_code': 'KC', 'location': '', 'meeting_place': 'Church hall', 'meeting_day': 'Wednesday', 'meeting_time': '18:00:00', 'status': 'Active'},
  ],
  'mothers': [
    {'mu_no': 'MU-4', 'join_date': '2020-01-10', 'status': 'Active'},
  ],
};

class FakeVoiceNotes implements VoiceNotes {
  String? problem;
  bool recording = false;
  int cancelled = 0;
  final played = <List<int>>[];
  void Function()? _done;

  @override
  Future<String?> start() async {
    recording = problem == null;
    return problem;
  }

  @override
  Future<Uint8List?> stop() async {
    recording = false;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<void> cancel() async {
    recording = false;
    cancelled++;
  }

  @override
  Future<void> play(Uint8List sound, void Function() onDone) async {
    await stopPlaying();
    played.add(sound);
    _done = onDone;
  }

  @override
  Future<void> stopPlaying() async {
    final done = _done;
    _done = null;
    done?.call();
  }
}

const signInLabel = 'Member no, username or email';

class FakeFingerprint implements Fingerprint {
  FakeFingerprint({this.owner, this.enrolled = true, this.answer});

  String? owner;
  bool enrolled;
  String? answer;
  int asked = 0;

  @override
  Future<bool> available() async => enrolled;

  @override
  Future<String?> confirm(String reason) async {
    asked++;
    return answer;
  }

  @override
  Future<String?> readOwner() async => owner;

  @override
  Future<void> writeOwner(String? value) async => owner = value;
}

Session makeSession({String? savedToken, bool expireToken = false, Fingerprint? fingerprint, VoiceNotes? voice}) {
  final api = ApiClient(
    baseUrl: 'https://example.test/api/member/',
    httpClient: MockClient((r) async => fakeApi(r, expireToken: expireToken)),
  );
  return Session(api: api, store: MemoryTokenStore(savedToken), fingerprint: fingerprint, voice: voice);
}

final sentFellowship = <Map<String, dynamic>>[];

/// The fake member's notes.
final notes = <Map<String, dynamic>>[];

Future<void> signIn(WidgetTester tester, String identifier, String password) async {
  await tester.enterText(find.byKey(const Key('identifier')), identifier);
  await tester.enterText(find.byKey(const Key('password')), password);
  await tester.tap(find.byKey(const Key('signIn')));
  await tester.pumpAndSettle();
}

/// A tall phone screen so long forms fit.
void useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('shows sign-in when no token is saved', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    expect(find.text(signInLabel), findsOneWidget);
  });

  testWidgets('asks for both fields before contacting the server', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.tap(find.byKey(const Key('signIn')));
    await tester.pump();
    expect(find.text('Enter your member number, pledge number, username or email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
  });

  testWidgets('signs in with a membership number and shows the home page', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'RCOU-2026-0001', 'Member@123');

    expect(session.status, SessionStatus.signedIn);
    expect((session.store as MemoryTokenStore).token, validToken);
    expect(find.textContaining(', Mary'), findsOneWidget);
    expect(find.text('This is the day which the LORD hath made.'), findsOneWidget);
    expect(find.text('My work'), findsNothing);
    await tester.scrollUntilVisible(find.text('Harvest Sunday'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Harvest Sunday'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('UGX 200,000'), 200, scrollable: find.byType(Scrollable).first);
  });

  testWidgets('a pledge number signs in', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, '  P-001 ', 'Member@123');
    expect(session.status, SessionStatus.signedIn);
  });

  testWidgets('the starting password opens only the create password page', (tester) async {
    changedPasswords.clear();
    var pushStarts = 0;
    final session = makeSession()..onSignedIn = () => pushStarts++;
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'P-777', '12345678');
    expect(find.text('Create your password'), findsOneWidget);
    expect(find.byKey(const Key('nav-home')), findsNothing);
    expect(pushStarts, 0);

    Future<void> save(String a, String b) async {
      await tester.enterText(find.byKey(const Key('createPassword')), a);
      await tester.enterText(find.byKey(const Key('createPasswordAgain')), b);
      await tester.ensureVisible(find.byKey(const Key('savePassword')));
      await tester.tap(find.byKey(const Key('savePassword')));
      await tester.pumpAndSettle();
    }

    await save('Mary@2026', 'Mary@2026');
    expect(find.text('Enter your full phone number.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('confirmPhone')), '0700000000');
    await save('Mary@2026', 'Mary@2026');
    expect(find.text('This is not the phone number the church has for you.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('confirmPhone')), ' 0772 123456');
    await save('12345678', '12345678');
    await save('Mary@2026', 'Mary@2027');
    expect(changedPasswords, isEmpty);
    await save('Mary@2026', 'Mary@2026');
    expect(changedPasswords.single, {'current_password': '12345678', 'new_password': 'Mary@2026', 'confirm_password': 'Mary@2026', 'phone': '0772 123456'});
    expect(find.byKey(const Key('nav-home')), findsOneWidget);
    expect(pushStarts, 1);
  });

  testWidgets('closing the app before creating a password goes back to sign-in', (tester) async {
    mustChange = true;
    addTearDown(() => mustChange = false);
    final session = makeSession(savedToken: validToken);
    await session.restore();
    expect(session.status, SessionStatus.signedOut);
    expect((session.store as MemoryTokenStore).token, isNull);
  });

  testWidgets('a plain member signs in with a membership number and no code', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'RCOU-2026-0001', 'Member@123');
    expect(find.byKey(const Key('loginCode')), findsNothing);
    expect(session.status, SessionStatus.signedIn);
  });

  testWidgets('a member with another role confirms with the emailed code and keeps member features', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'RCOU-2026-0002', 'Leader@123');

    expect(session.status, SessionStatus.signedOut);
    expect(find.text('We emailed a 6-digit sign-in code to ly***@example.test.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('loginCode')), '246810');
    await tester.tap(find.byKey(const Key('verifyCode')));
    await tester.pumpAndSettle();

    expect(session.status, SessionStatus.signedIn);
    expect((session.store as MemoryTokenStore).token, leaderToken);
    expect(find.textContaining(', Lydia'), findsOneWidget);
    expect(find.text('Zone Leader'), findsOneWidget);
    expect(find.byKey(const Key('nav-giving')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('My pledges'), 200, scrollable: find.byType(Scrollable).first);
  });

  testWidgets('a user without a member record signs in with a username and sees no member features', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'treasurer', 'Staff@123');
    expect(session.status, SessionStatus.signedOut);
    await tester.enterText(find.byKey(const Key('loginCode')), '654321');
    await tester.tap(find.byKey(const Key('verifyCode')));
    await tester.pumpAndSettle();

    expect(session.status, SessionStatus.signedIn);
    expect(session.account.isMember, isFalse);
    expect(find.textContaining('Peter'), findsWidgets);
    expect(find.textContaining('Member No'), findsNothing);
    expect(find.byKey(const Key('notificationBell')), findsNothing);
    expect(find.byKey(const Key('nav-giving')), findsNothing);
    await tester.scrollUntilVisible(find.text('Harvest Sunday'), 200, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('My pledges'), findsNothing);

    // Each remaining tab opens its own page.
    await tester.tap(find.byKey(const Key('nav-worship')));
    await tester.pumpAndSettle();
    expect(find.byType(WorshipScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-church')));
    await tester.pumpAndSettle();
    expect(find.byType(ChurchScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-profile')));
    await tester.pumpAndSettle();
    expect(find.text('My account'), findsOneWidget);
    expect(find.text('treasurer'), findsOneWidget);
    expect(find.text('peter@example.test'), findsOneWidget);
    expect(find.byKey(const Key('changePhoto')), findsNothing);
    expect(find.byKey(const Key('editProfile')), findsNothing);
    expect(find.byKey(const Key('openNotificationSettings')), findsNothing);
    expect(find.text('Change password'), findsOneWidget);

    await tester.tap(find.byTooltip('Menu').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Word for Today').hitTestable(), findsWidgets);
    for (final label in ['My Notes', 'MY PLEDGES & SUPPORT', 'Notification settings', 'Edit profile']) {
      expect(find.text(label, skipOffstage: false), findsNothing, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a user without a member record resets a password, then confirms with the emailed code', (tester) async {
    addTearDown(() => memberPassword = 'Member@123');
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.enterText(find.byKey(const Key('identifier')), 'treasurer');
    await tester.ensureVisible(find.byKey(const Key('forgotPassword')));
    await tester.tap(find.byKey(const Key('forgotPassword')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sendCode')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('resetCode')), '123456');
    await tester.enterText(find.byKey(const Key('resetNewPassword')), 'Staff@123');
    await tester.enterText(find.byKey(const Key('resetConfirmPassword')), 'Staff@123');
    await tester.ensureVisible(find.byKey(const Key('resetPassword')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetPassword')));
    await tester.pumpAndSettle();
    expect(session.status, SessionStatus.signedOut);
    await tester.enterText(find.byKey(const Key('loginCode')), '654321');
    await tester.tap(find.byKey(const Key('verifyCode')));
    await tester.pumpAndSettle();
    expect(session.status, SessionStatus.signedIn);
    expect(find.byKey(const Key('loginCode')), findsNothing);
  });

  testWidgets('a leader with a temporary password creates their own after the emailed code', (tester) async {
    changedPasswords.clear();
    mustChange = true;
    addTearDown(() => mustChange = false);
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'RCOU-2026-0002', 'Leader@123');
    await tester.enterText(find.byKey(const Key('loginCode')), '246810');
    await tester.tap(find.byKey(const Key('verifyCode')));
    await tester.pumpAndSettle();
    expect(find.text('Create your password'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('createPassword')), 'Lydia@2026');
    await tester.enterText(find.byKey(const Key('createPasswordAgain')), 'Lydia@2026');
    await tester.ensureVisible(find.byKey(const Key('savePassword')));
    await tester.tap(find.byKey(const Key('savePassword')));
    await tester.pumpAndSettle();
    expect(changedPasswords.single['current_password'], 'Leader@123');
    expect(find.text('Create your password'), findsNothing);
  });

  testWidgets('fingerprint: ticked at sign-in, then opens the app, and stays locked when cancelled', (tester) async {
    final finger = FakeFingerprint();
    final first = makeSession(fingerprint: finger);
    await first.restore();
    await tester.pumpWidget(MemberApp(session: first));
    expect(find.byKey(const Key('fingerprintSignIn')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('useFingerprint')));
    await tester.tap(find.byKey(const Key('useFingerprint')));
    await signIn(tester, 'RCOU-2026-0001', 'Member@123');
    expect(first.fingerprintOn, isTrue);
    expect(finger.owner, endsWith('|mary'));
    final token = (first.store as MemoryTokenStore).token;
    await tester.pumpWidget(const SizedBox());

    // Opening the app again asks once; cancelling leaves only the sign-in page.
    finger.answer = '';
    finger.asked = 0;
    final again = makeSession(savedToken: token, fingerprint: finger);
    await again.restore();
    expect(again.api.token, isNull);
    await tester.pumpWidget(MemberApp(session: again));
    await tester.pumpAndSettle();
    expect(finger.asked, 1);
    expect(again.status, SessionStatus.signedOut);
    expect(again.api.token, isNull);
    finger.answer = 'Too many tries.';
    await tester.ensureVisible(find.byKey(const Key('fingerprintSignIn')));
    await tester.tap(find.byKey(const Key('fingerprintSignIn')));
    await tester.pumpAndSettle();
    expect(find.text('Too many tries.'), findsOneWidget);
    finger.answer = null;
    await tester.ensureVisible(find.byKey(const Key('fingerprintSignIn')));
    await tester.tap(find.byKey(const Key('fingerprintSignIn')));
    await tester.pumpAndSettle();
    expect(again.status, SessionStatus.signedIn);
    expect(find.textContaining(', Mary'), findsOneWidget);
  });

  test('fingerprint: signing out keeps the sign-in locked; turned off, it is removed', () async {
    final finger = FakeFingerprint();
    final session = makeSession(savedToken: validToken, fingerprint: finger);
    await session.restore();
    expect(session.status, SessionStatus.signedIn);
    expect(await session.setFingerprint(true), isNull);
    await session.signOut();
    expect(session.status, SessionStatus.signedOut);
    expect(session.api.token, isNull);
    expect(session.member, isEmpty);
    expect(await session.unlock(), isNull);
    expect(session.status, SessionStatus.signedIn);
    expect(session.fingerprintOn, isTrue);
    await session.setFingerprint(false);
    await session.signOut();
    expect(session.fingerprintReady, isFalse);
    expect((session.store as MemoryTokenStore).token, isNull);
  });

  test('fingerprint: another person signing in, or no fingerprint on the phone, turns it off', () async {
    final finger = FakeFingerprint(owner: '99|someone');
    final session = makeSession(savedToken: validToken, fingerprint: finger);
    await session.restore();
    expect(session.fingerprintReady, isTrue);
    await session.signIn('RCOU-2026-0001', 'Member@123');
    expect(session.status, SessionStatus.signedIn);
    expect(session.fingerprintReady, isFalse);
    expect(session.fingerprintOn, isFalse);
    expect(finger.owner, isNull);

    final removed = makeSession(savedToken: validToken, fingerprint: FakeFingerprint(owner: '1|mary', enrolled: false));
    await removed.restore();
    expect(removed.status, SessionStatus.signedOut);
    expect(removed.fingerprintReady, isFalse);
    expect((removed.store as MemoryTokenStore).token, isNull);
  });

  testWidgets('shows the server message for a wrong password', (tester) async {
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'P-001', 'wrong');
    expect(session.status, SessionStatus.signedOut);
    expect(find.text('The sign-in details or password are incorrect.'), findsOneWidget);
  });

  testWidgets('restores a saved sign-in', (tester) async {
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    expect(find.textContaining(', Mary'), findsOneWidget);
  });

  testWidgets('an expired saved token returns to sign-in and is forgotten', (tester) async {
    final session = makeSession(savedToken: 'b' * 64);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    expect(find.text(signInLabel), findsOneWidget);
    expect((session.store as MemoryTokenStore).token, isNull);
  });

  testWidgets('a session ended by the server mid-use returns to sign-in with a notice', (tester) async {
    var expired = false;
    final api = ApiClient(
      baseUrl: 'https://example.test/api/member/',
      httpClient: MockClient((r) async => fakeApi(r, expireToken: expired)),
    );
    final session = Session(api: api, store: MemoryTokenStore(validToken));
    await session.restore();
    expired = true;
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    expect(find.text('Your session has ended. Please sign in again.'), findsOneWidget);
    expect(find.text(signInLabel), findsOneWidget);
  });

  testWidgets('sign out from the profile tab returns to sign-in', (tester) async {
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(find.text(signInLabel), findsOneWidget);
    expect((session.store as MemoryTokenStore).token, isNull);
  });

  testWidgets('the home page puts the Word and the service summary before pledges', (tester) async {
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    expect(find.text('The Word for Today'), findsOneWidget);
    expect(find.text('Rejoice today.'), findsOneWidget);
    expect(find.text('Lord, thank You for today.'), findsOneWidget);
    expect(find.text('Second verse'), findsNothing);
    expect(find.text('My pledges'), findsNothing);
    await tester.scrollUntilVisible(find.text('Faith trusts God.'), 150, scrollable: find.byType(Scrollable).first);
    expect(find.text('Trust Him'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('My pledges'), 200, scrollable: find.byType(Scrollable).first);
  });

  testWidgets('a member marks the Word as read and sees the week', (tester) async {
    useTallScreen(tester);
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    expect(find.text('2 days in a row. Read today to keep going.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('markWordRead')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('markWordRead')));
    await tester.pumpAndSettle();
    expect(find.text('3 days in a row. Keep going!'), findsOneWidget);
    expect(find.byKey(const Key('markWordRead')), findsNothing);
    expect(find.text("Amen. You have read today's Word."), findsOneWidget);
  });

  testWidgets('the Word tab shows verses and service summaries', (tester) async {
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav-worship')));
    await tester.pumpAndSettle();
    expect(find.text('Word of God'), findsOneWidget);
    expect(find.text('Second verse'), findsOneWidget);
    await tester.tap(find.text('Service Summaries'));
    await tester.pumpAndSettle();
    expect(find.text('Trust Him'), findsOneWidget);
    expect(find.text('Theme: Walking by faith'), findsOneWidget);
    expect(find.text('Now faith is the substance'), findsOneWidget);
    expect(find.text('Read Hebrews 11 together.'), findsOneWidget);
  });

  testWidgets('members read lessons and send a private prayer request', (tester) async {
    useTallScreen(tester);
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-Grow')));
    await tester.pumpAndSettle();
    expect(find.text('Abide in Him'), findsOneWidget);
    expect(find.text('Keep me near'), findsOneWidget);
    await tester.ensureVisible(find.text('Bible Study'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bible Study'));
    await tester.pumpAndSettle();
    expect(find.text('No Bible study lesson has been published yet.'), findsOneWidget);
    await tester.ensureVisible(find.text('Prayer Requests'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prayer Requests'));
    await tester.pumpAndSettle();
    expect(find.text('I found work.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('write-request')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pumpAndSettle();
    expect(find.text('Write a short title and your message.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('fellowship-title')), 'My exams');
    await tester.enterText(find.byKey(const Key('fellowship-body')), 'Please pray');
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pumpAndSettle();
    expect(sentFellowship.single, {'kind': 'request', 'title': 'My exams', 'body': 'Please pray', 'show_name': false, 'share': false});
    expect(find.text('Sent to the church leaders · 24 Dec 2026'), findsOneWidget);
  });

  testWidgets('a member records, hears, and sends a voice note', (tester) async {
    useTallScreen(tester);
    sentFellowship.clear();
    takesVoice = true;
    addTearDown(() {
      takesVoice = false;
      sentFellowship.clear();
    });
    final voice = FakeVoiceNotes()..problem = 'Allow the microphone';
    final session = makeSession(savedToken: validToken, voice: voice);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-Testimonies')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('write-testimony')));
    await tester.pumpAndSettle();

    // Refused the microphone, then allowed it.
    await tester.tap(find.byKey(const Key('voice-record')));
    await tester.pumpAndSettle();
    expect(find.text('Allow the microphone'), findsOneWidget);
    voice.problem = null;
    await tester.tap(find.byKey(const Key('voice-record')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('0:03 / 5:00'), findsOneWidget);
    // It cannot be sent before the recording has ended.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send')).onPressed, isNull);
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play voice note  0:03'));
    await tester.pumpAndSettle();
    expect(voice.played.single, [1, 2, 3]);

    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pumpAndSettle();
    expect(find.text('Write a short title, then write your message or record it.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('fellowship-title')), 'God healed me');
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pumpAndSettle();
    expect(sentFellowship.single, {'kind': 'testimony', 'title': 'God healed me', 'body': '', 'show_name': '', 'share': '', 'voice_seconds': '3', 'voice': '\x01\x02\x03'});

    // What was sent can be played back from the server.
    await tester.tap(find.text('Play voice note  0:03'));
    await tester.pumpAndSettle();
    expect(voice.played.last, [7, 7, 7]);
    await tester.tap(find.text('Stop voice note  0:03'));
    await tester.pumpAndSettle();
    expect(find.text('Play voice note  0:03'), findsOneWidget);
  });

  testWidgets('closing the form stops the recording, and a deleted one is not sent', (tester) async {
    useTallScreen(tester);
    sentFellowship.clear();
    takesVoice = true;
    addTearDown(() {
      takesVoice = false;
      sentFellowship.clear();
    });
    final voice = FakeVoiceNotes();
    final session = makeSession(savedToken: validToken, voice: voice);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-Testimonies')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('write-testimony')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voice-record')));
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(voice.cancelled, 1);
    expect(voice.recording, isFalse);

    await tester.tap(find.byKey(const Key('write-testimony')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voice-record')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voice-delete')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fellowship-title')), 'Thanks');
    await tester.enterText(find.byKey(const Key('fellowship-body')), 'In writing');
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pumpAndSettle();
    expect(sentFellowship.single, {'kind': 'testimony', 'title': 'Thanks', 'body': 'In writing', 'show_name': false, 'share': false});
  });

  testWidgets('the microphone button starts recording straight away', (tester) async {
    useTallScreen(tester);
    takesVoice = true;
    addTearDown(() => takesVoice = false);
    final voice = FakeVoiceNotes();
    final session = makeSession(savedToken: validToken, voice: voice);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-Testimonies')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record-testimony')));
    await tester.pumpAndSettle();
    expect(voice.recording, isTrue);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('voice-stop')));
    await tester.pumpAndSettle();
    expect(find.text('Play voice note  0:01'), findsOneWidget);
  });

  testWidgets('Amen, Share and Note stay in one row on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-Pray')));
    await tester.pumpAndSettle();
    final row = find.byType(ActionRow).first;
    final buttons = [for (final type in [AmenButton, ShareButton, NoteButton]) tester.getRect(find.descendant(of: row, matching: find.byType(type)))];
    expect({for (final b in buttons) b.center.dy.round()}, hasLength(1));
    expect(buttons[1].left - buttons[0].right, lessThan(4));
    expect(buttons[2].left - buttons[1].right, lessThan(4));
    expect(buttons.last.right, lessThanOrEqualTo(320));
  });

  testWidgets('recording is not offered until the website takes voice notes', (tester) async {
    useTallScreen(tester);
    final session = makeSession(savedToken: validToken, voice: FakeVoiceNotes());
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('story-Testimonies')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('write-testimony')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fellowship-body')), findsOneWidget);
    expect(find.byKey(const Key('voice-record')), findsNothing);
  });

  testWidgets('the menu opens My Family & Church records', (tester) async {
    useTallScreen(tester);
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    Future<void> openFromMenu(String label) async {
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.widgetWithText(ListTile, label), 100, scrollable: find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)));
      await tester.ensureVisible(find.widgetWithText(ListTile, label));
      await tester.pumpAndSettle();
      expect(find.text("Fathers' Union"), findsNothing);
      await tester.tap(find.widgetWithText(ListTile, label));
      await tester.pumpAndSettle();
    }

    await openFromMenu('Baptism Register');
    expect(find.text('My Family & Church'), findsOneWidget);
    expect(find.text('Grace Child'), findsOneWidget);
    expect(find.text('UGX 30,000'), findsOneWidget);
    expect(find.text('Locked until the fee is paid'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Sunday School'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No Sunday School children'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await openFromMenu('Church Zones');
    expect(find.text('Wednesday, 18:00'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await openFromMenu("Mothers' Union");
    expect(find.text('MU-4'), findsOneWidget);
  });

  testWidgets('members see pledges, projects and events, never tithe or collections', (tester) async {
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Member No. RCOU-2026-0001'), findsOneWidget);
    for (final hidden in ['Tithe', 'Thanksgiving', 'Offertory', 'Good Samaritan']) {
      expect(find.text(hidden), findsNothing);
    }
    await tester.scrollUntilVisible(find.text('Projects'), 100, scrollable: find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)));
    await tester.ensureVisible(find.text('Projects'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();
    expect(find.text('My Pledges & Support'), findsOneWidget);
    expect(find.text('Roof Project'), findsOneWidget);
    expect(find.byType(Tab), findsNWidgets(3));
    await tester.tap(find.widgetWithText(Tab, 'Events'));
    await tester.pumpAndSettle();
    expect(find.text('Family Convention'), findsOneWidget);
    expect(find.textContaining('Pledged UGX 50,000'), findsOneWidget);
  });

  testWidgets('a member without staff permissions gets no Work tab or work menu', (tester) async {
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nav-giving')), findsOneWidget);
    expect(find.byKey(const Key('nav-work')), findsNothing);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('CHURCH WORK'), findsNothing);
  });

  testWidgets('edits phone and church zone from the profile', (tester) async {
    updatedProfiles.clear();
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('editProfile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('editProfile')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('phone')), 'abc');
    await tester.tap(find.byKey(const Key('saveProfile')));
    await tester.pump();
    expect(find.text('Enter a valid phone number.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('phone')), '0772 123456');
    await tester.tap(find.text('Not set'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Central Zone').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveProfile')));
    await tester.pumpAndSettle();

    expect(updatedProfiles.single['phone'], '0772 123456');
    expect(updatedProfiles.single['church_zone_id'], 3);
    expect(find.text('My Profile'), findsOneWidget);
  });

  testWidgets('resets a forgotten password with a code and signs in', (tester) async {
    memberPassword = 'Member@123';
    addTearDown(() => memberPassword = 'Member@123');
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.enterText(find.byKey(const Key('identifier')), 'RCOU-2026-0001');
    await tester.tap(find.byKey(const Key('forgotPassword')));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, 'RCOU-2026-0001'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sendCode')));
    await tester.pumpAndSettle();
    expect(find.text('A 6-digit code has been sent.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('resetCode')), '000000');
    await tester.enterText(find.byKey(const Key('resetNewPassword')), 'weak');
    await tester.enterText(find.byKey(const Key('resetConfirmPassword')), 'weak');
    await tester.ensureVisible(find.byKey(const Key('resetPassword')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetPassword')));
    await tester.pump();
    expect(find.text('Use at least 8 characters.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('resetNewPassword')), 'NewPass@2026');
    await tester.enterText(find.byKey(const Key('resetConfirmPassword')), 'NewPass@2026');
    await tester.ensureVisible(find.byKey(const Key('resetPassword')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetPassword')));
    await tester.pumpAndSettle();
    expect(find.text('The code is incorrect or has expired. Check the code or request a new one.'), findsOneWidget);
    expect(session.status, SessionStatus.signedOut);

    await tester.enterText(find.byKey(const Key('resetCode')), '123456');
    await tester.ensureVisible(find.byKey(const Key('resetPassword')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetPassword')));
    await tester.pumpAndSettle();
    expect(memberPassword, 'NewPass@2026');
    expect(session.status, SessionStatus.signedIn);
    expect(find.textContaining(', Mary'), findsOneWidget);
    expect(find.text('Reset password'), findsNothing);
  });

  testWidgets('chooses notification channels from the profile', (tester) async {
    useTallScreen(tester);
    savedNotificationSettings.clear();
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('openNotificationSettings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openNotificationSettings')));
    await tester.pumpAndSettle();

    expect(find.text('Notification settings'), findsOneWidget);
    expect(find.text('Add an email address to your profile to get emails.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('announcements-sms')));
    await tester.pumpAndSettle();
    // Email is on but cannot reach the member, so it can still be turned off; SMS is available.
    await tester.tap(find.byKey(const Key('announcements-sms')));
    await tester.pumpAndSettle();
    expect(savedNotificationSettings.single['settings'], {
      'announcements': {'push': true, 'email': true, 'sms': true},
    });
    expect(tester.widget<FilterChip>(find.byKey(const Key('announcements-sms'))).selected, isTrue);
  });

  testWidgets('the bell shows unread notifications and opening them marks them read', (tester) async {
    notificationsRead = false;
    final session = makeSession(savedToken: validToken);
    session.onSignedIn = () => refreshUnread(session.api);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('notificationBell')), matching: find.text('1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('notificationBell')));
    await tester.pumpAndSettle();
    expect(find.text('Pledge payment received'), findsOneWidget);
    expect(notificationsRead, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('notificationBell')), matching: find.text('1')), findsNothing);
  });

  /* ------------------------------------------------------------------ staff */

  testWidgets('every dashboard circle is in view on a small phone, four to a row', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = makeSession(savedToken: validToken);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
    final circles = [
      for (final label in ['Word', 'Pray', 'Sunday', 'Grow', 'Programs', 'News', 'Testimonies', 'Notes'])
        tester.getRect(find.byKey(Key('story-$label'))),
    ];
    expect({for (final c in circles) c.top}, hasLength(2));
    expect({for (final c in circles.take(4)) c.top}, hasLength(1));
    expect(circles.every((c) => c.left >= 0 && c.right <= 320), isTrue);
    await tester.tap(find.byKey(const Key('story-News')));
    await tester.pumpAndSettle();
    expect(find.text('Announcements'), findsWidgets);
  });

  testWidgets('prayers can be filtered, prayed and answered with Amen', (tester) async {
    useTallScreen(tester);
    final session = makeSession();
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await signIn(tester, 'RCOU-2026-0001', 'Member@123');
    await tester.tap(find.byKey(const Key('story-Pray')));
    await tester.pumpAndSettle();
    expect(find.text('For those who are sick'), findsOneWidget);

    await tester.tap(find.text('Amen  4'));
    await tester.pumpAndSettle();
    expect(find.text('Amen  5'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Healing'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('morning')), findsNothing);
    expect(find.byKey(const ValueKey('healing')), findsOneWidget);

    await tester.tap(find.byKey(const Key('prayNow')));
    await tester.pumpAndSettle();
    expect(find.text('Psalm 5:3'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Amen'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prayNow')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> openSignedIn(WidgetTester tester, {String token = validToken}) async {
    useTallScreen(tester);
    prayerAnswers.clear();
    addTearDown(() => prayerReminder = null);
    final session = makeSession(savedToken: token);
    await session.restore();
    await tester.pumpWidget(MemberApp(session: session));
    await tester.pumpAndSettle();
  }

  testWidgets('a member writes, changes, pins and deletes a note', (tester) async {
    notes.clear();
    await openSignedIn(tester);
    await tester.tap(find.byKey(const Key('story-Notes')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No notes yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('addNote')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveNote')));
    await tester.pumpAndSettle();
    expect(find.text('Write a title and your note.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('noteTitle')), 'Sunday');
    await tester.enterText(find.byKey(const Key('noteText')), 'Faith trusts God.');
    await tester.tap(find.byKey(const Key('color-blue')));
    await tester.tap(find.byKey(const Key('saveNote')));
    await tester.pumpAndSettle();
    expect(find.text('Faith trusts God.'), findsOneWidget);
    expect(notes.single['color'], 'blue');

    await tester.tap(find.text('Faith trusts God.'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('noteText')), 'Trust Him daily.');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Keep writing'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveNote')));
    await tester.pumpAndSettle();
    expect(find.text('Trust Him daily.'), findsOneWidget);
    expect(notes, hasLength(1));

    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin to the top'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.push_pin), findsOneWidget);

    await tester.enterText(find.byKey(const Key('searchNotes')), 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('No note matches your search.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('searchNotes')), 'trust');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmDeleteNote')));
    await tester.pumpAndSettle();
    expect(notes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a prayer can be shared and noted, and leads to the prayer times', (tester) async {
    notes.clear();
    final shared = <Object?>[];
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      shared.add((call.arguments as Map)['text']);
      return 'com.whatsapp';
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await openSignedIn(tester);
    await tester.tap(find.byKey(const Key('story-Pray')));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('morning'));
    await tester.tap(find.descendant(of: card, matching: find.text('Share')));
    await tester.pumpAndSettle();
    expect(shared, ['Begin the day with God\n\nThank you for this new day.\n\nPsalm 5:3']);

    await tester.tap(find.descendant(of: card, matching: find.text('Note')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('noteText')), 'Pray before work.');
    await tester.tap(find.byKey(const Key('saveNote')));
    await tester.pumpAndSettle();
    expect(notes.single['title'], 'Begin the day with God');

    await tester.tap(find.byKey(const Key('myPrayerTimes')));
    await tester.pumpAndSettle();
    expect(find.text('Notification settings'), findsWidgets);
  });

  Map<String, dynamic> reminder({required bool due, int nextIn = 3600}) => {'due': due, 'next_in': nextIn, 'prayer': prayers.first};

  testWidgets('the prayer popup opens the prayer', (tester) async {
    prayerReminder = reminder(due: true);
    await openSignedIn(tester);
    expect(find.byKey(const Key('prayerReminder')), findsOneWidget);
    await tester.tap(find.byKey(const Key('reminderPray')));
    await tester.pumpAndSettle();
    expect(prayerAnswers, ['done']);
    expect(find.text('Psalm 5:3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the prayer popup can be snoozed and comes back', (tester) async {
    prayerReminder = reminder(due: true);
    await openSignedIn(tester);
    await tester.tap(find.byKey(const Key('reminderSnooze')));
    await tester.pumpAndSettle();
    expect(prayerAnswers, ['snooze']);
    expect(find.byKey(const Key('prayerReminder')), findsNothing);
    prayerReminder = reminder(due: true);
    await tester.pump(const Duration(seconds: 595));
    expect(find.byKey(const Key('prayerReminder')), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prayerReminder')), findsOneWidget);
    await tester.tap(find.byKey(const Key('reminderLater')));
    await tester.pumpAndSettle();
    expect(prayerAnswers, ['snooze', 'done']);
  });

  testWidgets('no prayer popup when it is not time, is switched off, or for staff', (tester) async {
    prayerReminder = reminder(due: false);
    await openSignedIn(tester);
    expect(find.byKey(const Key('prayerReminder')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    prayerReminder = null;
    await openSignedIn(tester);
    expect(find.byKey(const Key('prayerReminder')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    prayerReminder = reminder(due: true);
    await openSignedIn(tester, token: staffToken);
    expect(find.byKey(const Key('prayerReminder')), findsNothing);
  });

  testWidgets('tapping a prayer notification opens the prayer, even with the popup off', (tester) async {
    prayerReminder = null;
    await openSignedIn(tester);
    prayerTime.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Psalm 5:3'), findsOneWidget);
    expect(prayerTime.value, isFalse);
  });

  testWidgets('a prayer notification while the app is open shows a message when the popup is off', (tester) async {
    prayerReminder = null;
    await openSignedIn(tester);
    Push.onPrayerForeground!('Begin the day with God');
    await tester.pumpAndSettle();
    expect(find.textContaining('It is time to pray'), findsOneWidget);
    await tester.tap(find.text('Pray now').last);
    await tester.pumpAndSettle();
    expect(find.text('Psalm 5:3'), findsOneWidget);
  });

  testWidgets('chooses prayer times, days and the popup', (tester) async {
    await openSignedIn(tester);
    savedNotificationSettings.clear();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('openNotificationSettings')));
    await tester.tap(find.byKey(const Key('openNotificationSettings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prayer-push')), findsOneWidget);
    expect(find.byKey(const Key('prayer-email')), findsNothing);
    await tester.tap(find.byKey(const Key('day-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byKey(const Key('time-20:00')), matching: find.byTooltip('Remove this time')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addPrayerTime')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('prayerPopup')));
    await tester.pumpAndSettle();
    expect(savedNotificationSettings.last['prayer'], {'popup': false, 'times': ['06:30', '12:00'], 'days': [0, 2, 3, 4, 5, 6]});
    expect(find.byKey(const Key('time-12:00')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
