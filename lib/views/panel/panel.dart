import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/panel_subscriptions.dart';
import 'package:fl_clash/common/panel_traffic.dart';
import 'package:fl_clash/common/release_version.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form_page.dart';
import 'package:fl_clash/features/form/form_row.dart';
import 'package:fl_clash/features/route_map/route_map_card.dart';
import 'package:fl_clash/features/route_map/session.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/models/models.dart'
    show Group, Profile, Proxy, ProxyExt, TrafficShowExt;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/general.dart' show startupItems;
import 'package:fl_clash/views/config/network.dart'
    show SystemProxyItem, TUNItem;
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/views/dashboard/edit.dart';
import 'package:fl_clash/views/dashboard/flow.dart';
import 'package:fl_clash/views/dashboard/grid.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/status_settings.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/views/theme.dart';
import 'package:fl_clash/widgets/active_polling.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, TextInputAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

part 'dashboard.dart';
part 'layout.dart';
part 'overview.dart';
part 'servers.dart';
part 'sections.dart';
part 'docs.dart';
part 'article.dart';
part 'billing.dart';
part 'traffic.dart';
part 'plans.dart';
part 'profile.dart';
part 'studio.dart';
part 'chat.dart';
part 'chat_composer.dart';
part 'chat_effort.dart';
part 'chat_message.dart';
part 'navigation.dart';
part 'proxy_status.dart';

enum _Page {
  dashboard,
  servers,
  proxies,
  settings,
  about,
  studio,
  plans,
  orders,
  traffic,
  docs,
  tickets,
  profile,
  assistant,
  cards,
  ticket,
  order,
  article,
  invite;

  (String, Glyph) item(AppLocalizations l) => switch (this) {
    dashboard => (l.dashboard, AppGlyphs.dashboard),
    servers => (l.panelServers, AppGlyphs.radar),
    proxies => (l.proxies, AppGlyphs.proxies),
    settings => (l.settings, AppGlyphs.settings),
    about => (l.about, AppGlyphs.info),
    studio => (l.panelStudio, AppGlyphs.split),
    plans => (l.panelPlans, AppGlyphs.resourceBox),
    orders || order => (l.panelOrders, AppGlyphs.profiles),
    traffic => (l.panelTraffic, AppGlyphs.dataUsage),
    docs || article => (l.panelDocs, AppGlyphs.rules),
    tickets || ticket => (l.panelTickets, AppGlyphs.compose),
    profile => (l.panelProfile, AppGlyphs.account),
    assistant => (l.panelAssistant, AppGlyphs.sparkle),
    cards => (l.panelCards, AppGlyphs.reset),
    invite => (l.panelInvite, AppGlyphs.link),
  };
}

class PanelAccount {
  const PanelAccount(
    this.user,
    this.subscription,
    this.stats, {
    this.overview,
    this.subscriptions,
  }) : localProfile = null;
  const PanelAccount.local(Profile profile)
    : localProfile = profile,
      user = const {},
      subscription = const {},
      stats = const [],
      overview = null,
      subscriptions = null;
  final Profile? localProfile;
  final PanelSubscriptions? subscriptions;
  final Future<PanelOverview>? overview;
  final PanelData user;
  final PanelData subscription;
  final List<dynamic> stats;
  String get email => user['email'] as String? ?? '';
  String? get link {
    try {
      return panelSubscription(
        '${subscription['subscribe_url']}',
        endpoint: subscriptions?.endpoint,
      ).toString();
    } on PanelFailure {
      return null;
    }
  }
}

String panelError(BuildContext context, Object? error) => switch (error) {
  PanelRequestFailure() =>
    '${error.host} · ${_requestError(context.appLocalizations, error)}',
  PanelVerificationRequired() => context.appLocalizations.panelChallenge,
  PanelPasskeyFailure(:final cancelled) =>
    cancelled
        ? context.appLocalizations.cancel
        : context.appLocalizations.panelKeyError,
  PanelFailure(:final message?) => message,
  _ => context.appLocalizations.networkConnectionError,
};

