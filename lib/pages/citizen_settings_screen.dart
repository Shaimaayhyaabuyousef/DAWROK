import '../services/password_service.dart';
import 'password_form_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'action_dialogs.dart';

import '../services/citizen_preferences.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
Color get _primary => ac(Color(0xFF2196F3));
Color get _softBlue => bg(Color(0xFF64B9FA));
Color get _ink => fg(Color(0xFF182235));
Color get _muted => fg(Color(0xFF71849F));

/// Shared settings for citizens, facilities and employees.
/// The original class name is retained for existing citizen navigation.
class CitizenSettingsScreen extends StatefulWidget {
  const CitizenSettingsScreen({super.key});

  @override
  State<CitizenSettingsScreen> createState() => _CitizenSettingsScreenState();
}

class _CitizenSettingsScreenState extends State<CitizenSettingsScreen> {
  bool _busy = false;
  bool _confirmingLogout = false;

  @override
  void initState() {
    super.initState();
    CitizenPreferences.instance.load().catchError((Object error) {
      debugPrint('Settings initialization failed: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Could not load saved settings. Check local browser storage.')),
      ));
    });
  }

  void _info() => Navigator.pushNamed(context, 'who_we_are');

  void _report() => Navigator.pushNamed(context, 'report');

  void _changePassword() => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => PasswordFormScreen(
            title: 'Change password',
            askCurrent: true,
            save: (current, next) => PasswordService.change(current: current ?? '', next: next),
            done: (c) => Navigator.of(c).pop(),
          ),
        ),
      );

  Future<void> _logout() async {
    if (_busy || _confirmingLogout) return;
    _confirmingLogout = true;
    final confirmed = await confirmAction(
      context,
      title: 'Log out?',
      message: 'You will need to sign in again to use your account.',
      confirmLabel: 'Log out',
      icon: Icons.logout_rounded,
      destructive: true,
    );
    _confirmingLogout = false;
    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);
    setState(() => _busy = true);
    try {
      await FirebaseAuth.instance.signOut();
      if (!mounted) return;
      navigator.pushNamedAndRemoveUntil('login', (_) => false);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Could not log out. Please try again.'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  BoxDecoration _panelStyle(bool dark) => BoxDecoration(
        color: dark ? bg(Color(0xFF1C2A3E)) : bg(Colors.white),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark ? bd(Color(0xFF34445A)) : bd(Color(0xFFEDF4F8))),
        boxShadow: [BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.09 : 0.028),
          offset: const Offset(0, 3),
          blurRadius: 13,
        )],
      );

  Widget _smallIcon(IconData icon, bool dark) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: dark ? bg(Color(0xFF21495B)) : bg(Color(0xFFF0F9FF)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: dark ? bd(Color(0xFF1D6478)) : bd(Color(0xFFDDF2FE)),
          ),
        ),
        child: Icon(icon, color: _primary, size: 22),
      );

  Widget _toggleRow({
    required bool dark,
    required String title,
    required String subtitle,
    required IconData icon,
    required ValueNotifier<bool> state,
    required Future<void> Function(bool value) onChanged,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: ValueListenableBuilder<bool>(
        valueListenable: state,
        builder: (context, value, _) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
          children: [
            _smallIcon(icon, dark),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(tr(title), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16,
                      color: dark ? fg(Colors.white) : _ink)),
                  const SizedBox(height: 2),
                  Text(tr(subtitle), maxLines: 2,
                    style: TextStyle(fontSize: 11.5,
                      color: dark ? fg(Colors.white60) : _muted)),
                ],
              ),
            ),
            Switch.adaptive(
              value: value,
              activeColor: _primary,
              onChanged: _busy ? null : (v) async {
                try {
                  await onChanged(v);
                } catch (error) {
                  debugPrint('Preference $title could not be persisted: $error');
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(
                        tr('Unable to save setting. Enable browser storage and restart Flutter.')
                      )),
                    );
                  }
                }
              },
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _actionRow({
    required bool dark,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    bool destructive = false,
  }) => InkWell(
        onTap: _busy ? null : onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 65,
          child: Row(
            children: [
              _smallIcon(icon, dark),
              const SizedBox(width: 14),
              Expanded(child: Text(tr(title), style: TextStyle(
                color: destructive ? fg(Color(0xFFF04438))
                    : (dark ? ac(Colors.white) : _ink),
                fontSize: 16,
              ))),
              if (_busy && destructive)
                SizedBox(width: 19, height: 19,
                  child: CircularProgressIndicator(strokeWidth: 2,
                    color: _primary)),
            ],
          ),
        ),
      );

  Widget _appearanceRow() => ValueListenableBuilder<String>(
        valueListenable: AppTheme.mode,
        builder: (context, mode, _) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                _smallIcon(Icons.contrast_rounded, false),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Appearance'), style: TextStyle(
                        fontSize: 16, color: _ink)),
                      const SizedBox(height: 2),
                      Text(tr('Light, dark or as your phone'), maxLines: 2,
                        style: TextStyle(fontSize: 11.5, color: _muted)),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: bg(const Color(0xFFF1F6FB)),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(children: [
                  for (final o in const [
                    ('system', 'System', Icons.phone_iphone_rounded),
                    ('light', 'Light theme', Icons.light_mode_outlined),
                    ('dark', 'Dark theme', Icons.dark_mode_outlined),
                  ])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: mode == o.$1,
                        child: InkWell(
                          key: ValueKey('appearance-${o.$1}'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => AppTheme.set(o.$1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            height: 40,
                            decoration: BoxDecoration(
                              color: mode == o.$1 ? _primary : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(o.$3, size: 17, color: mode == o.$1
                                    ? Colors.white : _muted),
                                const SizedBox(width: 6),
                                Flexible(child: Text(tr(o.$2),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13,
                                    fontWeight: mode == o.$1
                                        ? FontWeight.w600 : FontWeight.w400,
                                    color: mode == o.$1 ? Colors.white : _ink))),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ],
          ),
        ),
      );

  bool get _signedIn {
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  Widget _divider(bool dark) => Divider(
        height: 1,
        color: dark ? bd(Color(0xFF34445A)) : bd(Color(0xFFEDF1F5)),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: CitizenPreferences.instance.darkMode,
      builder: (context, _, __) {
        // The whole app now follows Settings > Appearance (AppTheme), so this
        // screen draws its light design and lets the theme map it.
        const dark = false;
        final pageC = dark ? ac(Color(0xFF101B2A)) : ac(Colors.white);
        final inkC = dark ? ac(Colors.white) : _ink;
        return PopScope(
          canPop: !_busy,
          child: Scaffold(
          backgroundColor: pageC,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: ListView(
                  padding: const EdgeInsetsDirectional.fromSTEB(24, 9, 24, 33),
                  children: [
                    SizedBox(
                      height: 48,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(tr('Settings'), style: TextStyle(
                            fontSize: 21,
                            color: dark ? fg(Color(0xFF90D5FF)) : _softBlue,
                          )),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: IconButton(
                              tooltip: tr('Back to Profile'),
                              icon: Icon(Icons.arrow_back_ios_new,
                                color: inkC, size: 24),
                              onPressed: _busy ? null
                                : () => Navigator.maybePop(context),
                            ),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: IconButton(
                              tooltip: tr('About Dawrok'),
                              icon: Icon(Icons.info_outline, color: inkC, size: 24),
                              onPressed: _info,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 41),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          color: dark ? bg(Color(0xFF24465C)) : bg(Color(0xFFE3F4FF)),
                          borderRadius: BorderRadius.circular(21),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle, color: _primary, size: 8),
                            SizedBox(width: 8),
                            Text(tr('Dawrok Queue System'), style: TextStyle(
                              color: fg(Color(0xFF0088D1)), fontSize: 12)),
                          ]),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Text(tr('Preferences'), style: TextStyle(
                      fontSize: 25, fontWeight: FontWeight.w500, color: inkC)),
                    const SizedBox(height: 5),
                    Text(tr('Customize your workflow and display options'),
                      style: TextStyle(fontSize: 13,
                        color: dark ? fg(Colors.white60) : _muted)),
                    const SizedBox(height: 52),
                    Container(
                      decoration: _panelStyle(dark),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      child: Column(children: [
                        _appearanceRow(),
                        _divider(dark),
                        _toggleRow(
                          dark: dark, title: tr('Save Image'),
                          subtitle: tr('Preference for future media saving'),
                          icon: Icons.image_outlined,
                          state: CitizenPreferences.instance.saveImages,
                          onChanged: CitizenPreferences.instance.setSaveImages,
                        ),
                        _divider(dark),
                        _toggleRow(
                          dark: dark, title: tr('Work with SMS'),
                          subtitle: tr('Turn alerts by message to your mobile'),
                          icon: Icons.sms_outlined,
                          state: CitizenPreferences.instance.smsAlerts,
                          onChanged: CitizenPreferences.instance.setSmsAlerts,
                        ),
                      ]),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      decoration: _panelStyle(dark),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                      child: Column(children: [
                        _actionRow(dark: dark, icon: Icons.language_rounded,
                          title: '${tr('Language')} · ${AppLanguage.isArabic ? 'العربية' : 'English'}',
                          onTap: () => AppLanguage.set(AppLanguage.isArabic ? 'en' : 'ar')),
                        _divider(dark),
                        if (_signedIn && PasswordService.signedInWithPassword) ...[
                          _actionRow(dark: dark, icon: Icons.lock_outline_rounded,
                            title: tr('Change password'), onTap: _changePassword),
                          _divider(dark),
                        ],
                        _actionRow(dark: dark, icon: Icons.chat_bubble_outline,
                          title: tr('Report'), onTap: _report),
                        _divider(dark),
                        _actionRow(dark: dark, icon: Icons.info_outline,
                          title: tr('Who are we?'), onTap: _info),
                        _divider(dark),
                        _actionRow(dark: dark, icon: Icons.logout_rounded,
                          title: tr('Log out'), onTap: _logout, destructive: true),
                      ]),
                    ),
                    const SizedBox(height: 28),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                      decoration: _panelStyle(dark),
                      child: Row(children: [
                        Icon(Icons.circle, size: 12,
                          color: fg(Color(0xFF0EC18C))),
                        const SizedBox(width: 11),
                        Expanded(child: Text(tr(!_signedIn
                            ? 'Not signed in' : 'Account session active'),
                          style: TextStyle(fontSize: 12, color: inkC))),
                        Text(tr('DAWROK'), style: TextStyle(
                          fontSize: 12,
                          color: dark ? fg(Colors.white60) : fg(Color(0xFF93A7C2)))),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}
