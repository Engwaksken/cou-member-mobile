import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/remote_view.dart';
import '../widgets/share_button.dart';
import '../widgets/ui.dart';
import 'faith_views.dart';
import 'notes_screen.dart';

/// The Word for today: verse, reflection and prayer on the brand gradient, then the member's reading week.
/// [onMore] adds a button to more verses. [reading] is null for staff, or until the website is set up for it.
class TodayWordCard extends StatelessWidget {
  const TodayWordCard({super.key, required this.verse, this.reading, this.amen, this.onMore});

  final Map<String, dynamic> verse;
  final Map<String, dynamic>? reading;
  final Object? amen;
  final VoidCallback? onMore;

  String get _shared => '"${asText(verse['verse_text'])}" - ${asText(verse['reference'])} (${asText(verse['translation'])})';

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _shared));
    messenger.showSnackBar(const SnackBar(content: Text('Verse copied. Paste it in a message to share it.')));
  }

  @override
  Widget build(BuildContext context) {
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: BorderSide(color: Colors.white.withValues(alpha: .4)),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      shape: const StadiumBorder(),
    );
    final week = asMap(reading);
    return Column(
      children: [
        BrandPanel(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.auto_stories, color: AppColors.gold, size: 20),
                  SizedBox(width: 8),
                  Expanded(child: Text('The Word for Today', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
                ],
              ),
              const SizedBox(height: 16),
              Text(asText(verse['verse_text']), style: const TextStyle(fontFamily: 'serif', fontSize: 21, height: 1.5)),
              const SizedBox(height: 12),
              Text.rich(TextSpan(children: [
                TextSpan(text: asText(verse['reference']), style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w700, fontSize: 16)),
                TextSpan(text: '  ${asText(verse['translation'])}', style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 13)),
              ])),
              _Part('Think about it', verse['reflection']),
              _Part('Pray', verse['prayer_point']),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  // With reading days set up, "Amen, I have read it" below does both.
                  if (week.isEmpty && asMap(amen).isNotEmpty) AmenButton(type: 'word', itemKey: _today(), amen: amen, style: buttonStyle),
                  ShareButton(text: _shared, style: buttonStyle),
                  OutlinedButton.icon(key: const Key('copyVerse'), style: buttonStyle, onPressed: () => _copy(context), icon: const Icon(Icons.copy, size: 18), label: const Text('Copy')),
                  NoteButton(title: asText(verse['reference']), style: buttonStyle),
                  if (onMore != null)
                    OutlinedButton.icon(key: const Key('moreVerses'), style: buttonStyle, onPressed: onMore, icon: const Icon(Icons.menu_book_outlined, size: 18), label: const Text('More verses')),
                ],
              ),
            ],
          ),
        ),
        if (week.isNotEmpty) ReadingWeek(reading: week),
      ],
    );
  }
}

/// Today in Uganda, which is how the website names the Word for the day.
String _today() => DateTime.now().toUtc().add(const Duration(hours: 3)).toIso8601String().substring(0, 10);

/// Says Amen to the Word, a prayer or a service summary, or takes it back, with how many members have.
/// Shows nothing when [amen] is empty: staff without a member record, or a website not set up for it.
class AmenButton extends StatefulWidget {
  const AmenButton({super.key, required this.type, required this.itemKey, required this.amen, this.style});

  final String type;
  final String itemKey;
  final Object? amen;
  final ButtonStyle? style;

  @override
  State<AmenButton> createState() => _AmenButtonState();
}

class _AmenButtonState extends State<AmenButton> {
  late Map<String, dynamic> _amen = asMap(widget.amen);
  bool _saving = false;

  @override
  void didUpdateWidget(AmenButton old) {
    super.didUpdateWidget(old);
    if (!identical(old.amen, widget.amen) && !_saving) _amen = asMap(widget.amen);
  }

  Future<void> _toggle() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final data = await context.read<Session>().api.post('amen', {'type': widget.type, 'key': widget.itemKey});
      if (mounted) setState(() => _amen = asMap(data['amen']));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_amen.isEmpty) return const SizedBox.shrink();
    final mine = _amen['mine'] == true;
    final count = asText(_amen['count'], '0');
    final icon = Icon(mine ? Icons.favorite : Icons.favorite_border, size: 18, color: mine ? AppColors.gold : null);
    final label = Text(count == '0' ? 'Amen' : 'Amen  $count');
    final onPressed = _saving ? null : _toggle;
    return Semantics(
      selected: mine,
      child: widget.style == null
          ? TextButton.icon(onPressed: onPressed, icon: icon, label: label)
          : OutlinedButton.icon(style: widget.style, onPressed: onPressed, icon: icon, label: label),
    );
  }
}

