import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form_page.dart';
import 'package:fl_clash/features/form/form_row.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

part 'dashboard.dart';
part 'overview.dart';
part 'sections.dart';
part 'billing.dart';
part 'profile.dart';
part 'studio.dart';
part 'chat.dart';

enum _Page {
  dashboard,
  servers,
  proxies,
  clients,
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
    proxies => (l.panelNodes, AppGlyphs.proxies),
    clients => (l.panelClients, AppGlyphs.cloudDownload),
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
  const PanelAccount(this.user, this.subscription, this.stats, {this.overview});
  final Future<PanelOverview>? overview;
  final PanelData user;
  final PanelData subscription;
  final List<dynamic> stats;
  String get email => user['email'] as String;
  String? get link {
    try {
      return panelSubscription('${subscription['subscribe_url']}').toString();
    } on PanelFailure {
      return null;
    }
  }
}

String panelError(BuildContext context, Object? error) => switch (error) {
  PanelRequestFailure() =>
    '${error.host} · ${_requestError(context.appLocalizations, error)}',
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
  });
  final Xboard api;
  final PanelAccount account;
  final bool busy;
  final String? error;
  final Future<void> Function() refresh;
  final Future<void> Function() logout;

  @override
  ConsumerState<UserPanel> createState() => _PanelState();
}

class _PanelState extends ConsumerState<UserPanel> {
  final _messages = <PanelData>[];
  _Page _page = _Page.dashboard;
  String? _id;
  bool _menu = false;
  bool _collapsed = false;
  int _revision = 0;
  AppLocalizations get l => context.appLocalizations;

  void _go(_Page page, [String? id]) {
    setState(() {
      _page = page;
      _id = id;
      _menu = false;
    });
    ref
        .read(currentPageLabelProvider.notifier)
        .toPage(
          page == _Page.proxies ? PageLabel.proxies : PageLabel.dashboard,
        );
  }

  void _back() => _go(switch (_page) {
    _Page.ticket => _Page.tickets,
    _Page.order => _Page.orders,
    _Page.article => _Page.docs,
    _Page.invite => _Page.profile,
    _ => _Page.dashboard,
  });

  Widget _sidebar() {
    final colors = context.colorScheme;
    final groups = {
      l.panelOverview: [
        _Page.dashboard,
        _Page.servers,
        _Page.proxies,
        _Page.clients,
        _Page.studio,
      ],
      l.panelBilling: [_Page.plans, _Page.orders, _Page.traffic],
      l.panelSupport: [
        _Page.docs,
        _Page.tickets,
        _Page.profile,
        _Page.assistant,
      ],
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 3,
        children: [
          for (final group in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 8, 6),
              child: Text(
                group.key,
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            for (final page in group.value) _destination(page),
          ],
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: widget.logout,
            icon: const GlyphIcon(AppGlyphs.power),
            label: Text(l.panelLogout),
          ),
        ],
      ),
    );
  }

  Widget _destination(_Page page) {
    final (title, icon) = page.item(l);
    final selected = page == _page;
    final index = page == _Page.orders
        ? 0
        : page == _Page.tickets
        ? 1
        : -1;
    final stats = widget.account.stats;
    final count = index >= 0 && stats.length > index
        ? panelNumber(stats[index])
        : 0;
    return Semantics(
      selected: selected,
      child: Card(
        isSelected: selected,
        fill: selected ? null : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onPressed: () => _go(page),
        child: Row(
          spacing: 10,
          children: [
            GlyphIcon(icon, size: 20, fill: selected ? 1 : 0),
            Expanded(
              child: Text(
                title,
                style: AppTextStyle.subheadline.of(
                  context,
                  emphasized: selected,
                ),
              ),
            ),
            if (count > 0) Text('$count'),
          ],
        ),
      ),
    );
  }

  Widget _header(bool mobile) {
    final detail = _id != null || _page == _Page.cards || _page == _Page.invite;
    final controls = windowControlsOverPage(
      isMacOS: system.isMacOS,
      version: ref.watch(versionProvider),
      isMobileView: mobile,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(controls.width + 10, 6, 10, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: detail ? l.dashboard : l.sidebar,
            icon: GlyphIcon(
              detail
                  ? AppGlyphs.arrowBack
                  : _menu && mobile
                  ? AppGlyphs.close
                  : AppGlyphs.appsList,
            ),
            onPressed: detail
                ? _back
                : () => setState(() {
                    if (mobile) {
                      _menu = !_menu;
                    } else {
                      _collapsed = !_collapsed;
                    }
                  }),
          ),
          if (!mobile)
            SizedBox(
              width: 190,
              child: Text(
                l.panelBrand,
                style: AppTextStyle.headline.of(context),
              ),
            ),
          Expanded(
            child: Text(
              _page.item(l).$1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.title3.of(context, emphasized: true),
            ),
          ),
          IconButton(
            tooltip: l.update,
            icon: const GlyphIcon(AppGlyphs.refresh),
            onPressed: widget.busy
                ? null
                : () {
                    if (_page != _Page.assistant) setState(() => _revision++);
                    unawaited(widget.refresh());
                  },
          ),
          const PanelThemeButton(),
          IconButton(
            tooltip: widget.account.email,
            icon: const GlyphIcon(AppGlyphs.account),
            onPressed: () => _go(_Page.profile),
          ),
        ],
      ),
    );
  }

  Widget _body() => switch (_page) {
    _Page.dashboard => _Dashboard(account: widget.account, go: _go),
    _Page.proxies =>
      ref.watch(currentProfileProvider.select((p) => p != null))
          ? const ProxiesView()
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
    _Page.assistant => _Chat(api: widget.api, messages: _messages),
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
    final mobile = ViewScope.isMobileOf(context);
    final visible = mobile && _menu;
    final colors = context.colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (visible) {
          setState(() => _menu = false);
        } else if (_page != _Page.dashboard) {
          _back();
        } else {
          unawaited(ref.read(systemActionProvider.notifier).handleClose());
        }
      },
      child: Surface(
        color: SurfaceLevel.page.colorOf(colors),
        child: SafeArea(
          child: Column(
            children: [
              _header(mobile),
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
                              if (url == null) return const SizedBox.shrink();
                              return Image.network(
                                url.toString(),
                                fit: BoxFit.cover,
                                cacheWidth: 1600,
                                opacity: const AlwaysStoppedAnimation(0.16),
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              );
                            },
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        if (!mobile && !_collapsed)
                          SizedBox(width: 228, child: _sidebar()),
                        Expanded(child: _body()),
                      ],
                    ),
                    if (visible) ...[
                      Positioned.fill(
                        child: ModalBarrier(
                          color: colors.modalScrim,
                          onDismiss: () => setState(() => _menu = false),
                        ),
                      ),
                      SizedBox(
                        width: 265,
                        height: double.infinity,
                        child: ColoredBox(
                          color: SurfaceLevel.page.colorOf(colors),
                          child: _sidebar(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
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
