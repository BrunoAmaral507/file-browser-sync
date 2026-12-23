import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../session/session_provider.dart';

import '../l10n/l10n.dart';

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
  bool _loading = false;
  bool _showPassword = false;
  String? _error;

  @override
  void dispose() {
    _serverController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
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
          );
      TextInput.finishAutofillContext();
      if (mounted) context.go('/arquivos');
    } on LvApiException catch (e) {
      setState(
        () => _error = switch (e.statusCode) {
          401 || 403 => context.l10n.loginBadCredentials,
          429 || >= 500 => friendlyErrorMessage(e),
          // Our login answers nothing else: another site is at this address.
          _ => context.l10n.loginNotThisServer,
        },
      );
    } catch (e) {
      setState(() => _error = context.l10n.loginCannotConnect);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final Widget body;
    if (session.isRestoring) {
      body = _OpeningView(server: session.restoringServer);
    } else if (session.restoreProblem case final problem?) {
      body = _ReopenFailed(
        message: problem,
        onRetry: () => ref.read(sessionProvider.notifier).restore(),
        onOtherAccount: () =>
            ref.read(sessionProvider.notifier).forgetSavedSession(),
      );
    } else {
      body = _form(context, colorScheme);
    }
    return Scaffold(body: SafeArea(child: body));
  }

  Widget _form(BuildContext context, ColorScheme colorScheme) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AutofillGroup(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _BrandMark(),
                  const SizedBox(height: 16),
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
                  const SizedBox(height: 32),
                  TextFormField(
                    controller: _serverController,
                    decoration: InputDecoration(
                      labelText: context.l10n.loginServerLabel,
                      hintText: 'https://nuvem.minhacasa.com',
                      helperText:
                          isPlainHttpOverInternet(_serverController.text)
                          ? context.l10n.loginPlainHttpWarning
                          : null,
                      helperMaxLines: 3,
                      helperStyle: TextStyle(color: colorScheme.error),
                    ),
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.url],
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? context.l10n.loginServerRequired
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _userController,
                    decoration: InputDecoration(
                      labelText: context.l10n.loginUserLabel,
                    ),
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.username],
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? context.l10n.loginUserRequired
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passwordController,
                    decoration: InputDecoration(
                      labelText: context.l10n.loginPasswordLabel,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _showPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        tooltip: _showPassword
                            ? context.l10n.loginHidePassword
                            : context.l10n.loginShowPassword,
                        onPressed: () =>
                            setState(() => _showPassword = !_showPassword),
                      ),
                    ),
                    obscureText: !_showPassword,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) => (v == null || v.isEmpty)
                        ? context.l10n.loginPasswordRequired
                        : null,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      onPressed: _loading ? null : _submit,
                      child: _loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(context.l10n.loginSubmit),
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

/// The product mark — the same one the desktop's login and opening use
/// (and the launcher icon).
class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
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
    );
  }
}

/// While the saved session reopens — the desktop's OpeningView, same words.
class _OpeningView extends StatefulWidget {
  const _OpeningView({this.server});

  final String? server;

  @override
  State<_OpeningView> createState() => _OpeningViewState();
}

class _OpeningViewState extends State<_OpeningView> {
  Timer? _slowTimer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(const Duration(seconds: 8), () {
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
            const _BrandMark(),
            const SizedBox(height: 20),
            Text(
              'File Browser Sync',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 28),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 16),
            Text(context.l10n.loginOpening, style: textTheme.titleMedium),
            if (widget.server != null) ...[
              const SizedBox(height: 4),
              Text(
                context.l10n.loginOpeningAt(displayServer(widget.server!)),
                style: muted,
              ),
            ],
            if (_slow) ...[
              const SizedBox(height: 16),
              Text(context.l10n.loginSlowServer, style: muted),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReopenFailed extends StatelessWidget {
  const _ReopenFailed({
    required this.message,
    required this.onRetry,
    required this.onOtherAccount,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOtherAccount;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off,
                size: 40,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.loginReopenHint,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: onRetry,
                  child: Text(context.l10n.commonRetry),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: onOtherAccount,
                child: Text(context.l10n.loginOtherAccount),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
