part of 'panel.dart';

extension _Personal on _SectionState {
  List<Widget> tickets(List<PanelData> rows) => [
    _Box(
      l.panelTickets,
      detail: rows.isEmpty ? l.noData : null,
      actions: [
        button(l.add, () async {
          final fields = await form(l.panelTickets, [
            l.panelSubject,
            l.panelMessage,
          ]);
          if (fields == null) return;
          await change('ticket/save', {
            'subject': fields[0],
            'level': 1,
            'message': fields[1],
          }, refresh: true);
        }, primary: true),
      ],
    ),
    for (final t in rows)
      _Box(
        '#${t['id']}   ${t['subject']}',
        detail:
            '${t['status'] == 0 ? l.panelProcessing : l.done}  ·  ${_date(t['updated_at'])}',
        actions: [
          button(l.view, () async => widget.go(_Page.ticket, '${t['id']}')),
        ],
      ),
  ];

  List<Widget> ticket(PanelData t) => [
    _Box(
      '#${t['id']}   ${t['subject']}',
      actions: [
        if (t['status'] == 0) ...[
          button(l.panelReply, () async {
            final fields = await form(l.panelReply, [l.panelMessage]);
            if (fields != null) {
              await change('ticket/reply', {
                'id': t['id'],
                'message': fields.first,
              });
            }
          }, primary: true),
          button(l.close, () async {
            if (await confirm('${l.close} #${t['id']}')) {
              await change('ticket/close', {'id': t['id']}, refresh: true);
            }
          }),
        ],
      ],
    ),
    for (final msg in panelRows(t['message']))
      _Box(
        _on(msg['is_me']) ? account.email : l.panelSupport,
        detail: _date(msg['created_at']),
        content: SelectableText(_plain(msg['message'])),
      ),
  ];

  List<Widget> personal(List<dynamic> data) {
    final tokens = panelMap(data[2]);
    final report = panelMap(data[3]);
    final digest = panelMap(panelMap(report['current'])['payload']);
    final wallpaper = panelMap(data[4])['wallpaper_url']?.toString() ?? '';
    return [
      _Box(
        account.email,
        detail:
            '${api.host}   ·   ${l.panelBalance}  ${_money(account.user['balance'])}',
        actions: [
          button(l.panelChange, () async {
            final fields = await form(l.panelChange, [
              l.password,
              l.panelNew,
            ], secret: true);
            if (fields == null) return;
            await api.request(
              'changePassword',
              body: {'old_password': fields[0], 'new_password': fields[1]},
            );
            if (mounted) await widget.panel.logout();
          }),
          button(l.panelResetLink, () async {
            if (!await confirm(l.panelResetLink)) return;
            await api.get('resetSecurity');
            if (mounted) await widget.panel.refresh();
          }),
          button(l.panelInvite, () async => widget.go(_Page.invite)),
          button(l.panelLogout, widget.panel.logout),
        ],
      ),
      _Box(
        l.panelReminders,
        actions: [
          reminder('remind_expire', l.expireTime),
          reminder('remind_traffic', l.traffic),
          button(l.panelWallpaper, () async {
            final fields = await form(
              l.panelWallpaper,
              [l.url],
              requiredCount: 0,
              initial: [wallpaper],
            );
            if (fields == null) return;
            final url = fields.first;
            if (url.isNotEmpty && Uri.tryParse(url)?.scheme != 'https') {
              throw const PanelFailure();
            }
            await change('wallpaper', {'wallpaper_url': url}, refresh: true);
          }),
        ],
      ),
      _Box(
        l.panelReport,
        detail: digest.isEmpty
            ? l.noData
            : '${digest['period_label'] ?? ''}  ${digest['persona_title'] ?? ''}',
        content: digest.isEmpty ? null : _report(digest),
        actions: [
          button(
            '${l.panelEmail} · ${report['report_email_enabled'] == false ? l.disabled : l.enabled}',
            () => change('cyber-report/toggle', {
              'enabled': report['report_email_enabled'] == false,
            }),
          ),
          button(l.send, () => change('cyber-report/send-test', {})),
        ],
      ),
      _Box(
        l.panelTokens,
        detail: l.panelSecurity,
        actions: [button(l.add, () => addToken(tokens), primary: true)],
      ),
      for (final token in panelRows(tokens['tokens'])) tokenCard(token),
      ..._passkeys(panelRows(data[1])),
      _Box(l.panelSessions),
      for (final s in panelRows(data.first))
        _Box(
          '#${s['id']}   ${s['name'] ?? ''}',
          detail: _date(s['last_used_at'] ?? s['created_at']),
          actions: [
            button(l.panelRevoke, () async {
              if (await confirm('${l.panelRevoke} #${s['id']}')) {
                await change('removeActiveSession', {
                  'session_id': '${s['id']}',
                });
              }
            }),
          ],
        ),
    ];
  }