/// Copies text so it can be pasted into a message.
class CopyButton extends StatelessWidget {
  const CopyButton({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => TextButton.icon(
        icon: const Icon(Icons.copy, size: 18),
        label: const Text('Copy'),
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          await Clipboard.setData(ClipboardData(text: text));
          messenger.showSnackBar(const SnackBar(content: Text('Copied. Paste it in a message to share it.')));
        },
      );
}

/// The days this week on which the member read the Word, and the button that says Amen and records today.
class ReadingWeek extends StatefulWidget {
  const ReadingWeek({super.key, required this.reading});

  final Map<String, dynamic> reading;

  @override
  State<ReadingWeek> createState() => _ReadingWeekState();
}

class _ReadingWeekState extends State<ReadingWeek> {
  late Map<String, dynamic> _reading = widget.reading;
  bool _saving = false;

  @override
  void didUpdateWidget(ReadingWeek old) {
    super.didUpdateWidget(old);
    if (!identical(old.reading, widget.reading) && !_saving) _reading = widget.reading;
  }

  Future<void> _markRead() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final data = await context.read<Session>().api.post('mark_word_read', {});
      if (mounted) setState(() => _reading = asMap(data['reading']));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final days = List<Map<String, dynamic>>.from(_reading['week'] as List? ?? []);
    final readToday = _reading['read_today'] == true;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(asText(_reading['message']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final d in days)
                  Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Semantics(
                    label: '${formatDate(d['date'], 'EEEE')}, ${d['read'] == true ? 'read' : 'not read'}',
                    excludeSemantics: true,
                    child: Column(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: d['read'] == true ? AppColors.gold : AppColors.field,
                            border: d['today'] == true ? Border.all(color: AppColors.purple, width: 2) : null,
                          ),
                          child: d['read'] == true ? const Icon(Icons.check, size: 18, color: AppColors.purpleDark) : null,
                        ),
                        const SizedBox(height: 4),
                        Text(formatDate(d['date'], 'E'), style: TextStyle(fontSize: 12, color: muted, fontWeight: d['today'] == true ? FontWeight.w700 : FontWeight.w400)),
                      ],
                    ),
                  ))),
              ],
            ),
            if (!readToday) ...[
              const SizedBox(height: 16),
              FilledButton.icon(key: const Key('markWordRead'), onPressed: _saving ? null : _markRead, icon: const Icon(Icons.volunteer_activism), label: const Text('Amen, I have read it')),
            ] else ...[
              const SizedBox(height: 14),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle, color: AppColors.success, size: 20),
                  SizedBox(width: 8),
                  Flexible(child: Text("Amen. You have read today's Word.", style: TextStyle(fontWeight: FontWeight.w700))),
                ],
              ),
            ],
            if (_reading['total'] != null) ...[
              const SizedBox(height: 12),
              Text(
                'This month: ${asText(_reading['month'], '0')} · In all: ${asText(_reading['total'], '0')} days read.\nChurch leaders can see your reading days, so they can encourage you.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 13, height: 1.45),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Verse, reference, reflection and prayer.
class _VerseText extends StatelessWidget {
  const _VerseText({required this.verse});

  final Map<String, dynamic> verse;

  @override
  Widget build(BuildContext context) {
    final translation = asText(verse['translation']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          asText(verse['verse_text']),
          style: const TextStyle(fontFamily: 'serif', fontSize: 17, height: 1.55, color: Color(0xFF2A2233)),
        ),
        const SizedBox(height: 10),
        Text(
          '— ${asText(verse['reference'])}${translation.isEmpty ? '' : ' ($translation)'}',
          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.purple, fontSize: 14.5),
        ),
        _Part('Reflection', verse['reflection']),
        _Part('Prayer', verse['prayer_point']),
      ],
    );
  }
}

/// A headed paragraph; nothing when there is no text.
class _Part extends StatelessWidget {
  const _Part(this.title, this.text);

  final String title;
  final Object? text;

  @override
  Widget build(BuildContext context) {
    final body = asText(text);
    if (body.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 3),
          Text(body, style: const TextStyle(height: 1.55)),
        ],
      ),
    );
  }
}

/// What was taught at one service, as a post: preacher, theme, readings, lessons and how to live it.
class ServiceSummaryCard extends StatefulWidget {
  const ServiceSummaryCard({super.key, required this.summary});

  final Map<String, dynamic> summary;

