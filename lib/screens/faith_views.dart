import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/remote_view.dart';
import '../widgets/share_button.dart';
import '../widgets/ui.dart';
import '../widgets/voice_note.dart';
import 'notes_screen.dart';
import 'word_views.dart';

/// Lines of text as separate entries, without the numbers or bullets they were typed with.
List<String> textLines(Object? text) =>
    [for (final line in asText(text).split('\n')) line.replaceFirst(RegExp(r'^\s*(\d{1,2}[.)]|[-*•])\s+'), '').trim()].where((l) => l.isNotEmpty).toList();

/// Questions to think about, or things to pray for, under a small heading.
class TeachingList extends StatelessWidget {
  const TeachingList(this.title, this.text, {super.key, this.numbered = false});

  final String title;
  final Object? text;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final lines = textLines(text);
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final (i, line) in lines.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 24, child: Text(numbered ? '${i + 1}.' : '•', style: const TextStyle(height: 1.5, color: AppColors.purple, fontWeight: FontWeight.w700))),
                  Expanded(child: Text(line, style: const TextStyle(height: 1.5))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The kinds of lessons, as the website names them.
const faithKinds = [
  (key: 'devotional', label: 'Devotionals', one: 'Devotional', icon: Icons.wb_sunny_outlined),
  (key: 'reading', label: 'Weekly Readings', one: 'Weekly Reading', icon: Icons.calendar_view_week_outlined),
  (key: 'study', label: 'Bible Study', one: 'Bible Study Lesson', icon: Icons.menu_book_outlined),
  (key: 'discipleship', label: 'Discipleship', one: 'Discipleship Lesson', icon: Icons.directions_walk),
];

/// A devotional, weekly reading or lesson.
class FaithCard extends StatelessWidget {
  const FaithCard({super.key, required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final kind = faithKinds.firstWhere((k) => k.key == item['type'], orElse: () => faithKinds.first);
    final date = formatDate(item['date'], 'EEE, d MMM y');
    final lesson = item['lesson_no'] is int && item['lesson_no'] > 0 ? 'Lesson ${item['lesson_no']}' : '';
    final when = date.isNotEmpty ? (kind.key == 'reading' ? 'Week of $date' : date) : [asText(item['series']), lesson].where((t) => t.isNotEmpty).join(' · ');
    final reference = asText(item['reference']);
    final shared = [asText(item['title']), if (reference.isNotEmpty) reference, asText(item['body'])].join('\n');
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHead(icon: kind.icon, title: kind.one, subtitle: when),
            const SizedBox(height: 14),
            Text(asText(item['title']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.3)),
            if (reference.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(reference, style: const TextStyle(color: AppColors.purple, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 10),
            Text(asText(item['body']), style: const TextStyle(fontSize: 15.5, height: 1.6)),
            TeachingList('Think about it', item['questions'], numbered: true),
            TeachingList('Pray', item['prayer_point']),
            const Divider(height: 24),
            ActionRow(
              children: [
                AmenButton(type: 'faith', itemKey: asText(item['id']), amen: item['amen']),
                ShareButton(text: shared, subject: asText(item['title'])),
                NoteButton(title: asText(item['title'])),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CardHead extends StatelessWidget {
  const _CardHead({required this.icon, required this.title, required this.subtitle});

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          CircleAvatar(radius: 22, backgroundColor: AppColors.purple, foregroundColor: Colors.white, child: Icon(icon, size: 22)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                if (subtitle.isNotEmpty) Text(subtitle, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
              ],
            ),
          ),
        ],
      );
}

/// Devotionals, weekly readings, Bible studies and discipleship lessons.
class GrowView extends StatefulWidget {
  const GrowView({super.key});

  @override
  State<GrowView> createState() => _GrowViewState();
}

class _GrowViewState extends State<GrowView> {
  String _kind = faithKinds.first.key;

  @override
  Widget build(BuildContext context) {
    final api = context.read<Session>().api;
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              for (final k in faithKinds)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(k.label), selected: _kind == k.key, onSelected: (_) => setState(() => _kind = k.key)),
                ),
            ],
          ),
        ),
        Expanded(
          child: RemoteView(
            key: ValueKey(_kind),
            load: () => api.get('grow', {'type': _kind}),
            builder: (context, data) {
              final items = List<Map<String, dynamic>>.from(data['items'] as List? ?? []);
              if (items.isEmpty) return MessageView(icon: Icons.spa_outlined, message: asText(data['empty'], 'Nothing has been published yet.'));
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final (i, item) in items.indexed) ...[
                    if (asText(item['series']).isNotEmpty && (i == 0 || items[i - 1]['series'] != item['series'])) SectionTitle(asText(item['series'])),
                    FaithCard(item: item),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Testimonies, or the church's prayer list: what members shared, a form to send your own, and what you sent.
class FellowshipView extends StatefulWidget {
  const FellowshipView({super.key, required this.testimonies});

  final bool testimonies;

  @override
  State<FellowshipView> createState() => _FellowshipViewState();
}

class _FellowshipViewState extends State<FellowshipView> {
  final _viewKey = GlobalKey<RemoteViewState>();

  /// Longest voice note the server accepts; 0 until it says that it takes them.
  int _voiceSeconds = 0;

  String get _kind => widget.testimonies ? 'testimony' : 'request';

  /// Opens the form; with [record] the microphone starts straight away.
  Future<void> _write({bool record = false}) async {
    final sent = await showModalBottomSheet<String>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _FellowshipForm(testimony: widget.testimonies, voiceSeconds: _voiceSeconds, record: record));
    if (sent == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(sent)));
    _viewKey.currentState?.reload();
  }

  Future<void> _set(Map<String, dynamic> item, String status) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<Session>().api.post('set_fellowship', {'kind': _kind, 'id': item['id'], 'status': status});
      messenger.showSnackBar(SnackBar(content: Text(status == 'Answered' ? 'Thanks be to God!' : 'It has been withdrawn.')));
      _viewKey.currentState?.reload();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : 'Please try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<Session>().api;
    final isMember = context.watch<Session>().account.isMember;
    final hasVoice = context.read<Session>().voice != null;
    final testimonies = widget.testimonies;
    return RemoteView(
      key: _viewKey,
      load: () => api.get('fellowship', {'kind': _kind}),
      builder: (context, data) {
        final items = List<Map<String, dynamic>>.from(data['items'] as List? ?? []);
        final mine = List<Map<String, dynamic>>.from(data['mine'] as List? ?? []);
        _voiceSeconds = data['voice'] == true ? asDouble(data['voice_max_seconds']).round() : 0;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (isMember)
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: Key('write-$_kind'),
                      onPressed: _write,
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(testimonies ? 'Share your testimony' : 'Ask for prayer'),
                    ),
                  ),
                  if (hasVoice && _voiceSeconds > 0) ...[
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: Key('record-$_kind'),
                      tooltip: testimonies ? 'Record your testimony' : 'Record a prayer request',
                      style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                      onPressed: () => _write(record: true),
                      icon: const Icon(Icons.mic),
                    ),
                  ],
                ],
              ),
            if (mine.isNotEmpty) SectionTitle(testimonies ? 'My testimonies' : 'My requests'),
            for (final m in mine) _MineCard(kind: _kind, item: m, onSet: _set, canAnswer: !testimonies),
            SectionTitle(testimonies ? 'From our church' : 'Pray for one another'),
            if (items.isEmpty)
              EmptyNote(
                icon: testimonies ? Icons.forum_outlined : Icons.volunteer_activism_outlined,
                text: testimonies ? 'No testimonies have been shared yet.' : 'Requests that members share with the church appear here.',
              ),
            for (final item in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CardHead(icon: testimonies ? Icons.forum_outlined : Icons.volunteer_activism_outlined, title: asText(item['by']), subtitle: formatDate(item['date'], 'd MMM y')),
                      const SizedBox(height: 12),
                      Text(asText(item['title']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.3)),
                      if (item['answered'] == true)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Answered. Thanks be to God!', style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w700)),
                        ),
                      if (asText(item['body']).isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(asText(item['body']), style: const TextStyle(fontSize: 15.5, height: 1.6)),
                      ],
                      FellowshipVoice(kind: _kind, item: item),
                      const Divider(height: 24),
                      AmenButton(type: _kind, itemKey: asText(item['id']), amen: item['amen']),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Something this member sent, with its status and a leader's reply.
class _MineCard extends StatelessWidget {
  const _MineCard({required this.kind, required this.item, required this.onSet, required this.canAnswer});

  final String kind;
  final Map<String, dynamic> item;
  final void Function(Map<String, dynamic> item, String status) onSet;
  final bool canAnswer;

  @override
  Widget build(BuildContext context) {
    final reply = asText(item['reply']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 6, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(asText(item['title']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  tooltip: 'Actions',
                  onSelected: (status) => onSet(item, status),
                  itemBuilder: (_) => [
                    if (canAnswer && item['status'] != 'Answered') const PopupMenuItem(value: 'Answered', child: Text('God answered')),
                    const PopupMenuItem(value: 'Withdrawn', child: Text('Withdraw')),
                  ],
                ),
              ],
            ),
            Text('${asText(item['status_text'])} · ${formatDate(item['date'], 'd MMM y')}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
            FellowshipVoice(kind: kind, item: item),
            if (reply.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 10, right: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.goldSoft, borderRadius: BorderRadius.circular(12)),
                child: Text('From a church leader: $reply', style: const TextStyle(height: 1.5)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Writes or records a testimony or prayer request. Closes with the server's message once sent.
class _FellowshipForm extends StatefulWidget {
  const _FellowshipForm({required this.testimony, required this.voiceSeconds, this.record = false});

  final bool testimony;

  /// Longest voice note that can be sent; 0 when only writing is possible.
  final int voiceSeconds;

  /// Start recording as soon as the form opens.
  final bool record;

  @override
  State<_FellowshipForm> createState() => _FellowshipFormState();
}

class _FellowshipFormState extends State<_FellowshipForm> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  VoiceNote? _voice;
  bool _recording = false;
  bool _share = false;
  bool _showName = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  bool _canRecord(Session session) => session.voice != null && widget.voiceSeconds > 0;

  Future<void> _send() async {
    final session = context.read<Session>();
    final voice = _voice;
    if (_title.text.trim().isEmpty || (_body.text.trim().isEmpty && voice == null)) {
      setState(() => _error = _canRecord(session) ? 'Write a short title, then write your message or record it.' : 'Write a short title and your message.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final kind = widget.testimony ? 'testimony' : 'request';
    try {
      await session.voice?.stopPlaying();
      final result = voice == null
          ? await session.api.post('send_fellowship', {'kind': kind, 'title': _title.text, 'body': _body.text, 'show_name': _showName, 'share': _share})
          : await session.api.upload('send_fellowship', 'voice', voice.sound, 'voice.m4a', timeout: const Duration(minutes: 3), values: {
              'kind': kind,
              'title': _title.text,
              'body': _body.text,
              // Form values are text, and the server reads an empty one as no.
              'show_name': _showName ? '1' : '',
              'share': _share ? '1' : '',
              'voice_seconds': '${voice.seconds}',
            });
      if (mounted) Navigator.pop(context, asText(result['message']));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e is ApiException ? e.message : 'It could not be sent. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.testimony ? 'Share your testimony' : 'Ask for prayer', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          TextField(key: const Key('fellowship-title'), controller: _title, maxLength: 180, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Title')),
          TextField(
            key: const Key('fellowship-body'),
            controller: _body,
            minLines: 4,
            maxLines: 8,
            maxLength: 5000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: widget.testimony ? 'What happened?' : 'What should we pray for?', alignLabelWithHint: true),
          ),
          if (_canRecord(session)) ...[
            VoiceNoteRecorder(
              voice: session.voice!,
              maxSeconds: widget.voiceSeconds,
              autoStart: widget.record,
              onChanged: (note) => setState(() => _voice = note),
              onRecording: (on) => setState(() => _recording = on),
            ),
            const SizedBox(height: 8),
          ],
          if (!widget.testimony)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _share,
              onChanged: (v) => setState(() => _share = v ?? false),
              title: const Text("Put it on the church's prayer list"),
              subtitle: const Text('Leave this empty and only the church leaders will read or hear it.'),
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _showName,
            onChanged: (v) => setState(() => _showName = v ?? false),
            title: const Text('Show my name to other members'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          FilledButton(onPressed: _sending || _recording ? null : _send, child: Text(_sending ? 'Sending...' : 'Send')),
        ],
      ),
    );
  }
}
