import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/remote_view.dart';
import '../widgets/ui.dart';
import 'faith_views.dart';
import 'home_shell.dart';
import 'notes_screen.dart';
import 'notifications_screen.dart';
import 'prayer_views.dart';
import 'word_views.dart';
import 'worship_screen.dart';

/// Home: welcome, the Word for today and the latest service summary first, then announcements,
/// upcoming programs and last the member's pledges.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.onOpen});

  /// Shows another part of the app (and an inner tab).
  final void Function(Section section, [int? tab]) onOpen;

  @override
  Widget build(BuildContext context) {
    final api = context.read<Session>().api;
    return Scaffold(
      appBar: AppBar(
        leading: const MenuButton(),
        title: const Text('Home'),
        actions: const [NotificationBell()],
      ),
      body: RemoteView(
        load: () => api.get('dashboard'),
        builder: (context, data) {
          final account = context.watch<Session>().account;
          final member = asMap(data['member']);
          final verses = List<Map<String, dynamic>>.from(data['verses'] as List? ?? []);
          final summary = asMap(data['service_summary']);
          final prayer = asMap(data['prayer']);
          final devotional = asMap(data['devotional']);
          final pledges = asMap(data['pledges']);
          final announcements = List<Map<String, dynamic>>.from(data['announcements'] as List? ?? []);
          final programs = List<Map<String, dynamic>>.from(data['programs'] as List? ?? []);
          final reading = asMap(data['word_reading']);
          final summaryDate = DateTime.tryParse(asText(summary['service_date']));
          final stories = _Stories(
            onOpen: onOpen,
            unreadWord: reading.isNotEmpty && reading['read_today'] != true,
            newDevotional: devotional.isNotEmpty && asMap(devotional['amen'])['mine'] != true,
            newSummary: summaryDate != null && DateTime.now().difference(summaryDate).inDays <= 7,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _Welcome(member: member, account: account),
              stories,
              // The server puts the Word for today first.
              if (verses.isNotEmpty) TodayWordCard(verse: verses.first, reading: asMap(data['word_reading']), amen: data['word_amen'], onMore: () => onOpen(Section.worship, WorshipScreen.wordTab)),
              if (prayer.isNotEmpty) PrayNowCard(prayer: prayer, onMore: () => onOpen(Section.worship, WorshipScreen.prayersTab)),
              if (devotional.isNotEmpty) ...[
                SectionTitle("Today's devotional", trailing: TextButton(onPressed: () => onOpen(Section.worship, WorshipScreen.growTab), child: const Text('All'))),
                FaithCard(item: devotional),
              ],
              if (summary.isNotEmpty) ...[
                SectionTitle('From our last service', trailing: TextButton(onPressed: () => onOpen(Section.worship, WorshipScreen.summariesTab), child: const Text('All'))),
                ServiceSummaryCard(summary: summary),
              ],
              SectionTitle('Announcements', trailing: TextButton(onPressed: () => onOpen(Section.church, 0), child: const Text('All'))),
              if (announcements.isEmpty) const EmptyNote(icon: Icons.notifications_none, text: 'No announcements right now.'),
              for (final a in announcements) _AnnouncementCard(announcement: a),
              const SectionTitle('Upcoming programs'),
              if (programs.isEmpty) const EmptyNote(icon: Icons.event_busy, text: 'No upcoming programs.'),
              for (final p in programs) _ProgramCard(program: p),
              if (account.isMember) ...[
                SectionTitle('My pledges', trailing: TextButton(onPressed: () => onOpen(Section.giving, 0), child: const Text('View'))),
                _PledgeSummary(pledges: pledges),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.member, required this.account});

  final Map<String, dynamic> member;
  final Account account;

  @override
  Widget build(BuildContext context) {
    final firstName = asText(member['full_name'], account.fullName.isEmpty ? 'friend' : account.fullName).split(' ').first;
    final role = account.role;
    Widget tag(String text) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(20)),
          child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.purple)),
        );
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$greeting, $firstName', style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w700, height: 1.2)),
                const SizedBox(height: 3),
                Text(
                  formatDate(DateTime.now().toIso8601String(), 'EEEE, d MMMM'),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                if (account.isMember || role.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (account.isMember) tag('Member No: ${asText(member['member_no'], '-')}'),
                      if (role.isNotEmpty && role.toLowerCase() != 'member') tag(role),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          const ChurchLogo(size: 52),
        ],
      ),
    );
  }
}

