import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/session.dart';
import 'ui.dart';

/// Turns fingerprint sign-in on or off on the Profile page. Hidden on phones without a fingerprint set up.
class FingerprintTile extends StatefulWidget {
  const FingerprintTile({super.key});

  @override
  State<FingerprintTile> createState() => _FingerprintTileState();
}

class _FingerprintTileState extends State<FingerprintTile> {
  bool _busy = false;

  Future<void> _change(bool on) async {
    final session = context.read<Session>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await session.setFingerprint(on);
    if (mounted) setState(() => _busy = false);
    if (problem != null && problem.isNotEmpty) messenger.showSnackBar(SnackBar(content: Text(problem)));
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    if (!session.fingerprintAvailable) return const SizedBox.shrink();
    return Column(
      children: [
        SwitchListTile(
          key: const Key('fingerprintSwitch'),
          secondary: const IconBadge(Icons.fingerprint, size: 40),
          title: const Text('Sign in with fingerprint'),
          subtitle: const Text('Ask for your fingerprint when the app opens'),
          value: session.fingerprintOn,
          onChanged: _busy ? null : _change,
        ),
        const Divider(indent: 16, endIndent: 16),
      ],
    );
  }
}
