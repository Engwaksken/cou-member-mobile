import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'login_screen.dart' show FormAlert;
import 'profile_screen.dart' show validateNewPassword;

/// Shown after the first sign-in with the starting password. Nothing else opens until the member has
/// created their own password.
class CreatePasswordScreen extends StatefulWidget {
  const CreatePasswordScreen({super.key});

  @override
  State<CreatePasswordScreen> createState() => _CreatePasswordScreenState();
}

class _CreatePasswordScreenState extends State<CreatePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<Session>().createPassword(_new.text, _confirm.text, phone: _phone.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = context.watch<Session>();
    return AuthLayout(
      title: 'Create your password',
      subtitle: 'Welcome, ${session.displayName}',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('This is your first sign-in. Create your own password to continue. You will use it for the app and the website.',
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4)),
            const SizedBox(height: 20),
            if (_error != null) FormAlert(text: _error!, color: scheme.errorContainer, icon: Icons.error_outline),
            if (session.confirmPhone) ...[
              TextFormField(
                key: const Key('confirmPhone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Your phone number',
                  helperText: 'The number the church has for you. This keeps your account safe.',
                  helperMaxLines: 2,
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: (v) => (v ?? '').replaceAll(RegExp(r'\D'), '').length < 9 ? 'Enter your full phone number.' : null,
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              key: const Key('createPassword'),
              controller: _new,
              obscureText: !_show,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'New password',
                helperText: 'At least 8 characters, with upper and lower case letters and a number.',
                helperMaxLines: 2,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide password' : 'Show password',
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
              validator: validateNewPassword,
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('createPasswordAgain'),
              controller: _confirm,
              obscureText: !_show,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: 'Type it again', prefixIcon: Icon(Icons.lock_reset)),
              validator: (v) => v != _new.text ? 'The passwords do not match.' : null,
            ),
            const SizedBox(height: 20),
            FilledButton(style: authButtonStyle, key: const Key('savePassword'), onPressed: _busy ? null : _submit, child: Text(_busy ? 'Saving...' : 'Save and continue')),
            const SizedBox(height: 8),
            TextButton(onPressed: _busy ? null : session.signOut, child: const Text('Sign out')),
          ],
        ),
      ),
    );
  }
}
