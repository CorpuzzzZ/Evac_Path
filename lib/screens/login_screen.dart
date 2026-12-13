import 'package:flutter/material.dart';

import '../models/auth_models.dart';
import '../services/auth_service.dart';
import '../state/auth_store.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Shared EvacPath brand header for Setup and Login screens.
class _AuthHeader extends StatelessWidget {
  final String subtitle;
  const _AuthHeader({required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: EvacColors.red.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: EvacColors.red.withValues(alpha: 0.25)),
          ),
          child: const Icon(Icons.exit_to_app_rounded, color: EvacColors.red, size: 36),
        ),
        const SizedBox(height: 12),
        const Text(
          'EvacPath',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: EvacColors.ink),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: EvacColors.muted, fontSize: 15, height: 1.35),
        ),
      ],
    );
  }
}

/// Accessible error callout: always uses icon + text, never colour alone.
class AuthErrorBanner extends StatelessWidget {
  final String message;
  const AuthErrorBanner({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: EvacColors.red.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: EvacColors.red),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline_rounded, color: EvacColors.redDeep, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: EvacColors.redDeep, fontWeight: FontWeight.w700, height: 1.3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reusable password field with show/hide toggle and accessible tooltip.
class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? helperText;
  final TextInputAction textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final String? Function(String?)? validator;
  final bool enabled;

  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.helperText,
    this.textInputAction = TextInputAction.next,
    this.autofillHints,
    this.onSubmitted,
    this.validator,
    this.enabled = true,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      onFieldSubmitted: widget.onSubmitted,
      validator: widget.validator,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helperText,
        helperMaxLines: 2,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          tooltip: _obscure ? 'Show ${widget.label.toLowerCase()}' : 'Hide ${widget.label.toLowerCase()}',
          onPressed: widget.enabled ? () => setState(() => _obscure = !_obscure) : null,
          icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
        ),
      ),
    );
  }
}

/// Normal entry screen when local accounts are configured and the user is signed out.
class LoginScreen extends StatefulWidget {
  final AuthStore auth;
  const LoginScreen({super.key, required this.auth});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.auth.login(username: _user.text, password: _pass.text);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = LocalAuthRepository.genericLoginError);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _AuthHeader(subtitle: 'Building evacuation guidance and safety monitoring'),
                  const SizedBox(height: 20),
                  Panel(
                    title: 'Log in',
                    icon: Icons.lock_outline_rounded,
                    child: AutofillGroup(
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Sign in with your assigned Admin or Staff account.',
                              style: TextStyle(color: EvacColors.muted, height: 1.35),
                            ),
                            if (_error != null) ...[const SizedBox(height: 14), AuthErrorBanner(message: _error!)],
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _user,
                              enabled: !_busy,
                              autocorrect: false,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your email or username.' : null,
                              decoration: const InputDecoration(
                                labelText: 'Email or username',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 12),
                            PasswordField(
                              controller: _pass,
                              enabled: !_busy,
                              label: 'Password',
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              onSubmitted: (_) => _busy ? null : _submit(),
                              validator: (v) => (v ?? '').isEmpty ? 'Enter your password.' : null,
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: _busy ? null : _submit,
                              icon: _busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                    )
                                  : const Icon(Icons.login_rounded),
                              label: Text(_busy ? 'Signing in…' : 'Log in'),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Works offline on the EvacPath Wi-Fi. If the Admin password is forgotten, the project owner must clear app data to reset local accounts (this also clears local maintenance history).',
                              style: TextStyle(color: EvacColors.muted, fontSize: 12.5, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
