import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/panel_storage.dart';
import 'package:fl_clash/common/panel_subscriptions.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/providers/actions/panel_profile.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'panel.dart';

class PanelGate extends ConsumerStatefulWidget {
  const PanelGate({super.key, this.createClient, this.skipAutoSetup = false});
  final Xboard Function()? createClient;
  final bool skipAutoSetup;

  @override
  ConsumerState<PanelGate> createState() => _PanelGateState();
}

class _PanelGateState extends ConsumerState<PanelGate> {
  static const _interval = Duration(hours: 5);
  DateTime? _due;
  late final AppLifecycleListener _lifecycle;
  late final _api = widget.createClient?.call() ?? Xboard();
  late final PanelProfile _profile;
  Timer? _timer;
  bool _restoring = true;
  bool _busy = false;
  bool _refreshPending = false;
  bool _expired = false;
  bool _volatile = false;
  PanelAccount? _account;
  Object? _failure;

  @override
  void initState() {
    super.initState();
    _profile = PanelProfile(ProviderScope.containerOf(context, listen: false));
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_due case final time? when !DateTime.now().isBefore(time)) {
          _automatic();
        }
      },
    );
    _api.onExpired = () => unawaited(_logout(expired: true));
    ref.listenManual(initProvider, (_, ready) {
      if (ready && _due == null) {
        unawaited(_restore());
        _automatic();
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer?.cancel();
    _api.onExpired = null;
    _api.close();
    super.dispose();
  }

  void _automatic() {
    _timer?.cancel();
    _due = DateTime.now().add(_interval);
    _timer = Timer(_interval, _automatic);
    if (!_restoring && _api.session != null) unawaited(_sync());
    scheduleMicrotask(() {
      if (mounted) unawaited(ref.read(panelReleaseProvider.notifier).check());
    });
  }

  Future<void> _restore() async {
    try {
      _api.session = await PanelStorage.session();
      final preferred = panelDomain(await PanelStorage.host());
      if (preferred != null) {
        _api.selectHost(preferred);
      }
    } catch (_) {
      _volatile = true;
    }
    if (!mounted) return;
    try {
      if (_api.session != null) {
        final cached = ref.read(currentProfileProvider);
        if (!widget.skipAutoSetup && cached != null && isPanelProfile(cached)) {
          ref
              .read(managedSessionProvider.notifier)
              .bind(cached.id, _api.session!);
          setState(() {
            _account = PanelAccount.local(cached);
            _restoring = false;
          });
        }
        await _sync(skipSetup: widget.skipAutoSetup);
      } else if (!_volatile &&
          (ref.read(profilesProvider).isNotEmpty || system.isAndroid)) {
        await _profile.clear();
      }
    } catch (error) {
      _failure = error;
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _selectHost(String host) async {
    if (_busy || panelDomain(host) != host || host == _api.host) return;
    final session = _api.session;
    if (session != null) {
      final l = context.appLocalizations;
      final confirmed = await dialogs.showMessage(
        context: context,
        title: host,
        message: TextSpan(text: l.panelSwitchHost),
        confirmText: l.confirm,
      );
      if (!mounted || confirmed != true || _busy || session != _api.session) {
        return;
      }
    }
    _api.selectHost(host);
    setState(() {
      _failure = null;
      _busy = true;
    });
    try {
      await PanelStorage.saveHost(host);
    } catch (_) {
      _volatile = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && session != null && _api.session == session) await _logout();
  }

  Future<void> _authenticate(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _expired = false;
      _failure = null;
    });
    try {
      await action();
      if (!mounted) return;
      final session = _api.session;
      if (session == null) throw const PanelFailure();
      if (ref.read(profilesProvider).isNotEmpty) await _profile.clear();
      if (!mounted || _api.session != session) return;
      try {
        await PanelStorage.save(session);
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
    ref.read(managedSessionProvider.notifier).clear();
    unawaited(_api.logout());
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _account = null;
      _busy = true;
      _failure = null;
      _expired = expired;
    });
    try {
      await Future.wait([PanelStorage.clear(), _profile.clear()]);
    } catch (error) {
      _failure = error;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sync({
    bool skipSetup = false,
    bool switching = false,
    int? id,
  }) async {
    var session = _api.session;
    if (session == null) return;
    if (_busy) {
      if (!switching) _refreshPending = true;
      return;
    }
    _refreshPending = false;
    final selected = switching ? id : session.subId;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final values = await Future.wait([
        _api.get('info'),
        _api.get('getSubscribe'),
        _api.get('getStat').catchError((Object _) => []),
        if (selected != null)
          _api.get('sub-tokens')
        else
          _api.get('sub-tokens').catchError((Object _) => null),
      ], eagerError: true);
      if (!mounted || _api.session != session) return;
      final user = panelMap(values.first);
      final email = user['email'];
      if (email is! String || email.isEmpty || values[1] is! PanelData) {
        throw PanelRequestFailure(session.host, PanelIssue.response);
      }
      final tokens = panelMap(values[3]);
      final main = panelMap(values[1]);
      if (!main.containsKey('plan') ||
          main['plan'] != null &&
              selected == null &&
              (main['subscribe_url'] is! String ||
                  main['subscribe_url'] == '')) {
        throw PanelRequestFailure(session.host, PanelIssue.response);
      }
      if (selected != null && tokens['tokens'] is! List) {
        throw const PanelFailure();
      }
      final subscriptions = PanelSubscriptions(
        main,
        tokens,
        selected,
        endpoint: session.host,
      );
      if (switching && subscriptions.unavailable) throw const PanelFailure();
      final sub = subscriptions.subscription;
      if (switching) {
        await _profile.synchronize(_api, email, sub);
        if (!mounted || _api.session != session) return;
        final next = PanelSession(
          session.host,
          session.authorization,
          marker: session.marker,
          subId: selected,
        );
        _api.session = session = next;
        try {
          await PanelStorage.save(next);
        } catch (_) {
          _volatile = true;
        }
        if (!mounted || _api.session != next) return;
      }
      setState(
        () => _account = PanelAccount(
          user,
          sub,
          values[2] is List ? values[2] as List : [],
          subscriptions: subscriptions,
          overview: PanelOverview.load(_api, tokens),
        ),
      );
      if (skipSetup) {
        _failure = const PanelFailure();
        return;
      }
      if (!switching) await _profile.synchronize(_api, email, sub);
      if (mounted && _api.session == session) {
        ref
            .read(managedSessionProvider.notifier)
            .bind(panelProfileId(email, host: session.host), session);
      }
    } catch (error) {
      if (_api.session == session) _failure = error;
    } finally {
      if (mounted && _api.session == session) {
        setState(() => _busy = false);
        if (_refreshPending) await _sync();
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
        selectHost: _selectHost,
        selectSubscription: (id) => _sync(switching: true, id: id),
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
              PanelHostButton(
                host: _api.host,
                select: _busy ? null : _selectHost,
              ),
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
        key: ValueKey(_api.host),
        busy: _busy,
        api: _api,
        authenticate: _authenticate,
        selectHost: _selectHost,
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
    required this.api,
    required this.authenticate,
    this.selectHost,
    this.error,
  });
  final bool busy;
  final String? error;
  final Xboard api;
  final ValueChanged<String>? selectHost;
  final Future<void> Function(Future<void> Function()) authenticate;

  @override
  State<PanelLogin> createState() => _PanelLoginState();
}

class _PanelLoginState extends State<PanelLogin> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _invite = TextEditingController();
  PanelGuest? _guest;
  bool? _register;
  bool _sending = false;
  int _seconds = 0;
  Timer? _timer;
  String? _error;
  bool get _busy => widget.busy || _sending;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _timer?.cancel();
    _code.dispose();
    _invite.dispose();
    super.dispose();
  }

  void _submit() {
    if (_busy) return;
    final email = _email.text.trim();
    final l = context.appLocalizations;
    final missing = !RegExp(r'^\S+@\S+\.\S+$').hasMatch(email)
        ? l.panelEmail
        : _password.text.isEmpty
        ? l.password
        : null;
    setState(() => _error = missing == null ? null : l.emptyTip(missing));
    if (missing != null) return;
    final register = _register;
    if (register == null) {
      unawaited(
        widget.authenticate(() => widget.api.login(email, _password.text)),
      );
      return;
    }
    final guest = _guest;
    if (guest == null) return;
    final code = _code.text.trim();
    if (_password.text.length < 8) {
      setState(() => _error = l.panelPasswordLength);
    } else if ((!register || guest.emailRequired) &&
        !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = l.panelEmailCode);
    } else if (register &&
        guest.inviteRequired &&
        _invite.text.trim().isEmpty) {
      setState(() => _error = l.emptyTip(l.panelInviteCode));
    } else if (register) {
      unawaited(
        widget.authenticate(
          () => widget.api.register(
            guest,
            email,
            _password.text,
            code,
            _invite.text,
          ),
        ),
      );
    } else {
      unawaited(
        _run(() async {
          await widget.api.resetPassword(guest, email, _password.text, code);
          if (!mounted) return;
          _showLogin();
          dialogs.showBanner(l.done);
        }),
      );
    }
  }

  void _showLogin() {
    _password.clear();
    _code.clear();
    _invite.clear();
    setState(() {
      _error = null;
      _guest = null;
      _register = null;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) _error = panelError(context, error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _identity(bool register) {
    _password.clear();
    _register = register;
    unawaited(
      _run(() async {
        _guest = await widget.api.guestSettings();
      }),
    );
  }

  Future<void> _sendCode() => _run(() async {
    final email = _email.text.trim();
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(email)) {
      throw PanelFailure(context.appLocalizations.panelEmail);
    }
    await widget.api.sendCode(_guest!, email);
    if (!mounted) return;
    _seconds = 60;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _seconds--);
      if (_seconds == 0) timer.cancel();
    });
  });

  List<Widget> _actions() {
    final l = context.appLocalizations;
    final register = _register;
    final title = switch (register) {
      null => l.panelLogin,
      true => l.panelRegister,
      false => l.panelRecover,
    };
    final guest = _guest;
    return [
      if (guest != null && (register == false || guest.emailRequired)) ...[
        Text(l.panelEmailCode),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                enableIMEPersonalizedLearning: false,
                autocorrect: false,
              ),
            ),
            TextButton(
              onPressed: _busy || _seconds > 0 || guest.needsChallenge
                  ? null
                  : _sendCode,
              child: Text(_seconds > 0 ? '${_seconds}s' : l.panelSendCode),
            ),
          ],
        ),
      ],
      if (register == true) ...[
        Text(l.panelInviteCode),
        TextField(
          controller: _invite,
          autocorrect: false,
          enableIMEPersonalizedLearning: false,
        ),
      ],
      if (guest?.needsChallenge == true) Text(l.panelChallenge),
      if (_error ?? widget.error case final error?)
        Text(error, style: TextStyle(color: context.colorScheme.error)),
      if (register != null && guest == null)
        FilledButton(
          onPressed: _busy ? null : () => _identity(register),
          child: Text(_busy ? l.loading : l.retry),
        )
      else
        FilledButton(
          onPressed: _busy || (register == true && guest!.needsChallenge)
              ? null
              : _submit,
          child: Text(_busy ? l.loading : title),
        ),
      if (register == null) ...[
        if (!system.isLinux)
          TextButton.icon(
            icon: const GlyphIcon(AppGlyphs.key),
            label: Text(l.panelKeyLogin),
            onPressed: _busy
                ? null
                : () {
                    setState(() => _error = null);
                    unawaited(
                      widget.authenticate(
                        () => widget.api.passkey(email: _email.text),
                      ),
                    );
                  },
          ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: _busy ? null : () => _identity(true),
              child: Text(l.panelRegister),
            ),
            TextButton(
              onPressed: _busy ? null : () => _identity(false),
              child: Text(l.panelForgot),
            ),
          ],
        ),
      ] else
        TextButton(onPressed: _busy ? null : _showLogin, child: Text(l.back)),
    ];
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
                      switch (_register) {
                        null => l.panelWelcome,
                        true => l.panelRegister,
                        false => l.panelRecover,
                      },
                      style: AppTextStyle.largeTitle.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    if (_register == null) Text(l.panelHint),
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
                    Text(_register == false ? l.panelNew : l.password),
                    SecretTextFormField(
                      controller: _password,
                      decoration: InputDecoration(hintText: l.password),
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    ..._actions(),
                    Text(
                      l.panelSecurity,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colors.onSurfaceVariant),
                    ),
                    if (_register == null)
                      PanelHostButton(
                        host: widget.api.host,
                        select: _busy ? null : widget.selectHost,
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