  List<Widget> _passkeys(List<PanelData> keys) => [
    _Box(
      l.panelPasskeys,
      detail: keys.isEmpty ? l.noData : null,
      actions: [
        if (!system.isLinux)
          button(l.panelKeyCreate, () async {
            final fields = await form(l.panelKeyCreate, [
              l.name,
            ], requiredCount: 0);
            if (!mounted || fields == null) return;
            await api.passkey(name: fields.first);
            reload();
          }),
      ],
    ),
    for (final key in keys)
      _Box(
        '${key['name']}',
        detail: _date(key['created_at']),
        actions: [
          button(l.edit, () async {
            final fields = await form(l.edit, [l.name]);
            if (fields != null) {
              await change('passkey/rename', {
                'id': key['id'],
                'name': fields.first,
              });
            }
          }),
          button(l.delete, () async {
            if (await confirm('${l.delete} ${key['name']}')) {
              await change('passkey/delete', {'id': key['id']});
            }
          }),
        ],
      ),
  ];

  Widget _report(PanelData digest) => Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '${digest['total_formatted'] ?? '—'}   ↑ ${digest['upload_formatted'] ?? '—'}   ↓ ${digest['download_formatted'] ?? '—'}',
      ),
      Text('${l.usedTraffic}   ${digest['usage_pct'] ?? 0}%'),
      for (final region in panelRows(digest['regions'])) ...[
        Text(
          '${region['flag'] ?? ''} ${region['label'] ?? ''}    ${region['formatted'] ?? ''}    ${region['pct'] ?? 0}%',
        ),
        LinearProgressIndicator(
          value: (panelNumber(region['pct']) / 100).clamp(0, 1),
        ),
      ],
    ],
  );

  Widget reminder(String key, String title) {
    final user = account.user;
    final active = _on(user[key]);
    return button(
      '$title · ${active ? l.enabled : l.disabled}',
      () => change('update', {
        for (final field in ['remind_expire', 'remind_traffic'])
          field: _on(user[field]) != (field == key) ? 1 : 0,
      }, refresh: true),
    );
  }

  Future<void> addToken(PanelData data) async {
    final regions = panelRows(
      data['available_regions'],
    ).map((r) => r['code']).join(', ');
    final fields = await form(l.panelTokens, [
      l.name,
      '${l.totalTraffic} (GB)',
      l.usageDay,
      '${l.panelRegions} ($regions)',
    ], requiredCount: 1);
    if (fields == null) return;
    final gb = num.tryParse(fields[1].isEmpty ? '0' : fields[1]);
    final days = int.tryParse(fields[2].isEmpty ? '0' : fields[2]);
    if (gb == null || days == null || gb < 0 || days < 0) {
      throw PanelFailure(l.error);
    }
    await change('sub-tokens', {
      'name': fields.first,
      'transfer_limit_gb': gb,
      'expire_days': days,
      'allowed_regions': fields[3]
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(),
    }, refresh: true);
  }

  Widget tokenCard(PanelData token) {
    final active = token['status'] == 'active';
    final link = token['subscribe_url'];
    final path = 'sub-tokens/${token['id']}';
    final label = active ? l.panelRevoke : l.delete;
    return _Box(
      '${token['name']}',
      detail: [
        '${token['status']}',
        '${l.usedTraffic} ${_bytes(token['used'])}',
        if (panelNumber(token['transfer_limit']) > 0)
          '${l.totalTraffic} ${_bytes(token['transfer_limit'])}',
        if (token['expired_at'] != null)
          '${l.expireTime} ${_date(token['expired_at'])}',
        for (final region in panelRows(token['region_badges']))
          '${region['flag'] ?? ''} ${region['label'] ?? region['code']}',
      ].join('  ·  '),
      actions: [
        if (active && link is String) ...[
          button(l.copyLink, () => dialogs.copy(link)),
          button(
            l.qrcode,
            () => dialogs.showQrCode(title: l.panelTokens, data: link),
          ),
        ],
        button(label, () async {
          if (!await confirm('$label ${token['name']}')) return;
          await change(
            active ? '$path/revoke' : path,
            {},
            method: active ? 'POST' : 'DELETE',
            refresh: true,
          );
        }),
      ],
    );
  }

  List<Widget> invite(List<dynamic> data) {
    final info = panelMap(data.first);
    return [
      _Box(
        l.panelInvite,
        detail: _money(account.user['commission_balance']),
        actions: [
          button(l.add, () => change('invite/save', {}, method: 'GET')),
          button(l.panelTransfer, () async {
            final fields = await form(l.panelTransfer, ['¥']);
            if (fields == null || !mounted) return;
            final amount = (panelNumber(fields.first) * 100).round();
            if (amount <= 0) throw PanelFailure(l.error);
            if (await confirm('${l.panelTransfer} ${_money(amount)}')) {
              await change('transfer', {
                'transfer_amount': amount,
              }, refresh: true);
            }
          }),
        ],
      ),
      for (final code in panelRows(info['codes']))
        _Box(
          '${code['code']}',
          actions: [
            button(
              l.copyLink,
              () => dialogs.copy(
                'https://${api.host}/#/register?code=${Uri.encodeComponent('${code['code']}')}',
              ),
            ),
          ],
        ),
      for (final item in panelRows(data.last))
        _Box(_money(item['get_amount']), detail: _date(item['created_at'])),
    ];
  }
}