String _requestError(AppLocalizations l, PanelRequestFailure error) =>
    switch (error.issue) {
      PanelIssue.timeout => l.networkTimeoutError,
      PanelIssue.lookup => l.networkHostLookupError,
      PanelIssue.tls => l.networkTlsError,
      PanelIssue.connection => l.networkConnectionError,
      PanelIssue.response => l.panelInvalidResponse,
      PanelIssue.session => l.panelMissingSession,
      PanelIssue.http => switch (error.status) {
        401 || 403 => l.networkAccessDeniedError(error.status!),
        429 => l.networkRateLimitedError,
        final int code when code >= 500 => l.networkServerError(code),
        final int code => l.networkBadResponseError(code),
        null => l.panelInvalidResponse,
      },
    };

String _bytes(Object? value) {
  final size = panelNumber(value).traffic;
  return '${size.value} ${size.unit}';
}

String _date(Object? time) {
  final seconds = panelNumber(time).toInt();
  if (seconds <= 0) return time?.toString() ?? '—';
  return DateTime.fromMillisecondsSinceEpoch(
    seconds * 1000,
  ).toString().substring(0, 10);
}

bool _on(Object? value) => value == true || value == 1 || value == '1';

String _plain(Object? raw) => (raw ?? '')
    .toString()
    .replaceAll(
      RegExp(r'<(?:br|/p|/li|/div)\b[^>]*>', caseSensitive: false),
      '\n',
    )
    .replaceAll(RegExp('<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .trim();

Future<void> _open(String value) async {
  final uri = Uri.parse(value);
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw const PanelFailure();
  }
}

class PanelThemeButton extends ConsumerWidget {
  const PanelThemeButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final mode = ref.watch(themeSettingProvider.select((s) => s.themeMode));
    return PopupAnchor(
      targetBuilder: (open) => IconButton(
        tooltip: l.themeMode,
        icon: const GlyphIcon(AppGlyphs.sun),
        onPressed: open,
      ),
      popupBuilder: (_) => PopupMenu(
        items: [
          for (final (value, label) in [
            (ThemeMode.system, l.auto),
            (ThemeMode.light, l.light),
            (ThemeMode.dark, l.dark),
          ])
            PopupMenuItem(
              label: label,
              checked: mode == value,
              onPressed: () => ref
                  .read(themeSettingProvider.notifier)
                  .update((state) => state.copyWith(themeMode: value)),
            ),
        ],
      ),
    );
  }
}

class UserPanel extends ConsumerStatefulWidget {
  const UserPanel({
    super.key,
    required this.api,
    required this.account,
    required this.busy,
    this.error,
    required this.refresh,
    required this.logout,
    this.selectHost,
    this.selectSubscription,
  });
  final Xboard api;
  final PanelAccount account;
  final bool busy;
  final String? error;
  final Future<void> Function() refresh;
  final Future<void> Function() logout;
  final ValueChanged<String>? selectHost;
  final ValueChanged<int?>? selectSubscription;

  @override
  ConsumerState<UserPanel> createState() => _PanelState();
}

class _PanelState extends ConsumerState<UserPanel> {
  final _messages = <_ChatMessage>[];
  final _chatKey = GlobalKey<_ChatState>();
  _Page _page = _Page.dashboard;
  bool? _editingWide;
  void _finishEdit() => setState(() => _editingWide = null);
  String? _id;
  final _history = <(_Page, String?)>[];
  int _revision = 0;
  AppLocalizations get l => context.appLocalizations;

  void _go(_Page page, [String? id]) {
    if (page == _page && id == _id) return;
    if (_tabs.contains(page)) {
      _history.clear();
    } else {
      _history.add((_page, _id));
    }
    _show(page, id);
  }

