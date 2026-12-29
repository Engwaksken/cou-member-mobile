import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'login_screen.dart' show FormAlert;

/// Second step of a sign-in for anyone who is not a plain member (leaders, staff, admins): the 6-digit code
/// emailed to them, as on the website.
class VerifyCodeScreen extends StatefulWidget {
  const VerifyCodeScreen({super.key, required this.pending});

  final PendingSignIn pending;

  @override
  State<VerifyCodeScreen> createState() => _VerifyCodeScreenState();
}

class _VerifyCodeScreenState extends State<VerifyCodeScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  late String _info = widget.pending.message;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_code.text.trim().length != 6) {
      setState(() => _error = 'Enter the 6-digit code from the email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<Session>().verifyCode(widget.pending, _code.text);
      // The home screen replaces sign-in underneath; close this page to show it.
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } on ApiException catch (e) {
      if (!mounted) return;
      // 410: the sign-in expired or ran out of tries, so start again.
      if (e.statusCode == 410) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
        return;
      }
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await context.read<Session>().resendCode(widget.pending);
      if (mounted) setState(() => _info = message);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AuthLayout(
      title: 'Check your email',
      subtitle: widget.pending.maskedEmail.isEmpty ? 'Enter your sign-in code' : 'Code sent to ${widget.pending.maskedEmail}',
      compact: true,
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) FormAlert(text: _error!, color: scheme.errorContainer, icon: Icons.error_outline),
          if (_error == null) FormAlert(text: _info, color: scheme.secondaryContainer, icon: Icons.mark_email_read_outlined),
          TextField(
            key: const Key('loginCode'),
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 10),
            decoration: const InputDecoration(labelText: '6-digit code', counterText: ''),
            onSubmitted: (_) => _verify(),
          ),
          const SizedBox(height: 20),
          FilledButton(
            style: authButtonStyle,
            key: const Key('verifyCode'),
            onPressed: _busy ? null : _verify,
            child: _busy ? SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.primary)) : const Text('Verify and sign in'),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: _busy ? null : _resend, child: const Text('Send a new code')),
          const SizedBox(height: 8),
          Text(
            'Leaders, staff and other church users confirm each new sign-in with a code sent to their email.',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13.5),
          ),
        ],
      ),
    );
  }
}
