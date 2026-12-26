import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/remote_view.dart';
import '../widgets/share_button.dart';
import '../widgets/ui.dart';

/// Sticky note colours, with the website's names.
const noteColors = <String, Color>{
  'yellow': Color(0xFFFFF1A6),
  'pink': Color(0xFFFFD3E2),
  'blue': Color(0xFFCBE6FF),
  'green': Color(0xFFD3F2C4),
  'orange': Color(0xFFFFDCB4),
  'purple': Color(0xFFE4D8FF),
};
const _ink = Color(0xFF2A2433);

/// Opens a new note, with [title] filled in when it is about something on the screen.
Future<bool> openNewNote(BuildContext context, {String title = ''}) => _openEditor(context, {'title': title});

Future<bool> _openEditor(BuildContext context, Map<String, dynamic> note) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await Navigator.push<bool>(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => NoteEditor(note: note)));
  if (saved != true) return false;
  messenger.showSnackBar(const SnackBar(content: Text('Note saved.')));
  return true;
}

/// Starts a note about something on the screen. Notes belong to a member, so staff without a member record see nothing.
class NoteButton extends StatelessWidget {
  const NoteButton({super.key, required this.title, this.style});

  final String title;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    if (!context.watch<Session>().account.isMember) return const SizedBox.shrink();
    const icon = Icon(Icons.edit_note, size: 20);
    const label = Text('Note');
    void open() => openNewNote(context, title: title);
    return style == null
        ? TextButton.icon(onPressed: open, icon: icon, label: label)
        : OutlinedButton.icon(style: style, onPressed: open, icon: icon, label: label);
  }
}

