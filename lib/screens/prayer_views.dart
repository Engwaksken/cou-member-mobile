import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/remote_view.dart';
import '../widgets/share_button.dart';
import '../widgets/ui.dart';
import 'notes_screen.dart';
import 'notification_settings_screen.dart';
import 'word_views.dart';

/// A prayer as text to share or copy.
String prayerText(Map<String, dynamic> p) => [asText(p['title']), asText(p['text']), asText(p['reference'])].where((t) => t.isNotEmpty).join('\n\n');

/// Icon and colour for a prayer category.
(IconData, Color) prayerLook(String category) {
  final c = category.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(c);
  if (has('morning')) return (Icons.wb_sunny_outlined, const Color(0xFF946A04));
  if (has('midday|noon')) return (Icons.wb_cloudy_outlined, const Color(0xFF946A04));
  if (has('evening|night')) return (Icons.nightlight_outlined, AppColors.purple);
  if (has('famil|child|marriage')) return (Icons.family_restroom, const Color(0xFFB0355A));
  if (has('church|clergy')) return (Icons.church_outlined, AppColors.purple);
  if (has('communit|nation|country')) return (Icons.groups_outlined, AppColors.blue);
  if (has('heal|sick')) return (Icons.healing_outlined, AppColors.success);
  if (has('thank')) return (Icons.favorite_border, const Color(0xFFB0355A));
  if (has('peace|worr')) return (Icons.spa_outlined, AppColors.success);
  if (has('work|stud|exam|school')) return (Icons.work_outline, const Color(0xFF946A04));
  return (Icons.volunteer_activism_outlined, AppColors.purple);
}

/// The prayer for this time of day, on the brand gradient.
class PrayNowCard extends StatelessWidget {
  const PrayNowCard({super.key, required this.prayer, this.onMore});

  final Map<String, dynamic> prayer;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return BrandPanel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(asText(prayer['category']), style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 4),
          Text(asText(prayer['title']), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.25)),
          const SizedBox(height: 8),
          Text(asText(prayer['text']), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.5)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('prayNow'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.purpleDark, minimumSize: const Size(0, 46)),
                onPressed: () => openPrayer(context, prayer),
                icon: const Icon(Icons.volunteer_activism, size: 20),
                label: const Text('Pray now'),
              ),
              if (onMore != null)
                TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 46)), onPressed: onMore, child: const Text('All prayers')),
            ],
          ),
        ],
      ),
    );
  }
}

void openPrayer(BuildContext context, Map<String, dynamic> prayer) =>
    Navigator.push(context, MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => PrayerScreen(prayer: prayer)));

/// One prayer on a quiet full screen.
class PrayerScreen extends StatelessWidget {
  const PrayerScreen({super.key, required this.prayer});

  final Map<String, dynamic> prayer;

  @override
  Widget build(BuildContext context) {
    final reference = asText(prayer['reference']);
    final outlined = OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: .4)), minimumSize: const Size(0, 46), shape: const StadiumBorder());
    return Scaffold(
      backgroundColor: AppColors.purpleDark,
      appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: Colors.white, title: Text(asText(prayer['category']), style: const TextStyle(color: Colors.white))),
      body: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        textAlign: TextAlign.center,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(26, 12, 26, 32),
          children: [
            Text('Be still. Breathe slowly, then pray.', style: TextStyle(color: Colors.white.withValues(alpha: .8))),
            const SizedBox(height: 26),
            Text(asText(prayer['title']), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800, height: 1.3)),
            const SizedBox(height: 18),
            Text(asText(prayer['text']), style: const TextStyle(fontFamily: 'serif', fontSize: 21, height: 1.7)),
            if (reference.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(reference, style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 30),
            Center(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.purpleDark, minimumSize: const Size(180, 50)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Amen'),
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                ShareButton(text: prayerText(prayer), subject: asText(prayer['title']), style: outlined),
                NoteButton(title: asText(prayer['title']), style: outlined),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The Prayer Guide: the prayer for now, then every prayer with a filter by category.
class PrayersView extends StatefulWidget {
  const PrayersView({super.key});

  @override
  State<PrayersView> createState() => _PrayersViewState();
}

class _PrayersViewState extends State<PrayersView> {
  String _category = '';

  @override
  Widget build(BuildContext context) {
    final api = context.read<Session>().api;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return RemoteView(
      load: () => api.get('prayers'),
      builder: (context, data) {
        final all = List<Map<String, dynamic>>.from(data['items'] as List? ?? []);
        if (all.isEmpty) return const MessageView(icon: Icons.volunteer_activism_outlined, message: 'No prayers have been published yet.');
        final now = all.firstWhere((p) => p['key'] == data['now'], orElse: () => all.first);
        final categories = {for (final p in all) asText(p['category'])};
        final category = categories.contains(_category) ? _category : '';
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            PrayNowCard(prayer: now),
            if (context.read<Session>().account.isMember)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('myPrayerTimes'),
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NotificationSettingsScreen())),
                  icon: const Icon(Icons.alarm, size: 20),
                  label: const Text('My prayer times'),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  for (final c in ['', ...categories])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(c.isEmpty ? 'All' : c), selected: c == category, onSelected: (_) => setState(() => _category = c)),
                    ),
                ],
              ),
            ),
            for (final p in all)
              if (category.isEmpty || p['category'] == category)
                Card(
                  key: ValueKey(asText(p['key'])),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => openPrayer(context, p),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Heading(prayer: p),
                          const SizedBox(height: 10),
                          Text(asText(p['text']), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, height: 1.55)),
                          const Divider(height: 24),
                          Wrap(
                            spacing: 8,
                            children: [
                              AmenButton(type: 'prayer', itemKey: asText(p['key']), amen: p['amen']),
                              ShareButton(text: prayerText(p), subject: asText(p['title'])),
                              CopyButton(text: prayerText(p)),
                              NoteButton(title: asText(p['title'])),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.prayer});

  final Map<String, dynamic> prayer;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = prayerLook(asText(prayer['category']));
    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
          child: Icon(icon, color: Colors.white, size: 23),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(asText(prayer['category']), style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700)),
              Text(asText(prayer['title']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3)),
            ],
          ),
        ),
      ],
    );
  }
}