/// Circles for what members open most, four to a row so all are in view. A gold ring means there is something new.
class _Stories extends StatelessWidget {
  const _Stories({required this.onOpen, required this.unreadWord, required this.newSummary, required this.newDevotional});

  final void Function(Section section, [int? tab]) onOpen;
  final bool unreadWord;
  final bool newSummary;
  final bool newDevotional;

  @override
  Widget build(BuildContext context) {
    final isMember = context.watch<Session>().account.isMember;
    // Null opens the member's notes.
    final items = <(IconData, String, Section?, int, bool)>[
      (Icons.auto_stories_outlined, 'Word', Section.worship, WorshipScreen.wordTab, unreadWord),
      (Icons.volunteer_activism_outlined, 'Pray', Section.worship, WorshipScreen.prayersTab, false),
      (Icons.church_outlined, 'Sunday', Section.worship, WorshipScreen.summariesTab, newSummary),
      (Icons.spa_outlined, 'Grow', Section.worship, WorshipScreen.growTab, newDevotional),
      (Icons.event_outlined, 'Programs', Section.church, 1, false),
      (Icons.campaign_outlined, 'News', Section.church, 0, false),
      (Icons.forum_outlined, 'Testimonies', Section.worship, WorshipScreen.testimoniesTab, false),
      if (isMember) (Icons.edit_note, 'Notes', null, 0, false) else (Icons.school_outlined, 'Education', Section.church, 3, false),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, box) => Wrap(
          runSpacing: 10,
          children: [
            for (final (icon, label, section, tab, isNew) in items)
              InkWell(
                key: Key('story-$label'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => section == null ? Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NotesScreen())) : onOpen(section, tab),
                child: SizedBox(
                  width: box.maxWidth >= 720 ? 90 : box.maxWidth / 4,
                  child: Column(
                    children: [
                      Container(
                        width: 62,
                        height: 62,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: isNew ? AppColors.gold : AppColors.outline, width: isNew ? 3 : 1.5)),
                        child: DecoratedBox(
                          decoration: BoxDecoration(shape: BoxShape.circle, color: isNew ? AppColors.purple : Colors.white),
                          child: Icon(icon, color: isNew ? Colors.white : AppColors.purple, size: 25),
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PledgeSummary extends StatelessWidget {
  const _PledgeSummary({required this.pledges});

  final Map<String, dynamic> pledges;

  @override
  Widget build(BuildContext context) {
    final pledged = asDouble(pledges['total_pledged']);
    final paid = asDouble(pledges['total_paid']);
    if (pledged <= 0) return const EmptyNote(icon: Icons.handshake_outlined, text: 'You have no pledges recorded.');
    final progress = (paid / pledged).clamp(0.0, 1.0);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const IconBadge(Icons.handshake_outlined),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Paid so far', style: TextStyle(color: muted, fontSize: 13.5)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(ugx(paid), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 22)),
                      ),
                    ],
                  ),
                ),
                Pill('${(progress * 100).round()}%'),
              ],
            ),
            const SizedBox(height: 16),
            LinearProgressIndicator(value: progress, minHeight: 10, borderRadius: BorderRadius.circular(5)),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _Figure(label: 'Pledged', value: ugx(pledged))),
                Container(width: 1, height: 36, color: AppColors.outline),
                const SizedBox(width: 16),
                Expanded(child: _Figure(label: 'Balance', value: ugx(pledges['balance']))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
      ],
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({required this.announcement});

  final Map<String, dynamic> announcement;

  @override
  Widget build(BuildContext context) {
    final priority = asText(announcement['priority']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnnouncementIcon(priority),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(asText(announcement['title']), style: Theme.of(context).textTheme.titleMedium),
                      ?Pill.priority(priority),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    asText(announcement['message']),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgramCard extends StatelessWidget {
  const _ProgramCard({required this.program});

  final Map<String, dynamic> program;

  @override
  Widget build(BuildContext context) {
    final p = program;
    final meta = [formatDate(p['program_date'], 'EEEE'), formatTime(p['start_time']), asText(p['venue'])].where((s) => s.isNotEmpty && s != '-').join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            DateBadge(p['program_date']),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(asText(p['title']), style: Theme.of(context).textTheme.titleMedium),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(meta, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13.5)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
