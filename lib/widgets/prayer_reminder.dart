import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../core/push.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../screens/notification_settings_screen.dart';
import '../screens/prayer_views.dart';

/// Shows "It is time to pray" over the app at the member's prayer times. The server decides when it is
/// time, so an answer given here also counts on the website, and the other way round.
class PrayerReminder extends StatefulWidget {
  const PrayerReminder({super.key, required this.child});

  final Widget child;

  @override
  State<PrayerReminder> createState() => _PrayerReminderState();
}

class _PrayerReminderState extends State<PrayerReminder> with WidgetsBindingObserver {
  Timer? _timer;
  bool _showing = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    prayerTime.addListener(_onPush);
    prayerCheck.addListener(_check);
    Push.onPrayerForeground = _onForegroundPush;
    WidgetsBinding.instance.addPostFrameCallback((_) => prayerTime.value ? _onPush() : _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    prayerTime.removeListener(_onPush);
    prayerCheck.removeListener(_check);
    Push.onPrayerForeground = null;
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Timers stop while the phone sleeps.
    if (state == AppLifecycleState.resumed) _check();
  }

  /// The popup shows it, or a short message when the member has the popup off.
  Future<void> _onForegroundPush(String prayer) async {
    if (_showing || await _check() || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('It is time to pray\n$prayer'),
        action: SnackBarAction(label: 'Pray now', onPressed: () => prayerTime.value = true),
      ),
    );
  }

  /// The member tapped the prayer notification: open the prayer straight away.
  Future<void> _onPush() async {
    if (!prayerTime.value) return;
    prayerTime.value = false;
    final reminder = await _ask('done');
    if (!mounted) return;
    var prayer = asMap(reminder?['prayer']);
    if (prayer.isEmpty) {
      // The popup is off, so the server sent no prayer with the answer.
      try {
        prayer = asMap((await context.read<Session>().api.get('dashboard'))['prayer']);
      } on ApiException catch (e) {
        debugPrint('Could not load the prayer: ${e.message}');
      }
    }
    if (mounted && prayer.isNotEmpty) openPrayer(context, prayer);
  }

  /// Asks the server, or sends an [answer], and sets the timer for the next prayer time.
  Future<Map<String, dynamic>?> _ask([String? answer]) async {
    final session = context.read<Session>();
    if (!session.account.isMember) return null;
    _timer?.cancel();
    try {
      final data = answer == null ? await session.api.get('prayer_reminder') : await session.api.post('prayer_reminder', {'answer': answer});
      if (!mounted || data['reminder'] == null) return null;
      final reminder = asMap(data['reminder']);
      final next = (reminder['next_in'] as num?)?.toInt();
      _timer?.cancel();
      if (next != null) _timer = Timer(Duration(seconds: next + 1), _check);
      return reminder;
    } on ApiException catch (e) {
      // Offline, or a server without prayer reminders: asked again when the app is next opened.
      debugPrint('Could not check the prayer time: ${e.message}');
      return null;
    }
  }

  /// Shows the popup when it is time. False when the popup is off or the server could not be asked.
  Future<bool> _check() async {
    if (_showing || _checking || !mounted) return true;
    _checking = true;
    final reminder = await _ask();
    _checking = false;
    if (reminder == null) return false;
    if (!mounted || reminder['due'] != true) return true;
    // Do not interrupt someone who is typing.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 30), _check);
      return true;
    }
    final prayer = asMap(reminder['prayer']);
    _showing = true;
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => _PrayerDialog(title: asText(prayer['title'])),
    );
    _showing = false;
    if (!mounted) return true;
    unawaited(_ask(choice == 'snooze' ? 'snooze' : 'done'));
    if (choice == 'pray') openPrayer(context, prayer);
    if (choice == 'settings') unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NotificationSettingsScreen())));
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _PrayerDialog extends StatelessWidget {
  const _PrayerDialog({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final white = TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48));
    return AlertDialog(
      key: const Key('prayerReminder'),
      backgroundColor: AppColors.purpleDark,
      scrollable: true,
      icon: const CircleAvatar(
        radius: 34,
        backgroundColor: AppColors.gold,
        child: Icon(Icons.volunteer_activism, size: 32, color: AppColors.purpleDark),
      ),
      title: const Text(
        'It is time to pray',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.5),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            key: const Key('reminderPray'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.purpleDark, minimumSize: const Size(0, 50)),
            onPressed: () => Navigator.pop(context, 'pray'),
            icon: const Icon(Icons.volunteer_activism, size: 20),
            label: const Text('Pray now'),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('reminderSnooze'),
            style: white,
            onPressed: () => Navigator.pop(context, 'snooze'),
            child: const Text('Remind me in 10 minutes'),
          ),
          TextButton(key: const Key('reminderLater'), style: white, onPressed: () => Navigator.pop(context, 'done'), child: const Text('Not now')),
          TextButton(style: white, onPressed: () => Navigator.pop(context, 'settings'), child: const Text('Change my prayer times')),
        ],
      ),
    );
  }
}
