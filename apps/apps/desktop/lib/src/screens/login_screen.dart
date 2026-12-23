import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../theme/app_theme.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _serverController = TextEditingController();
  final _userController = TextEditingController();
  final _passwordController = TextEditingController();
  final _userFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _loading = false;
  bool _obscurePassword = true;
  // Defaults to checked — matches this app's prior (unconditional) behavior
  // of always persisting the session, so existing users see no surprise
  // change unless they explicitly opt out.
  bool _remember = true;
  String? _error;

  @override
  void dispose() {
    _serverController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    _userFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      // The last attempt's error is no longer what is wrong.
      setState(() => _error = null);
      return;
    }
    final l10n = context.l10n;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .login(
            serverUrl: _serverController.text,
            username: _userController.text,
            password: _passwordController.text,
            remember: _remember,
          );
      // VULNERABLE regression: this used to go to '/arquivos', a route that
      // stopped existing once the Arquivos tab was removed in favor of
      // Sincronização — crashing with GoException("no routes for location:
      // /arquivos") on every manual login (the restore()-driven redirect in
      // router.dart was fixed separately and never shared this literal).
      if (mounted) context.go('/sincronizacao');
    } on LvApiException catch (e) {
      setState(
        () => _error = switch (e.statusCode) {
          403 => l10n.loginWrongCredentials,
          429 || >= 500 => friendlyErrorMessage(e),
          // Our login answers nothing else: another site is at this address.
          _ => l10n.loginNotThisServer,
        },
      );
    } catch (e) {
      setState(() => _error = l10n.loginCannotConnect);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final session = ref.watch(sessionProvider);
    final isRestoring = session.isRestoring;
    final problem = session.restoreProblem;
    // The saved session's server, so the form is ready for a manual login
    // when the server could not be reached.
    if (problem != null &&
        _serverController.text.isEmpty &&
        session.restoringServer != null) {
      _serverController.text = displayServer(session.restoringServer!);
    }

    return Scaffold(
      // Flat, like the rest of the app (docs/DESIGN.md: no shadows, no
      // gradients): the page background with a bordered card — the login
      // used to be the one screen in another visual system (brand gradient,
      // elevation-12 card, gradient logo).
      body: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        // A previously saved session is being validated (main() calls
        // SessionNotifier.restore() once at startup) — an opening screen
        // instead of the form so a valid saved session never flashes the
        // login screen before the router redirects away from it, and a
        // stale one only shows the form once we actually know it needs one.
        // It says what is happening: a bare spinner gave no sign the app
        // had opened at all when this took a while.
        child: isRestoring
            ? OpeningView(server: session.restoringServer)
            : Center(
                child: SingleChildScrollView(
                  // Tight enough for the form AND its warnings to fit the
                  // smallest window without scrolling (login_screen_test).
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 24,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Card(
                      elevation: 0,
                      color: colorScheme.surface,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: colorScheme.outlineVariant),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusLarge,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(40, 32, 40, 32),
                        child: Form(
                          key: _formKey,
                          child: AutofillGroup(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: Container(
                                    width: 56,
                                    height: 56,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: colorScheme.primaryContainer,
                                    ),
                                    child: Icon(
                                      Icons.folder_copy_rounded,
                                      size: 30,
                                      color: colorScheme.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Text(
                                  'File Browser Sync',
                                  textAlign: TextAlign.center,
                                  style: textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  context.l10n.loginSubtitle,
                                  textAlign: TextAlign.center,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                if (problem != null) ...[
                                  const SizedBox(height: 16),
                                  _RestoreProblem(
                                    message: problem,
                                    onRetry: () => ref
                                        .read(sessionProvider.notifier)
                                        .restore(),
                                  ),
                                ],
                                const SizedBox(height: 24),
                                TextFormField(
                                  controller: _serverController,
                                  decoration: InputDecoration(
                                    labelText: context.l10n.loginServer,
                                    hintText: context.l10n.loginServerHint,
                                    prefixIcon: const Icon(Icons.dns_outlined),
                                    helperText:
                                        isPlainHttpOverInternet(
                                          _serverController.text,
                                        )
                                        ? context.l10n.loginPlainHttpWarning
                                        : null,
                                    helperMaxLines: 3,
                                    helperStyle: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.url,
                                  textInputAction: TextInputAction.next,
                                  onFieldSubmitted: (_) =>
                                      _userFocus.requestFocus(),
                                  validator: (v) =>
                                      (v == null || v.trim().isEmpty)
                                      ? context.l10n.loginRequired
                                      : null,
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _userController,
                                  focusNode: _userFocus,
                                  decoration: InputDecoration(
                                    labelText: context.l10n.loginUser,
                                    prefixIcon: const Icon(
                                      Icons.person_outline,
                                    ),
                                  ),
                                  textInputAction: TextInputAction.next,
                                  autofillHints: const [AutofillHints.username],
                                  onFieldSubmitted: (_) =>
                                      _passwordFocus.requestFocus(),
                                  validator: (v) =>
                                      (v == null || v.trim().isEmpty)
                                      ? context.l10n.loginRequired
                                      : null,
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _passwordController,
                                  focusNode: _passwordFocus,
                                  decoration: InputDecoration(
                                    labelText: context.l10n.loginPassword,
                                    prefixIcon: const Icon(Icons.lock_outline),
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                      ),
                                      tooltip: _obscurePassword
                                          ? context.l10n.loginShowPassword
                                          : context.l10n.loginHidePassword,
                                      onPressed: () => setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      ),
                                    ),
                                  ),
                                  obscureText: _obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  autofillHints: const [AutofillHints.password],
                                  onFieldSubmitted: (_) => _submit(),
                                  validator: (v) => (v == null || v.isEmpty)
                                      ? context.l10n.loginRequired
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                // One focus stop and one spoken control
                                // ("Permanecer conectado, caixa de seleção,
                                // marcada") — the row used to be an InkWell
                                // AND a Checkbox, two stops for one choice.
                                CheckboxListTile(
                                  value: _remember,
                                  onChanged: (v) =>
                                      setState(() => _remember = v ?? true),
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTheme.radiusSmall,
                                    ),
                                  ),
                                  title: Text(
                                    context.l10n.loginRemember,
                                    style: textTheme.bodyMedium,
                                  ),
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 16),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.errorContainer,
                                      borderRadius: BorderRadius.circular(
                                        AppTheme.radiusLarge,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.error_outline,
                                          size: 18,
                                          color: colorScheme.onErrorContainer,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _error!,
                                            style: textTheme.bodySmall
                                                ?.copyWith(
                                                  color: colorScheme
                                                      .onErrorContainer,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 20),
                                FilledButton(
                                  onPressed: _loading ? null : _submit,
                                  child: _loading
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Text(context.l10n.loginSubmit),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// What the window shows while a saved session is being resumed: the app's
/// name, what it is doing and with which server — and, if the server takes
/// long, that it is the server being slow, not the app stuck.
class OpeningView extends StatefulWidget {
  const OpeningView({super.key, this.server});

  final String? server;

  /// When the "slow server" line appears.
  static const slowAfter = Duration(seconds: 8);

  @override
  State<OpeningView> createState() => _OpeningViewState();
}

class _OpeningViewState extends State<OpeningView> {
  Timer? _slowTimer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(OpeningView.slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return Center(
      child: Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colorScheme.primaryContainer,
              ),
              child: Icon(
                Icons.folder_copy_rounded,
                size: 30,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'File Browser Sync',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.loginOpeningSession,
              style: textTheme.titleMedium,
            ),
            if (widget.server != null) ...[
              const SizedBox(height: 4),
              Text(
                context.l10n.loginOpeningAt(displayServer(widget.server!)),
                style: muted,
              ),
            ],
            if (_slow) ...[
              const SizedBox(height: 16),
              Text(context.l10n.loginServerSlow, style: muted),
            ],
          ],
        ),
      ),
    );
  }
}

/// The saved session's server could not be reached: the session is still
/// saved, so retrying is the main way out — logging in again is not needed.
class _RestoreProblem extends StatelessWidget {
  const _RestoreProblem({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.cloud_off_outlined,
                  size: 18,
                  color: colorScheme.onErrorContainer,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onErrorContainer,
              ),
              child: Text(context.l10n.commonTryAgain),
            ),
          ),
        ],
      ),
    );
  }
}
