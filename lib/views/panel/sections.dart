part of 'panel.dart';

class _Section extends StatefulWidget {
  const _Section({
    super.key,
    required this.page,
    required this.id,
    required this.panel,
    required this.go,
  });
  final _Page page;
  final String? id;
  final UserPanel panel;
  final _Go go;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  Xboard get api => widget.panel.api;
  PanelAccount get account => widget.panel.account;
  AppLocalizations get l => context.appLocalizations;
  late Future<List<dynamic>> _result = _load();
  bool _busy = false;
  Timer? _paymentCheck;
  String _filter = '';
  int _days = 90;
  void selectDays(int days) => setState(() => _days = days);

  @override
  void dispose() {
    _paymentCheck?.cancel();
    super.dispose();
  }

  Future<List<dynamic>> _load() async {
    Future<dynamic> optional(String path) =>
        api.get(path).catchError((Object _) => null);
    final id = widget.id ?? '';
    final requests = switch (widget.page) {
      _Page.plans => [api.get('plan/fetch'), optional('gift-card/history')],
      _Page.orders => [api.get('order/fetch')],
      _Page.order => [
        api.get('order/detail', {'trade_no': id}),
        optional('order/getPaymentMethod'),
      ],
      _Page.traffic => [
        api.get('stat/traffic-history', {'days': '90'}).catchError((Object e) {
          if (e is PanelExpired) throw e;
          return api.get('stat/getTrafficLog');
        }),
      ],
      _Page.cards => [api.get('reset-cards')],
      _Page.docs => [
        api.get('knowledge/fetch', {'language': 'zh-CN'}),
      ],
      _Page.article => [
        api.get('knowledge/fetch', {'id': id}),
      ],
      _Page.tickets => [api.get('ticket/fetch')],
      _Page.ticket => [
        api.get('ticket/fetch', {'id': id}),
      ],
      _Page.invite => [api.get('invite/fetch'), optional('invite/details')],
      _Page.profile => [
        optional('getActiveSession'),
        optional('passkey/list'),
        optional('sub-tokens'),
        optional('cyber-report'),
        optional('wallpaper'),
      ],
      _Page.studio => [api.get('rule-studio')],
      _ => <Future<dynamic>>[],
    };
    return Future.wait(requests);
  }

  void reload() {
    if (!mounted) return;
    final result = _load();
    setState(() {
      _result = result;
    });
  }

