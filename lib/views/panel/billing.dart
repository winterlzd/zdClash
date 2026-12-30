part of 'panel.dart';

String _money(Object? amount) =>
    '¥${(panelNumber(amount) / 100).toStringAsFixed(2)}';

extension _Billing on _SectionState {
  Map<String, String> get periods => {
    for (final entry in {
      'month': 1,
      'quarter': 3,
      'half_year': 6,
      'year': 12,
      'two_year': 24,
      'three_year': 36,
    }.entries)
      '${entry.key}_price': '${l.usageMonth} × ${entry.value}',
    'onetime_price': l.panelOnce,
    'reset_price': l.reset,
  };

  List<Widget> plans(List<dynamic> data) => [
    _Box(
      l.panelGift,
      detail: '${l.panelBalance}   ${_money(account.user['balance'])}',
      actions: [
        button(l.panelGift, () async {
          final fields = await form(l.panelGift, [l.token]);
          if (fields != null) {
            await change('gift-card/redeem', {
              'code': fields.first,
            }, refresh: true);
          }
        }),
      ],
    ),
    for (final plan in panelRows(data.first))
      _Box(
        '${plan['name']}',
        detail: [
          '${plan['transfer_enable'] ?? 0} GB',
          if (plan['speed_limit'] != null) '${plan['speed_limit']} Mbps',
          if (plan['device_limit'] != null)
            '${l.meshDevices} × ${plan['device_limit']}',
          _plain(plan['content']),
        ].join('   '),
        actions: [
          for (final period in periods.entries)
            if (plan[period.key] != null)
              button(
                '${period.value}   ${_money(plan[period.key])}',
                () => purchase(plan, period),
                primary: true,
              ),
        ],
      ),
    for (final gift in panelRows(data.last))
      _Box('${gift['name'] ?? l.panelGift}', detail: _date(gift['created_at'])),
  ];

  Future<void> purchase(PanelData plan, MapEntry<String, String> period) async {
    final title = '${plan['name']} · ${period.value}';
    final fields = await form('$title   ${_money(plan[period.key])}', [
      l.panelCoupon,
    ], requiredCount: 0);
    if (fields == null || !mounted) return;
    final params = {'plan_id': plan['id'], 'period': period.key};
    final code = fields.first;
    var amount = panelNumber(plan[period.key]);
    if (code.isNotEmpty) {
      final response = await api.request(
        'coupon/check',
        body: {...params, 'code': code},
      );
      final coupon = panelMap(response['data']);
      final value = panelNumber(coupon['value']);
      amount = math.max(0, switch (coupon['type']) {
        1 => amount - value,
        2 => (amount * (1 - value / 100)).round(),
        _ => throw const PanelFailure(),
      });
    }
    if (!mounted || !await confirm('$title\n${_money(amount)}')) return;
    final result = await api.request(
      'order/save',
      body: {...params, if (code.isNotEmpty) 'coupon_code': code},
    );
    if (mounted) widget.go(_Page.order, '${result['data']}');
  }

  String orderState(Object? value) => switch (value) {
    0 => l.panelPending,
    1 => l.panelProcessing,
    2 => l.panelCancelled,
    3 => l.done,
    4 => l.panelDiscounted,
    _ => l.unknown,
  };

  String description(PanelData o) => [
    o['trade_no'],
    periods[o['period']],
    _date(o['created_at']),
    orderState(o['status']),
    _money(o['total_amount']),
  ].whereType<String>().join('   ·   ');

  List<Widget> orders(List<PanelData> data) => [
    for (final o in data)
      _Box(
        '${panelMap(o['plan'])['name'] ?? o['trade_no']}',
        detail: description(o),
        actions: [
          button(
            l.view,
            () async => widget.go(_Page.order, '${o['trade_no']}'),
          ),
        ],
      ),
  ];

  List<Widget> order(PanelData o, List<PanelData> methods) => [
    _Box(
      '${panelMap(o['plan'])['name'] ?? l.panelOrders}',
      detail: description(o),
      actions: [
        if (o['status'] == 0) ...[
          if (panelNumber(o['total_amount']) == 0)
            button(l.panelPay, () => checkout(o, {}), primary: true)
          else
            for (final m in methods)
              button(
                '${m['name']}  ${_money(payable(o, m))}',
                () => checkout(o, m),
                primary: true,
              ),
          button(l.cancel, () async {
            if (await confirm('${l.cancel}  ${o['trade_no']}')) {
              await change('order/cancel', {'trade_no': o['trade_no']});
              _paymentCheck?.cancel();
              _paymentCheck = null;
            }
          }),
        ],
        button(l.update, () async {
          reload();
          await widget.panel.refresh();
        }),
      ],
    ),
  ];