  @override
  State<ServiceSummaryCard> createState() => _ServiceSummaryCardState();
}

class _ServiceSummaryCardState extends State<ServiceSummaryCard> {
  static const _longText = 260;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final title = asText(s['title']);
    final preacher = asText(s['preacher']);
    final by = preacher.isEmpty ? title : preacher;
    final sermon = asText(s['sermon_title']);
    final theme = asText(s['theme']);
    final heading = sermon.isNotEmpty ? sermon : (theme.isNotEmpty ? theme : title);
    final memoryVerse = asText(s['memory_verse']);
    final readings = asText(s['readings']);
    final lessons = asText(s['lessons']);
    final live = asText(s['recommendations']);
    final shared = [heading, if (memoryVerse.isNotEmpty) 'Memory verse: $memoryVerse', if (readings.isNotEmpty) 'Readings: $readings', if (lessons.isNotEmpty) lessons, if (live.isNotEmpty) 'Live it this week: $live'].join('\n');
    final recording = asText(s['recording_url']);
    final image = asText(s['image_url']);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.purple,
                  foregroundColor: Colors.white,
                  child: const Icon(Icons.church_outlined, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(by, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                      Text(
                        [if (preacher.isNotEmpty) title, formatDate(s['service_date'], 'EEE, d MMM y')].where((t) => t.isNotEmpty).join(' · '),
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (image.isNotEmpty) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.network(image, width: double.infinity, height: 190, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
            ],
            const SizedBox(height: 14),
            Text(heading, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.3)),
            if (theme.isNotEmpty && theme != heading) Text('Theme: $theme', style: TextStyle(color: muted)),
            if (readings.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(readings, style: const TextStyle(color: AppColors.purple, fontWeight: FontWeight.w700)),
            ],
            if (lessons.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(lessons, maxLines: _open ? null : 6, overflow: _open ? null : TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, height: 1.6)),
              if (!_open && (lessons.length > _longText || '\n'.allMatches(lessons).length > 5))
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                  onPressed: () => setState(() => _open = true),
                  child: const Text('Read more'),
                ),
            ],
            if (memoryVerse.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.field, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Memory verse', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.purple)),
                    const SizedBox(height: 3),
                    Text(memoryVerse, style: const TextStyle(fontFamily: 'serif', fontSize: 17, height: 1.5)),
                  ],
                ),
              ),
            ],
            if (live.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.goldSoft, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Live it this week', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.goldText)),
                    const SizedBox(height: 3),
                    Text(live, style: const TextStyle(height: 1.55)),
                  ],
                ),
              ),
            ],
            TeachingList('Think about it', s['questions'], numbered: true),
            TeachingList('Pray', s['prayer_points']),
            if (recording.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Recording', style: TextStyle(fontWeight: FontWeight.w700)),
              SelectableText(recording, style: const TextStyle(color: AppColors.purple)),
            ],
            const Divider(height: 24),
            Wrap(
              spacing: 8,
              children: [
                AmenButton(type: 'summary', itemKey: asText(s['id']), amen: s['amen']),
                ShareButton(text: shared, subject: heading),
                CopyButton(text: shared),
                NoteButton(title: heading),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The Word for today, then other recent verses.
class DailyWordView extends StatelessWidget {
  const DailyWordView({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<Session>().api;
    return RemoteView(
      load: () => api.get('daily_word'),
      builder: (context, data) {
        final today = asMap(data['today']);
        final items = List<Map<String, dynamic>>.from(data['items'] as List? ?? []);
        if (today.isEmpty) return const MessageView(icon: Icons.auto_stories_outlined, message: 'No verses have been published yet. Please check again soon.');
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TodayWordCard(verse: today, reading: asMap(data['reading']), amen: data['amen']),
            if (items.isNotEmpty) const SectionTitle('More verses'),
            for (final v in items)
              Card(
                child: Padding(padding: const EdgeInsets.all(16), child: _VerseText(verse: v)),
              ),
          ],
        );
      },
    );
  }
}

/// Summaries of past services, newest first.
class ServiceSummariesView extends StatelessWidget {
  const ServiceSummariesView({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<Session>().api;
    return RemoteView(
      load: () => api.get('service_summaries'),
      builder: (context, data) {
        final items = List<Map<String, dynamic>>.from(data['items'] as List? ?? []);
        if (items.isEmpty) return const MessageView(icon: Icons.menu_book_outlined, message: 'No service summaries have been published yet.');
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [for (final s in items) ServiceSummaryCard(summary: s)],
        );
      },
    );
  }
}
