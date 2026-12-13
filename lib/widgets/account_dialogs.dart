import 'package:flutter/material.dart';

import '../models/auth_models.dart';
import '../services/auth_service.dart';
import '../services/evac_source.dart';
import '../state/auth_store.dart';
import '../theme.dart';
import 'common.dart';
import '../screens/login_screen.dart';

/// ESP32 address settings (Admin account menu). The ESP32 is the only data source.
class SettingsPanel extends StatefulWidget {
  final EvacSource source;
  const SettingsPanel({super.key, required this.source});

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late final TextEditingController _addr = TextEditingController(text: widget.source.address);
  String? _test;
  bool _testing = false;

  @override
  void dispose() {
    _addr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final src = widget.source;
    return Panel(
      title: 'ESP32 connection',
      icon: Icons.settings_input_antenna_rounded,
      trailing: ConnectionPill(source: src),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addr,
                  decoration: const InputDecoration(
                    labelText: 'ESP32 address',
                    helperText: 'Join the "EvacPath" Wi-Fi first. Default 192.168.4.1',
                    helperMaxLines: 2,
                    border: OutlineInputBorder(),
                    prefixText: 'http://',
                  ),
                  onSubmitted: (v) => src.setAddress(v),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.tonal(
                onPressed: _testing
                    ? null
                    : () async {
                        setState(() => _testing = true);
                        await src.setAddress(_addr.text);
                        final r = await src.testConnection(src.address);
                        if (mounted) {
                          setState(() {
                            _test = r;
                            _testing = false;
                          });
                        }
                      },
                child: Text(_testing ? 'Testing…' : 'Test & save'),
              ),
            ],
          ),
          if (_test != null) ...[
            const SizedBox(height: 8),
            Text(
              _test!,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: _test!.startsWith('Connected') ? EvacColors.go : EvacColors.danger,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Modal dialog for the Admin ESP32 settings from the header account menu.
Future<void> showAdminSettingsDialog(BuildContext context, EvacSource source) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListenableBuilder(
                listenable: source,
                builder: (context, _) => SettingsPanel(source: source),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Done')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Dialog for changing the signed-in user's own password (Admin or Staff).
Future<void> showChangePasswordDialog(BuildContext context, AuthStore auth) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ChangePasswordDialog(auth: auth),
  );
}

class _ChangePasswordDialog extends StatefulWidget {
  final AuthStore auth;
  const _ChangePasswordDialog({required this.auth});

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.auth.changeOwnPassword(currentPassword: _current.text, newPassword: _next.text);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password updated.')));
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not update password.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.auth.session;
    return AlertDialog(
      title: const Text('Change password'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (s != null)
                  Text(
                    'Account: ${s.username} (${s.role.label})',
                    style: const TextStyle(color: EvacColors.muted, fontWeight: FontWeight.w600),
                  ),
                if (_error != null) ...[const SizedBox(height: 12), AuthErrorBanner(message: _error!)],
                const SizedBox(height: 12),
                PasswordField(
                  controller: _current,
                  enabled: !_busy,
                  label: 'Current password',
                  validator: (v) => (v ?? '').isEmpty ? 'Enter your current password.' : null,
                ),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _next,
                  enabled: !_busy,
                  label: 'New password',
                  helperText: 'At least ${LocalAuthRepository.minPasswordLength} characters',
                  validator: (v) => (v ?? '').length < LocalAuthRepository.minPasswordLength
                      ? 'Use at least ${LocalAuthRepository.minPasswordLength} characters.'
                      : null,
                ),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _confirm,
                  enabled: !_busy,
                  label: 'Confirm new password',
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _busy ? null : _submit(),
                  validator: (v) => v == _next.text ? null : 'Passwords do not match.',
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Saving…' : 'Save')),
      ],
    );
  }
}

/// Admin-only dialog to reset the local Staff password (requires current Admin password).
Future<void> showResetStaffPasswordDialog(BuildContext context, AuthStore auth) {
  if (!auth.canResetStaffPassword) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (_) => _ResetStaffPasswordDialog(auth: auth),
  );
}

class _ResetStaffPasswordDialog extends StatefulWidget {
  final AuthStore auth;
  const _ResetStaffPasswordDialog({required this.auth});

  @override
  State<_ResetStaffPasswordDialog> createState() => _ResetStaffPasswordDialogState();
}

class _ResetStaffPasswordDialogState extends State<_ResetStaffPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _adminPassword = TextEditingController();
  final _newStaffPassword = TextEditingController();
  final _confirmStaffPassword = TextEditingController();
  String? _staffUser;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.auth.staffUsername().then((u) {
      if (mounted) setState(() => _staffUser = u);
    });
  }

  @override
  void dispose() {
    _adminPassword.dispose();
    _newStaffPassword.dispose();
    _confirmStaffPassword.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.auth.resetStaffPassword(
        currentAdminPassword: _adminPassword.text,
        newStaffPassword: _newStaffPassword.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Staff password reset.')));
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not reset Staff password.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reset Staff password'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _staffUser != null
                      ? 'Staff account: $_staffUser. Enter your current Admin password to set a new Staff password.'
                      : 'Enter your current Admin password to set a new Staff password.',
                  style: const TextStyle(color: EvacColors.muted, height: 1.35),
                ),
                if (_error != null) ...[const SizedBox(height: 12), AuthErrorBanner(message: _error!)],
                const SizedBox(height: 12),
                PasswordField(
                  controller: _adminPassword,
                  enabled: !_busy,
                  label: 'Current Admin password',
                  validator: (v) => (v ?? '').isEmpty ? 'Enter your current Admin password.' : null,
                ),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _newStaffPassword,
                  enabled: !_busy,
                  label: 'New Staff password',
                  helperText: 'At least ${LocalAuthRepository.minPasswordLength} characters',
                  validator: (v) => (v ?? '').length < LocalAuthRepository.minPasswordLength
                      ? 'Use at least ${LocalAuthRepository.minPasswordLength} characters.'
                      : null,
                ),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _confirmStaffPassword,
                  enabled: !_busy,
                  label: 'Confirm Staff password',
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _busy ? null : _submit(),
                  validator: (v) => v == _newStaffPassword.text ? null : 'Passwords do not match.',
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Resetting…' : 'Reset password')),
      ],
    );
  }
}