  num payable(PanelData order, PanelData method) {
    final amount = panelNumber(order['total_amount']);
    return amount +
        (amount * panelNumber(method['handling_fee_percent']) / 100 +
                panelNumber(method['handling_fee_fixed']))
            .round();
  }

  Future<void> checkout(PanelData order, PanelData method) async {
    if (!await confirm(
      '${l.panelPay}  ${_money(payable(order, method))}\n${order['trade_no']}',
    )) {
      return;
    }
    final response = await api.request(
      'order/checkout',
      body: {'trade_no': order['trade_no'], 'method': method['id']},
    );
    if (!mounted) return;
    switch (response['type']) {
      case -1:
        await widget.panel.refresh();
        if (mounted) widget.go(_Page.dashboard);
      case 0:
        final data = response['data'] as String;
        ModalRoute<dynamic>? dialog;
        _watchPayment('${order['trade_no']}', () {
          if (dialog?.isCurrent == true) dialog?.navigator?.pop();
        });
        await dialogs.showCommonDialog<void>(
          context: context,
          child: Builder(
            builder: (context) {
              dialog = ModalRoute.of(context);
              return AlertDialog(
                title: l.panelPay,
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l.close),
                  ),
                ],
                child: QrCodeView(data: data),
              );
            },
          ),
        );
        if (mounted) reload();
      case 1:
        await _open(
          Uri.https(
            api.host,
            '/',
          ).resolve(response['data'] as String).toString(),
        );
        if (mounted) _watchPayment('${order['trade_no']}', null);
      default:
        throw const PanelFailure();
    }
  }

  void _watchPayment(String trade, VoidCallback? close) {
    _paymentCheck?.cancel();
    final deadline = DateTime.now().add(const Duration(minutes: 10));
    void schedule() {
      late final Timer timer;
      timer = Timer(const Duration(seconds: 3), () async {
        Object? status;
        try {
          status = await api.get('order/check', {'trade_no': trade});
        } on PanelFailure {
          if (api.session == null) return;
        }
        if (!mounted || _paymentCheck != timer) return;
        if (status == 3 || status == true || status == 2 || status == 4) {
          close?.call();
          reload();
          await widget.panel.refresh();
          if (mounted && (status == 3 || status == true)) {
            widget.go(_Page.dashboard);
          }
        } else if (DateTime.now().isBefore(deadline)) {
          schedule();
        } else {
          reload();
        }
      });
      _paymentCheck = timer;
    }

    schedule();
  }

  List<Widget> cards(PanelData data) => [
    _Box('${l.panelCards}   ${data['available_count'] ?? 0}'),
    for (final card in panelRows(data['cards']))
      _Box(
        '${card['name'] ?? l.panelCards} #${card['id']}',
        detail: _date(card['expired_at']),
        actions: [
          button(l.reset, () async {
            if (await confirm(l.resetTip)) {
              await change('reset-cards/use', {
                'card_id': card['id'],
              }, refresh: true);
            }
          }),
        ],
      ),
    for (final card in panelRows(data['recent_used']))
      _Box(
        '${card['name'] ?? l.panelCards} · ${l.done}',
        detail: _date(card['used_at']),
      ),
  ];

  List<Widget> traffic(List<PanelData> data) {
    final map = <String, (num, num, num)>{};
    final cutoff =
        DateTime.now().subtract(Duration(days: _days)).millisecondsSinceEpoch ~/
        1000;
    for (final item in data) {
      if (panelNumber(item['record_at']) < cutoff) continue;
      final day = _date(item['record_at']);
      final (up, down, bill) = map[day] ?? (0, 0, 0);
      final u = panelNumber(item['u']);
      final d = panelNumber(item['d']);
      map[day] = (
        up + u,
        down + d,
        bill + (u + d) * panelNumber(item['server_rate'] ?? 1),
      );
    }
    final days = map.keys.toList()..sort((a, b) => b.compareTo(a));
    final max = map.values.fold<num>(1, (v, row) => math.max(v, row.$3));
    final total = map.values.fold<num>(0, (v, row) => v + row.$3);
    return [
      _Box(
        '${l.panelTraffic}   ${_bytes(total)}',
        detail: days.isEmpty ? l.noData : null,
        actions: [
          for (final days in [7, 30, 90])
            button(
              '${l.usageDay} × $days',
              () async => selectDays(days),
              primary: _days == days,
            ),
        ],
      ),
      for (final day in days)
        _Box(
          '$day    ${_bytes(map[day]!.$3)}',
          detail: '↑ ${_bytes(map[day]!.$1)}     ↓ ${_bytes(map[day]!.$2)}',
          content: LinearProgressIndicator(value: map[day]!.$3 / max),
        ),
    ];
  }
}
