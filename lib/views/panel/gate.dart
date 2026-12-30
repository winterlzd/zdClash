import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/providers/actions/panel_profile.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import 'panel.dart';

class PanelGate extends ConsumerStatefulWidget {
  const PanelGate({super.key, this.createClient, this.skipAutoSetup = false});
  final Xboard Function()? createClient;
  final bool skipAutoSetup;

  @override
  ConsumerState<PanelGate> createState() => _PanelGateState();
}

class _PanelGateState extends ConsumerState<PanelGate> {
  static const _key = 'zd.panel.session';
  static const _vault = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  late final _api = widget.createClient?.call() ?? Xboard();
  late final PanelProfile _profile;
  Timer? _timer;
  bool _restoring = true;
  bool _busy = false;
  bool _expired = false;
  bool _volatile = false;
  PanelAccount? _account;
  Object? _failure;

  @override
  void initState() {
    super.initState();
    _profile = PanelProfile(ProviderScope.containerOf(context, listen: false));
    _api.onExpired = () => unawaited(_logout(expired: true));
    ref.listenManual(initProvider, (_, ready) {
      if (ready) unawaited(_restore());
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _api.onExpired = null;
    _api.close();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      _api.session = PanelSession.decode(await _vault.read(key: _key));
    } catch (_) {
      _volatile = true;
    }
    if (!mounted) return;
    try {
      if (_api.session != null) {
        await _sync(skipSetup: widget.skipAutoSetup);
      } else if (ref.read(profilesProvider).isNotEmpty || system.isAndroid) {
        await _profile.clear();
      }
    } catch (error) {
      _failure = error;
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _login(String email, String password) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _expired = false;
      _failure = null;
    });
    try {
      final session = await _api.login(email, password);
      try {
        await _vault.write(key: _key, value: session.encode());
        _volatile = false;
      } catch (_) {
        _volatile = true;
      }
    } catch (error) {
      _failure = error;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _api.session != null) await _sync();
  }

  Future<void> _logout({bool expired = false}) async {
    if (!mounted || (!expired && _api.session == null)) return;
    _timer?.cancel();
    unawaited(_api.logout());
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _account = null;
      _busy = true;
      _failure = null;
      _expired = expired;
    });
    try {
      await Future.wait([_vault.delete(key: _key), _profile.clear()]);
    } catch (error) {
      _failure = error;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sync({bool skipSetup = false}) async {
    final session = _api.session;
    if (_busy || session == null) return;
    _timer?.cancel();
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final values = await Future.wait([
        _api.get('info'),
        _api.get('getSubscribe'),
        _api.get('getStat').catchError((Object _) => []),
      ], eagerError: true);
      if (!mounted || _api.session != session) return;
      final user = panelMap(values.first);
      final email = user['email'];
      if (email is! String || email.isEmpty || values[1] is! PanelData) {
        throw PanelRequestFailure(session.host, PanelIssue.response);
      }
      final account = PanelAccount(
        user,
        panelMap(values[1]),
        values[2] is List ? values[2] as List : [],
        overview: PanelOverview.load(_api),
      );
      setState(() => _account = account);
      if (skipSetup) {
        _failure = const PanelFailure();
        return;
      }
      await _profile.synchronize(_api, email, account.subscription);
    } catch (error) {
      if (_api.session == session) _failure = error;
    } finally {
      if (mounted && _api.session == session) {
        setState(() => _busy = false);
        if (!skipSetup) _timer = Timer(const Duration(minutes: 20), _sync);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    if (_restoring) {
      return Scaffold(
        title: l.panelBrand,
        isLoading: true,
        body: const SizedBox(),
      );
    }
    if (_account case final account?) {
      return UserPanel(
        api: _api,
        account: account,
        busy: _busy,
        error: _failure != null
            ? l.panelRefreshError
            : _volatile
            ? l.panelVault
            : null,
        refresh: _sync,
        logout: _logout,
      );
    }
    if (_api.session != null) {
      return Scaffold(
        title: l.panelBrand,
        isLoading: _busy,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_failure != null) ...[
                Text(panelError(context, _failure)),
                FilledButton(onPressed: _sync, child: Text(l.retry)),
              ],
              TextButton(onPressed: _logout, child: Text(l.panelLogout)),
            ],
          ),
        ),
      );
    }
    return PopGuard(
      onPop: (_) async {
        await ref.read(systemActionProvider.notifier).handleClose();
        return false;
      },
      child: PanelLogin(
        busy: _busy,
        submit: _login,
        error: _expired
            ? l.panelSession
            : _failure == null
            ? null
            : panelError(context, _failure),
      ),
    );
  }
}

class PanelLogin extends StatefulWidget {
  const PanelLogin({
    super.key,
    required this.busy,
    required this.submit,
    this.error,
  });
  final bool busy;
  final String? error;
  final Future<void> Function(String, String) submit;

  @override
  State<PanelLogin> createState() => _PanelLoginState();
}

class _PanelLoginState extends State<PanelLogin> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.busy) return;
    final email = _email.text.trim();
    final l = context.appLocalizations;
    final missing = !RegExp(r'^\S+@\S+\.\S+$').hasMatch(email)
        ? l.panelEmail
        : _password.text.isEmpty
        ? l.password
        : null;
    setState(() => _error = missing == null ? null : l.emptyTip(missing));
    if (missing == null) unawaited(widget.submit(email, _password.text));
  }

  Future<void> _identity(String page) async {
    try {
      if (await launchUrl(
        Uri.https(panelHosts.first, '/').replace(fragment: '/$page'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _error = context.appLocalizations.networkConnectionError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    return Scaffold(
      title: l.panelBrand,
      actions: const [PanelThemeButton()],
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 72),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 452),
              child: Card(
                inert: true,
                padding: const EdgeInsets.all(26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 14,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        GlyphIcon(AppGlyphs.lock, color: colors.primary),
                        Text(
                          l.panelSecure,
                          style: AppTextStyle.subheadline
                              .of(context, emphasized: true)
                              .copyWith(color: colors.primary),
                        ),
                      ],
                    ),
                    Text(
                      l.panelWelcome,
                      style: AppTextStyle.largeTitle.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    Text(l.panelHint),
                    Text(l.panelEmail),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      enableIMEPersonalizedLearning: false,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'name@example.com',
                      ),
                    ),
                    Text(l.password),
                    SecretTextFormField(
                      controller: _password,
                      decoration: InputDecoration(hintText: l.password),
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    if (_error ?? widget.error case final error?)
                      Text(error, style: TextStyle(color: colors.error)),
                    FilledButton(
                      onPressed: widget.busy ? null : _submit,
                      child: Text(widget.busy ? l.loading : l.panelLogin),
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => _identity('register'),
                          child: Text(l.panelRegister),
                        ),
                        TextButton(
                          onPressed: () => _identity('forget'),
                          child: Text(l.panelForgot),
                        ),
                      ],
                    ),
                    Text(
                      l.panelSecurity,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colors.onSurfaceVariant),
                    ),
                    Text(
                      panelHosts.first,
                      textAlign: TextAlign.center,
                      style: AppTextStyle.caption1.of(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
