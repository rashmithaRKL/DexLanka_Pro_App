import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/api.dart';
import '../../core/components.dart';
import '../home/workspace.dart';
import '../pos/till_page.dart';
import '../pos/till_store.dart';
import '../../core/language.dart';
import '../../core/device.dart';

class ConnectedApp extends StatefulWidget {
  const ConnectedApp({super.key, this.createClient});
  final ErpApi Function()? createClient;
  @override
  State<ConnectedApp> createState() => _ConnectedAppState();
}

class _ConnectedAppState extends State<ConnectedApp> {
  late ErpApi api = newClient();
  Json? user;
  String? notice;
  bool changing = false;
  ThemeMode appearance = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    unawaited(loadLanguage());
  }

  ErpApi newClient() {
    final client = widget.createClient?.call() ?? ErpApi();
    client.onExpired = () {
      if (mounted && identical(client, api)) {
        clearUnlock(client);
        reset('Session ended. Sign in again.');
      }
    };
    return client;
  }

  Future<void> clearUnlock(ErpApi client) async {
    try {
      await DeviceUnlock(client).forget();
    } catch (_) {
      // The server session still expires independently of the device.
    }
  }

  void reset([String? message]) {
    api.close();
    setState(() {
      api = newClient();
      user = null;
      changing = false;
      notice = message;
    });
  }

  Future<void> signOut([String? message]) async {
    final current = api;
    setState(() => changing = true);
    try {
      await current.logout();
    } on ErpError {
      message ??=
          'Signed out on this device. Server sign-out could not be confirmed.';
    }
    await clearUnlock(current);
    if (mounted && identical(current, api)) reset(message);
  }

  Future<void> enter(Json me) async {
    String? issue;
    if (me['kind'] != 'TENANT') {
      issue = 'Use a workspace account. Platform operators sign in on the web.';
    } else if (me['mustChangePassword'] == true ||
        me['mfaSetupRequired'] == true ||
        me['mfaPending'] == true) {
      issue =
          'Finish password or two-step verification setup at ${api.server.host}, then sign in again.';
    } else if (me['tenant'] is! Json ||
        me['company'] is! Json ||
        me['id'] == null ||
        me['role'] == null) {
      issue = 'The ERP did not return a complete workspace profile.';
    }
    if (issue != null) return signOut(issue);
    setState(() {
      user = me;
      changing = false;
    });
  }

  void setLanguage(String value) {
    setState(() => language = value);
    unawaited(saveLanguage(value));
  }

  Future<void> loadLanguage() async {
    final saved = await savedLanguage();
    if (mounted && languages.containsKey(saved) && saved != language) {
      setState(() => language = saved!);
    }
  }

  Future<void> changeScope(String scope, String id) async {
    final current = api;
    setState(() => changing = true);
    try {
      await clearUnlock(current);
      final me = await current.switchTo(scope, id);
      if (mounted && identical(current, api)) await enter(me);
    } on ErpError catch (e) {
      // A lost response might mean the switch succeeded. Never retain the prior company's UI.
      if (mounted && identical(current, api)) {
        await signOut(
          'Could not confirm the new $scope. Sign in again. ${e.message}',
        );
      }
    }
  }

  @override
  void dispose() {
    api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    // Discard the entire route stack, including order details, on a session change.
    key: ValueKey((changing ? null : user ?? api, language)),
    locale: Locale(language),
    supportedLocales: [for (final code in languages.keys) Locale(code)],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    title: 'DexLanka Pro',
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(DexColors.light),
    themeMode: appearance,
    darkTheme: buildAppTheme(DexColors.dark),
    home: changing
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : user == null
        ? _SignIn(
            api: api,
            enter: enter,
            notice: notice,
            cancel: signOut,
            setLanguage: setLanguage,
          )
        : Workspace(
            api: api,
            user: user!,
            signOut: signOut,
            changeScope: changeScope,
            appearance: appearance,
            setAppearance: (mode) => setState(() => appearance = mode),
            setLanguage: setLanguage,
          ),
  );
}