/// The member's private notes, the same ones as on the website.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _viewKey = GlobalKey<RemoteViewState>();
  String _query = '';

  Future<Map<String, dynamic>> _load() async {
    try {
      return await context.read<Session>().api.get('notes');
    } on ApiException catch (e) {
      if (e.statusCode == 404) throw ApiException('Notes are not ready on the church website yet. Please try again later.', statusCode: 404);
      rethrow;
    }
  }

  Future<void> _edit(Map<String, dynamic> note) async {
    if (await _openEditor(context, note) && mounted) await _viewKey.currentState?.reload();
  }

  Future<void> _send(String action, Map<String, dynamic> note) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<Session>().api.post(action, {'id': note['id']});
      if (action == 'delete_note') messenger.showSnackBar(const SnackBar(content: Text('Note deleted.')));
      if (mounted) await _viewKey.currentState?.reload();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _delete(Map<String, dynamic> note) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('"${asText(note['title'])}" will be permanently removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(key: const Key('confirmDeleteNote'), onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure == true && mounted) await _send('delete_note', note);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Notes')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addNote'),
        onPressed: () => _edit(const {}),
        icon: const Icon(Icons.add),
        label: const Text('Add note'),
      ),
      body: RemoteView(
        key: _viewKey,
        load: _load,
        builder: (context, data) {
          final all = List<Map<String, dynamic>>.from(data['items'] as List? ?? []);
          if (all.isEmpty) {
            return const MessageView(icon: Icons.edit_note, message: 'No notes yet. Write down a verse, a prayer or something you learnt on Sunday. Only you can see your notes.');
          }
          final query = _query.toLowerCase();
          final notes = [
            for (final n in all)
              if ('${n['title']} ${n['text']}'.toLowerCase().contains(query)) n,
          ];
          return ListView(
            // Room for the button, so it never covers the last note.
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              TextField(
                key: const Key('searchNotes'),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search my notes'),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
              const SizedBox(height: 10),
              if (notes.isEmpty) const EmptyNote(icon: Icons.search_off, text: 'No note matches your search.'),
              for (final n in notes)
                _NoteCard(
                  key: ValueKey('note-${n['id']}'),
                  note: n,
                  onOpen: () => _edit(n),
                  onPin: data['can_pin'] == true ? () => _send('pin_note', n) : null,
                  onDelete: () => _delete(n),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({super.key, required this.note, required this.onOpen, required this.onPin, required this.onDelete});

  final Map<String, dynamic> note;
  final VoidCallback onOpen;
  final VoidCallback? onPin;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final title = asText(note['title']);
    final pinned = note['pinned'] == true;
    return Card(
      color: noteColors[note['color']] ?? noteColors['yellow'],
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (pinned) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.push_pin, size: 18, color: Color(0xFFC22B2B), semanticLabel: 'Pinned')),
                  Expanded(child: Text(title, style: const TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.w800, height: 1.3))),
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'Actions',
                    icon: const Icon(Icons.more_vert, color: _ink),
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      if (onPin != null) PopupMenuItem(value: onPin, child: Text(pinned ? 'Unpin' : 'Pin to the top')),
                      PopupMenuItem(value: () => shareText(context, '$title\n\n${asText(note['text'])}', subject: title), child: const Text('Share')),
                      PopupMenuItem(value: onDelete, child: const Text('Delete')),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(asText(note['text']), maxLines: 6, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _ink, fontSize: 15.5, height: 1.55)),
              ),
              const SizedBox(height: 10),
              Text(formatDate(note['date']), style: const TextStyle(color: Color(0xFF4E4659), fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Writes or changes one note. Closes with true once it is saved.
class NoteEditor extends StatefulWidget {
  const NoteEditor({super.key, required this.note});

  final Map<String, dynamic> note;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late final _title = TextEditingController(text: asText(widget.note['title']));
  late final _text = TextEditingController(text: asText(widget.note['text']));
  late DateTime _date = DateTime.tryParse(asText(widget.note['date'])) ?? DateTime.now();
  late String _color = noteColors.containsKey(widget.note['color']) ? widget.note['color'] as String : 'yellow';
  late final String _before = _state();
  bool _saving = false;
  String? _error;

  String _state() => [_title.text, _text.text, _date.toIso8601String(), _color].join('\u0000');

  @override
  void initState() {
    super.initState();
    _before; // Remembers how the note was when it was opened.
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _text.text.trim().isEmpty) {
      setState(() => _error = 'Write a title and your note.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<Session>().api.post('save_note', {
        if (widget.note['id'] != null) 'id': widget.note['id'],
        'title': _title.text.trim(),
        'text': _text.text.trim(),
        'date': _date.toIso8601String().substring(0, 10),
        'color': _color,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException && e.statusCode != 404 ? e.message : 'Your note could not be saved. Please try again.';
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(1950), lastDate: DateTime(2100));
    if (picked != null && mounted) setState(() => _date = picked);
  }

  /// Asks before what was written is lost.
  Future<void> _close() async {
    if (_saving) return;
    if (_state() != _before) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Leave without saving?'),
          content: const Text('What you wrote will be lost.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep writing')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: _close),
          title: Text(widget.note['id'] == null ? 'New note' : 'Edit note'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextField(key: const Key('noteTitle'), controller: _title, maxLength: 180, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Title')),
            const SizedBox(height: 6),
            TextField(
              key: const Key('noteText'),
              controller: _text,
              autofocus: true,
              minLines: 8,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note', alignLabelWithHint: true),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              children: [
                for (final e in noteColors.entries)
                  IconButton(
                    key: Key('color-${e.key}'),
                    tooltip: '${e.key[0].toUpperCase()}${e.key.substring(1)}',
                    isSelected: e.key == _color,
                    onPressed: () => setState(() => _color = e.key),
                    icon: CircleAvatar(
                      radius: 17,
                      backgroundColor: e.key == _color ? AppColors.purple : AppColors.outline,
                      child: CircleAvatar(radius: e.key == _color ? 14 : 16, backgroundColor: e.value, child: e.key == _color ? const Icon(Icons.check, size: 16, color: _ink) : null),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event_outlined, size: 20), label: Text(formatDate(_date.toIso8601String()))),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 8),
            FilledButton(key: const Key('saveNote'), onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving...' : 'Save note')),
          ],
        ),
      ),
    );
  }
}