  Future<void> run(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(
          panelError(context, error),
          level: BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget button(
    String label,
    Future<void> Function() action, {
    bool primary = false,
  }) {
    final tap = _busy ? null : () => run(action);
    return primary
        ? FilledButton(onPressed: tap, child: Text(label))
        : TextButton(onPressed: tap, child: Text(label));
  }

  Future<bool> confirm(String text) async =>
      await dialogs.showMessage(
            context: context,
            title: l.confirm,
            message: TextSpan(text: text),
          ) ==
          true &&
      mounted;

  Future<void> change(
    String path,
    PanelData body, {
    bool refresh = false,
    String method = 'POST',
  }) async {
    await api.request(
      path,
      body: method == 'POST' ? body : null,
      method: method,
    );
    if (!mounted) return;
    dialogs.showBanner(l.done);
    if (refresh) await widget.panel.refresh();
    reload();
  }

  Future<List<String>?> form(
    String title,
    List<String> labels, {
    bool secret = false,
    int? requiredCount,
    List<String>? initial,
  }) => showFormSheet<List<String>>(
    context: context,
    builder: (_) => _Fields(
      title: title,
      labels: labels,
      secret: secret,
      requiredCount: requiredCount ?? labels.length,
      initial: initial,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: _result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(
          child: SizedBox(width: 160, child: LinearProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        return Center(
          child: _Box(
            panelError(context, snapshot.error),
            actions: [TextButton(onPressed: reload, child: Text(l.retry))],
          ),
        );
      }
      final data = snapshot.requireData;
      if (widget.page == _Page.studio) {
        return _Studio(data: panelMap(data.first), panel: widget.panel);
      }
      if (widget.page == _Page.plans) {
        return _Plans(
          plans: panelRows(data.first),
          current:
              account.user['plan_id'] ??
              panelMap(account.subscription['plan'])['id'],
          periods: periods,
          busy: _busy,
          purchase: (plan, period) => run(() => purchase(plan, period)),
          gifts: gifts(data.last),
        );
      }
      final items = switch (widget.page) {
        _Page.orders => orders(panelRows(data.first)),
        _Page.order => order(panelMap(data.first), panelRows(data.last)),
        _Page.traffic => traffic(panelRows(data.first)),
        _Page.cards => cards(panelMap(data.first)),
        _Page.docs => docs(data.first),
        _Page.article => article(panelMap(data.first)),
        _Page.tickets => tickets(panelRows(data.first)),
        _Page.ticket => ticket(panelMap(data.first)),
        _Page.invite => invite(data),
        _Page.profile => personal(data),
        _ => <Widget>[],
      };
      return Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (widget.page == _Page.docs)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: InputDecoration(hintText: l.search),
                onChanged: (value) =>
                    setState(() => _filter = value.trim().toLowerCase()),
              ),
            ),
          Expanded(
            child: items.isEmpty
                ? Center(child: Text(l.noData))
                : PrismListView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      16,
                      16,
                      16 + context.bottomInset,
                    ),
                    itemCount: items.length,
                    gap: 12,
                    itemBuilder: (_, index) => items[index],
                  ),
          ),
        ],
      );
    },
  );

  List<Widget> docs(dynamic data) {
    final groups = data is PanelData ? data : <String, dynamic>{'': data};
    return [
      for (final group in groups.entries)
        for (final doc in panelRows(group.value))
          if ('${group.key} ${doc['title']}'.toLowerCase().contains(_filter))
            _Box(
              '${doc['title']}',
              detail: '${group.key}   ${_date(doc['updated_at'])}',
              actions: [
                button(
                  l.view,
                  () async => widget.go(_Page.article, '${doc['id']}'),
                ),
              ],
            ),
    ];
  }

  List<Widget> article(PanelData doc) {
    final body = _plain(doc['body'] ?? doc['content']);
    return [
      _Box(
        '${doc['title'] ?? l.panelDocs}',
        content: SelectableText(body),
        actions: [
          for (final url in RegExp(
            r'''https://[^\s<>"')]+''',
          ).allMatches(body).map((m) => m[0]!).toSet())
            button(Uri.tryParse(url)?.host ?? l.link, () => _open(url)),
        ],
      ),
    ];
  }
}

class _Fields extends StatefulWidget {
  const _Fields({
    required this.title,
    required this.labels,
    required this.secret,
    required this.requiredCount,
    this.initial,
  });
  final String title;
  final List<String> labels;
  final bool secret;
  final int requiredCount;
  final List<String>? initial;
  @override
  State<_Fields> createState() => _FieldsState();
}

class _FieldsState extends State<_Fields> {
  late final _values = List<String>.generate(
    widget.labels.length,
    (i) => widget.initial?[i] ?? '',
  );
  String? _error;
  void _save() {
    for (var i = 0; i < widget.requiredCount; i++) {
      if (_values[i].trim().isEmpty) {
        setState(
          () => _error = context.appLocalizations.emptyTip(widget.labels[i]),
        );
        return;
      }
    }
    Navigator.of(context).pop(_values);
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.title,
    error: _error,
    onSave: _save,
    children: [
      generateSection(
        items: [
          for (final (i, label) in widget.labels.indexed)
            FormRow(
              title: label,
              trailing: widget.secret
                  ? FormRowSecretTextField(onChanged: (v) => _values[i] = v)
                  : FormRowTextField(
                      initialValue: _values[i],
                      autofocus: i == 0,
                      autocorrect: false,
                      enableIMEPersonalizedLearning: false,
                      onChanged: (v) => _values[i] = v.trim(),
                    ),
            ),
        ],
      ),
    ],
  );
}