  void _show(_Page page, String? id) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editingWide = null;
      _page = page;
      _id = id;
    });
    ref
        .read(currentPageLabelProvider.notifier)
        .toPage(
          page == _Page.proxies ? PageLabel.proxies : PageLabel.dashboard,
        );
  }

  void _back() {
    final (page, id) = _history.isEmpty
        ? (_Page.dashboard, null)
        : _history.removeLast();
    _show(page, id);
  }

  Widget _sidebar() {
    final canExpand = canExpandSidebar(ref.watch(viewModeProvider));
    final expanded = ref.watch(
      appSettingProvider.select((s) => s.sidebarExpanded),
    );
    final selected = [
      _page,
      for (final item in _history.reversed) item.$1,
    ].firstWhere(_desktopPages.contains, orElse: () => _Page.dashboard);
    final chrome = context.colorScheme.chromeSurface;
    final opacity = ref.watch(windowBlurProvider);
    return Surface(
      color: opacity == null ? chrome : chrome.withValues(alpha: opacity),
      shape: BorderDirectional(end: Divider.createBorderSide(context)),
      child: NavigationSidebar(
        destinations: [
          for (final page in _desktopPages)
            SidebarDestination(glyph: page.item(l).$2, label: page.item(l).$1),
        ],
        selectedIndex: _desktopPages.indexOf(selected),
        expanded: canExpand && expanded,
        windowControls: ViewScope.windowControlsOf(context),
        onToggle: canExpand
            ? () => ref
                  .read(appSettingProvider.notifier)
                  .update(
                    (state) =>
                        state.copyWith(sidebarExpanded: !state.sidebarExpanded),
                  )
            : null,
        onSelected: (index) {
          _history.clear();
          _show(_desktopPages[index], null);
        },
      ),
    );
  }

  Widget _header(bool mobile, bool wide) {
    final detail = _history.isNotEmpty || mobile && !_tabs.contains(_page);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: SizedBox(
        height: math.max(44, MediaQuery.textScalerOf(context).scale(26)),
        child: NavigationToolbar(
          leading: detail
              ? IconButton(
                  tooltip: l.back,
                  icon: const GlyphIcon(AppGlyphs.arrowBack),
                  onPressed: _back,
                )
              : _editingWide != null
              ? TextButton(
                  onPressed: () => _Layout.reset(ref, wide),
                  child: Text(l.reset),
                )
              : null,
          middle: Text(
            _page.item(l).$1,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.title3.of(context, emphasized: true),
          ),
          trailing: _editingWide != null
              ? IconButton.filled(
                  tooltip: l.done,
                  icon: const GlyphIcon(AppGlyphs.check, fill: 1),
                  onPressed: _finishEdit,
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_page == _Page.dashboard)
                      IconButton(
                        tooltip: l.edit,
                        icon: const GlyphIcon(AppGlyphs.edit),
                        onPressed: () => setState(() => _editingWide = wide),
                      ),
                    if (_page == _Page.assistant)
                      IconButton(
                        tooltip: l.delete,
                        icon: const GlyphIcon(AppGlyphs.delete),
                        onPressed: () => _chatKey.currentState?.clear(),
                      ),
                    if (_page != _Page.assistant &&
                        _page != _Page.settings &&
                        _page != _Page.about)
                      IconButton(
                        tooltip: l.update,
                        icon: const GlyphIcon(AppGlyphs.refresh),
                        onPressed: widget.busy
                            ? null
                            : () {
                                setState(() => _revision++);
                                unawaited(
                                  ref
                                      .read(panelReleaseProvider.notifier)
                                      .check(refresh: true),
                                );
                                unawaited(widget.refresh());
                              },
                      ),
                    if (!mobile) const PanelThemeButton(),
                    if (!mobile && widget.account.localProfile == null)
                      IconButton(
                        tooltip: widget.account.email,
                        icon: const GlyphIcon(AppGlyphs.account),
                        onPressed: () => _go(_Page.profile),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _body(bool wide) => switch (_page) {
    _Page.dashboard => _Dashboard(
      host: widget.api.host,
      wide: wide,
      editing: _editingWide != null,
      onDone: _finishEdit,
      account: widget.account,
      go: _go,
      select: widget.busy ? null : widget.selectSubscription,
    ),
    _Page.settings => _Settings(panel: widget, go: _go),
    _Page.about => const _PanelAbout(),
    _Page.servers => _Servers(api: widget.api, go: _go, revision: _revision),
    _Page.proxies =>
      ref.watch(currentProfileProvider.select((p) => p != null))
          ? _PanelProxies(api: widget.api, overview: widget.account.overview)
          : Center(
              child: _Box(
                l.panelNodes,
                detail: widget.busy ? l.loading : l.noData,
                actions: [
                  TextButton(
                    onPressed: () => _go(_Page.plans),
                    child: Text(l.panelPlans),
                  ),
                ],
              ),
            ),
    _Page.assistant => _Chat(
      key: _chatKey,
      panel: widget,
      messages: _messages,
      viewRules: () => _go(_Page.studio),
    ),
    _ => _Section(
      key: ValueKey((_page, _id, _revision)),
      page: _page,
      id: _id,
      panel: widget,
      go: _go,
    ),
  };

  @override
  Widget build(BuildContext context) {
    ref.listen(currentPageLabelProvider, (_, next) {
      if (next == PageLabel.proxies && _page != _Page.proxies) {
        _go(_Page.proxies);
      }
    });
    final mobile = system.isAndroid || ViewScope.isMobileOf(context);
    final dock = mobile && _tabs.contains(_page);
    final colors = context.colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (_editingWide != null) {
          _finishEdit();
        } else if (_page != _Page.dashboard) {
          _back();
        } else {
          unawaited(ref.read(systemActionProvider.notifier).handleClose());
        }
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!mobile) _sidebar(),
          Expanded(
            child: Surface(
              color: SurfaceLevel.page.colorOf(colors),
              child: _PanelViewport(
                dock: dock ? _PanelDock(page: _page, go: _go) : null,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final wide = _wide(context, box);
                    if (_editingWide != wide) _editingWide = null;
                    return Column(
                      children: [
                        if (_page == _Page.assistant)
                          TonalButtonTheme(
                            glass: LiquidGlassScope.of(context),
                            child: _header(mobile, wide),
                          )
                        else if (!mobile || _page != _Page.proxies)
                          _header(mobile, wide),
                        if (widget.busy) const LinearProgressIndicator(),
                        if (widget.error case final error?)
                          TextButton(
                            onPressed: widget.busy ? null : widget.refresh,
                            child: Text(
                              '$error  ${l.retry}',
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                        Expanded(
                          child: Stack(
                            children: [
                              if (widget.account.overview case final overview?)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: FutureBuilder<PanelOverview>(
                                      future: overview,
                                      builder: (context, snapshot) {
                                        final url = snapshot.data?.wallpaper;
                                        if (url == null) {
                                          return const SizedBox.shrink();
                                        }
                                        return Image.network(
                                          url.toString(),
                                          fit: BoxFit.cover,
                                          cacheWidth: mobile ? 800 : 1600,
                                          opacity: const AlwaysStoppedAnimation(
                                            0.16,
                                          ),
                                          errorBuilder: (_, _, _) =>
                                              const SizedBox.shrink(),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              Positioned.fill(
                                child: _RouteMonitor(
                                  wide: wide,
                                  child: _body(wide),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

typedef _Go = void Function(_Page page, [String? id]);

class _Box extends StatelessWidget {
  const _Box(this.title, {this.detail, this.actions = const [], this.content});
  final String title;
  final String? detail;
  final List<Widget> actions;
  final Widget? content;

  @override
  Widget build(BuildContext context) => Card(
    inert: true,
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Text(title, style: AppTextStyle.headline.of(context)),
        if (detail != null && detail!.isNotEmpty)
          Text(
            detail!,
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ?content,
        if (actions.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 6, children: actions),
      ],
    ),
  );
}