class _SignIn extends StatefulWidget {
  const _SignIn({
    required this.api,
    required this.enter,
    required this.notice,
    required this.cancel,
    required this.setLanguage,
  });
  final ErpApi api;
  final Future<void> Function(Json) enter;
  final VoidCallback cancel;
  final ValueChanged<String> setLanguage;
  final String? notice;
  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  final email = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  final next = TextEditingController();
  final again = TextEditingController();
  final keys = CommandKeys();

  /// The administrator gave this person a temporary password.
  bool renew = false;
  bool busy = false, mfa = false, obscure = true, authenticated = false;
  late String? error = widget.notice;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    code.dispose();
    next.dispose();
    again.dispose();
    super.dispose();
  }

  late final unlock = DeviceUnlock(widget.api);
  late final available = unlock.enabled();

  /// People with an offline code for the till on this device.
  late final sellers = TillStore.offlinePeople(widget.api);
  Future<void> resume() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final me = await unlock.unlock();
      if (mounted) await widget.enter(me);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not unlock your session. Use your ERP password.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> savePassword() async {
    final problem = password.text.isEmpty
        ? 'Enter your temporary password.'
        : next.text.length < 16
        ? 'Use at least 16 characters.'
        : next.text != again.text
        ? 'The two new passwords are different.'
        : null;
    setState(() {
      error = problem;
      busy = problem == null;
    });
    if (problem != null) return;
    try {
      final body = {'current': password.text, 'next': next.text};
      await widget.api.changePassword(
        password.text,
        next.text,
        keys.forBody('password', body),
      );
      final me = await widget.api.identity();
      if (mounted) await widget.enter(me);
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (renew) return savePassword();
    if (!authenticated &&
        (mfa
            ? code.text.trim().isEmpty
            : (email.text.trim().isEmpty || password.text.isEmpty))) {
      setState(
        () => error = mfa
            ? 'Enter your verification code.'
            : 'Enter your email and password.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!authenticated) {
        if (mfa) {
          await widget.api.verify(code.text);
          if (!mounted) return;
          code.clear();
        } else {
          final reply = await widget.api.login(email.text, password.text);
          if (!mounted) return;
          // The phone's password manager reads the fields now, so before clearing.
          TextInput.finishAutofillContext();
          password.clear();
          if (await available) {
            try {
              await unlock.forget();
            } catch (_) {}
            if (!mounted) return;
          }
          if (reply['mfaRequired'] == true) {
            setState(() => mfa = true);
            return;
          }
        }
        authenticated = true;
      }
      final me = await widget.api.identity();
      if (!mounted) return;
      if (me['kind'] == 'TENANT' && me['mustChangePassword'] == true) {
        return setState(() => renew = true);
      }
      await widget.enter(me);
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff263878), Color(0xff101b32), Color(0xff0a1222)],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: DexColors.light.accent,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Txt(
                              'D',
                              size: 26,
                              weight: bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Txt(
                                'DexLanka Pro',
                                size: 25,
                                weight: semi,
                                color: Colors.white,
                                tracking: -0.035,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 36),
                      DexCard(
                        padding: const EdgeInsets.all(22),
                        radius: 24,
                        child: AutofillGroup(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Txt(
                                renew
                                    ? 'Choose a new password'
                                    : authenticated
                                    ? 'Open workspace'
                                    : mfa
                                    ? 'Two-step verification'
                                    : 'Sign in',
                                size: 24,
                                weight: bold,
                                tracking: -0.035,
                              ),
                              const SizedBox(height: 7),
                              Txt(
                                renew
                                    ? 'Your password is temporary. Use at least 16 characters.'
                                    : authenticated
                                    ? 'Checking your account and permissions.'
                                    : mfa
                                    ? 'Enter an authenticator code or a recovery code.'
                                    : 'Use your ERP workspace account.',
                                color: c.text2,
                                height: 1.45,
                              ),
                              const SizedBox(height: 24),
                              if (renew)
                                for (final (label, input) in [
                                  ('Temporary password', password),
                                  ('New password', next),
                                  ('New password again', again),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: TextField(
                                      controller: input,
                                      enabled: !busy,
                                      obscureText: true,
                                      enableSuggestions: false,
                                      autocorrect: false,
                                      autofillHints: [
                                        input == password
                                            ? AutofillHints.password
                                            : AutofillHints.newPassword,
                                      ],
                                      decoration: field(
                                        label,
                                        Icons.lock_outline,
                                      ),
                                    ),
                                  )
                              else if (!authenticated && !mfa) ...[
                                TextField(
                                  controller: email,
                                  enabled: !busy,
                                  autofillHints: const [AutofillHints.username],
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  autocorrect: false,
                                  decoration: field(
                                    'Email',
                                    Icons.mail_outline,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                TextField(
                                  controller: password,
                                  enabled: !busy,
                                  obscureText: obscure,
                                  enableSuggestions: false,
                                  autocorrect: false,
                                  autofillHints: const [AutofillHints.password],
                                  onSubmitted: (_) => submit(),
                                  decoration:
                                      field(
                                        'Password',
                                        Icons.lock_outline,
                                      ).copyWith(
                                        suffixIcon: IconButton(
                                          tooltip: obscure
                                              ? 'Show password'
                                              : 'Hide password',
                                          icon: Icon(
                                            obscure
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                          ),
                                          onPressed: () => setState(
                                            () => obscure = !obscure,
                                          ),
                                        ),
                                      ),
                                ),
                              ] else if (!authenticated)
                                TextField(
                                  controller: code,
                                  enabled: !busy,
                                  autofocus: true,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  autofillHints: const [
                                    AutofillHints.oneTimeCode,
                                  ],
                                  onSubmitted: (_) => submit(),
                                  decoration: field(
                                    'Verification code',
                                    Icons.shield_outlined,
                                  ),
                                ),
                              if (error != null) ...[
                                const SizedBox(height: 14),
                                Semantics(
                                  liveRegion: true,
                                  child: Txt(
                                    error!,
                                    color: c.dangerInk,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 22),
                              FilledButton(
                                onPressed: busy ? null : submit,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: busy
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Words(
                                        renew
                                            ? 'Save password'
                                            : authenticated
                                            ? 'Retry'
                                            : mfa
                                            ? 'Verify'
                                            : 'Continue',
                                      ),
                              ),
                              if (!mfa && !authenticated)
                                FutureBuilder<bool>(
                                  future: available,
                                  builder: (_, state) => state.data == true
                                      ? TextButton.icon(
                                          onPressed: busy ? null : resume,
                                          icon: const Icon(Icons.fingerprint),
                                          label: const Words(
                                            'Unlock with biometrics',
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              if (!mfa && !authenticated)
                                FutureBuilder<List<Json>>(
                                  future: sellers,
                                  builder: (context, state) =>
                                      state.data?.isNotEmpty ?? false
                                      ? TextButton.icon(
                                          onPressed: busy
                                              ? null
                                              : () async {
                                                  setState(() => busy = true);
                                                  await openOffline(
                                                    context,
                                                    widget.api,
                                                    state.data!,
                                                  );
                                                  if (mounted) {
                                                    setState(
                                                      () => busy = false,
                                                    );
                                                  }
                                                },
                                          icon: const Icon(
                                            Icons.point_of_sale_outlined,
                                          ),
                                          label: const Words('Sell offline'),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              if (mfa || authenticated)
                                TextButton(
                                  onPressed: busy ? null : widget.cancel,
                                  child: const Words('Use another account'),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Txt(
                        widget.api.server.authority,
                        align: TextAlign.center,
                        color: const Color(0xffb7c5e8),
                        size: 13,
                      ),
                      if (!busy && !mfa && !authenticated)
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            for (final entry in languages.entries)
                              TextButton(
                                onPressed: () => widget.setLanguage(entry.key),
                                // A language keeps its own name in every language.
                                child: Text(
                                  entry.value,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: entry.key == language
                                        ? bold
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration field(String label, IconData icon) => InputDecoration(
    labelText: tr(label),
    prefixIcon: Icon(icon, size: 20),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );
}
