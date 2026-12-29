import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/config.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'forgot_password_screen.dart';
import 'verify_code_screen.dart';

/// Sign in with a member number, pledge number, username or email, and the website password.
/// Accounts without a member record then enter a code emailed to them.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  bool _useFingerprint = false;

  @override
  void initState() {
    super.initState();
    final session = context.read<Session>();
    if (session.promptFingerprint) {
      session.promptFingerprint = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
    }
  }

  /// Signs in with the fingerprint; the password form stays there for when it does not work.
  Future<void> _unlock() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await context.read<Session>().unlock();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = (problem ?? '').isEmpty ? null : problem;
    });
  }

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pending = await (context.read<Session>()..wantFingerprint = _useFingerprint).signIn(_identifier.text, _password.text);
      if (pending != null && mounted) {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VerifyCodeScreen(pending: pending)));
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      debugPrint('Sign-in failed: $e');
      if (mounted) setState(() => _error = 'Sign-in failed. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = context.watch<Session>();
    final notice = session.notice;
    return AuthLayout(
      title: AppConfig.appName,
      subtitle: 'Church of Uganda',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Welcome', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('Members, leaders and church staff all sign in here.', style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 20),
            if (notice != null && _error == null) FormAlert(text: notice, color: scheme.secondaryContainer),
            if (_error != null) FormAlert(text: _error!, color: scheme.errorContainer, icon: Icons.error_outline),
            TextFormField(
              key: const Key('identifier'),
              controller: _identifier,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Member no, username or email',
                hintText: 'e.g. RCOU-2026-0001 or your username',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your member number, pledge number, username or email.' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('password'),
              controller: _password,
              obscureText: !_showPassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
              ),
              validator: (v) => (v ?? '').isEmpty ? 'Enter your password.' : null,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('forgotPassword'),
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => ForgotPasswordScreen(identifier: _identifier.text)),
                        ),
                child: const Text('Forgot password?'),
              ),
            ),
            if (session.fingerprintAvailable && !session.fingerprintReady)
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  key: const Key('useFingerprint'),
                  value: _useFingerprint,
                  onChanged: _busy ? null : (v) => setState(() => _useFingerprint = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  title: const Text('Use my fingerprint next time'),
                ),
              ),
            const SizedBox(height: 4),
            FilledButton(
              style: authButtonStyle,
              key: const Key('signIn'),
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.primary))
                  : const Text('Sign in'),
            ),
            if (session.fingerprintReady) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('fingerprintSignIn'),
                style: authButtonStyle,
                onPressed: _busy ? null : _unlock,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Sign in with fingerprint'),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              'First time? Use the starting password from the church office, then create your own. After that, use the same password as the church website. Leaders and staff also get a sign-in code by email.',
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// Coloured message box above a form.
class FormAlert extends StatelessWidget {
  const FormAlert({super.key, required this.text, required this.color, this.icon = Icons.info_outline});

  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14.5, height: 1.35))),
        ],
      ),
    );
  }
}
