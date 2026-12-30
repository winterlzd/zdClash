import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/actions/panel_profile.dart';
import 'package:flutter_test/flutter_test.dart';

class _Server implements HttpClientAdapter {
  _Server(this.answer);
  final FutureOr<ResponseBody> Function(RequestOptions request) answer;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return answer(options);
  }

  @override
  void close({bool force = false}) {}
}

const _jsonHeaders = {
  'content-type': ['application/json; charset=utf-8'],
};

ResponseBody _json(Object? data, [int status = 200]) => ResponseBody.fromString(
  jsonEncode({'data': data}),
  status,
  headers: _jsonHeaders,
);

void main() {
  const signedIn = PanelSession('net.zhendong.gay', 'Bearer example');

  test(
    'login tries the three panel hosts in order and retains only the session',
    () async {
      final adapter = _Server(
        (r) => r.uri.host == panelHosts.last
            ? _json({'auth_data': signedIn.authorization})
            : _json(null, 503),
      );
      final api = Xboard(adapter: adapter);
      addTearDown(api.close);
      final session = await api.login(
        ' user@example.org ',
        ' example password ',
      );
      expect(adapter.requests.map((r) => r.uri.host), panelHosts);
      expect(adapter.requests.first.data, {
        'email': 'user@example.org',
        'password': ' example password ',
      });
      expect(session.encode(), isNot(contains('password')));
      expect(PanelSession.decode(session.encode())?.host, panelHosts.last);
      await api.get('getSubscribe');
      final request = adapter.requests.last;
      expect(
        request.uri.toString(),
        'https://net.zdk.cool/api/v1/user/getSubscribe',
      );
      expect(request.headers['authorization'], signedIn.authorization);
    },
  );

  test(
    'host-only sessions never forward cookies to another panel or to a download',
    () async {
      final server = _Server((r) {
        if (r.uri.path.endsWith('/login')) {
          return ResponseBody.fromString(
            '{"data":{"browser_session":true}}',
            200,
            headers: {
              ..._jsonHeaders,
              'set-cookie': [
                '__Host-xb-ui=example; Secure; Path=/',
                '__Host-xb-auth=sample; Secure; Path=/; HttpOnly',
                'other=ignored; Path=/; HttpOnly',
              ],
            },
          );
        }
        return r.uri.path == '/sub'
            ? ResponseBody.fromString('proxies: []', 200)
            : _json(null, 502);
      });
      final api = Xboard(adapter: server);
      addTearDown(api.close);
      final session = await api.login('demo@example.org', 'example');
      api.session = PanelSession.decode(session.encode());
      await expectLater(api.get('info'), throwsA(isA<PanelFailure>()));
      expect(server.requests, hasLength(2));
      final headers = server.requests.last.headers;
      expect(headers['X-XB-Session'], 'example');
      expect(headers['cookie'], '__Host-xb-ui=example; __Host-xb-auth=sample');
      await api.download(Uri.https(panelHosts.last, '/sub'));
      expect(server.requests.last.headers, isNot(contains('cookie')));
      expect(server.requests.last.headers, isNot(contains('X-XB-Session')));
      final logout = api.logout();
      expect(api.session, isNull);
      await logout;
      expect(server.requests, hasLength(4));
      expect(
        server.requests.last.uri,
        Uri.https(session.host, '/api/v1/user/browser-logout'),
      );
      expect(server.requests.last.method, 'POST');
      expect(server.requests.last.headers['cookie'], headers['cookie']);
    },
  );

  test('login rejections stop failover and expose the panel message', () async {
    final server = _Server(
      (_) => ResponseBody.fromString(
        '{"status":"fail","message":"Denied"}',
        422,
        headers: _jsonHeaders,
      ),
    );
    final api = Xboard(adapter: server);
    addTearDown(api.close);
    await expectLater(
      api.login('user@example.org', 'bad'),
      throwsA(
        isA<PanelFailure>().having((e) => e.message, 'message', 'Denied'),
      ),
    );
    expect(server.requests, hasLength(1));
    expect(api.session, isNull);
  });

  test(
    'assistant accepts the panel message format and streams text in order',
    () async {
      final server = _Server(
        (request) => ResponseBody.fromString(
          'event: meta\ndata: {"model":"sample"}\n\n'
          'event: delta\ndata: {"text":"第一"}\n\n'
          'event: delta\ndata: {"text":"条"}\n\n'
          'event: done\ndata: {}\n\n',
          200,
          headers: {
            'content-type': ['text/event-stream'],
          },
        ),
      );
      final api = Xboard(adapter: server)..session = signedIn;
      addTearDown(api.close);
      final messages = [
        for (var i = 0; i < 25; i++)
          {'role': i.isEven ? 'user' : 'model', 'text': '$i'},
      ];
      expect(await api.chat(messages).join(), '第一条');
      final request = server.requests.single;
      expect(request.headers['Accept'], 'text/event-stream');
      expect(request.data, {'messages': messages.sublist(1)});
    },
  );

  test(
    'subscription is HTTPS, does not forward API credentials and requests Clash YAML',
    () async {
      final server = _Server(
        (r) => r.uri.host == panelHosts.first
            ? _json(null, 502)
            : ResponseBody.fromString('proxies: []', 200),
      );
      final api = Xboard(adapter: server)..session = signedIn;
      addTearDown(api.close);
      final bytes = await api.download(
        Uri.parse('https://net.zhendong.gay/sub?token=x'),
      );
      expect(utf8.decode(bytes), 'proxies: []');
      expect(server.requests.last.uri.host, panelHosts[1]);
      for (final request in server.requests) {
        expect(request.followRedirects, isFalse);
        expect(
          request.headers.keys.map((s) => s.toLowerCase()),
          isNot(contains('authorization')),
        );
        expect(request.uri.queryParameters, {
          'token': 'x',
          'flag': 'clashmeta',
        });
      }
      for (final url in [
        'http://net.zdk.cool/s',
        'https://net.zdk.cool:999/s',
        'https://net.zdk.cool@example.org/s',
        'https://net.zdk.cool.example.org/s',
        'file:///s',
      ]) {
        await expectLater(
          api.download(Uri.parse(url)),
          throwsA(isA<PanelFailure>()),
        );
      }
      expect(server.requests, hasLength(2));
      expect(PanelSession.decode('["example.org","sample"]'), isNull);
      expect(PanelSession.decode('broken'), isNull);
    },
  );

  test(
    'checkout and token rotation are not replayed after a gateway failure',
    () async {
      final server = _Server((_) => _json(null, 504));
      final api = Xboard(adapter: server)..session = signedIn;
      addTearDown(api.close);
      await expectLater(
        api.request('order/checkout', body: {}),
        throwsA(isA<PanelFailure>()),
      );
      await expectLater(api.get('resetSecurity'), throwsA(isA<PanelFailure>()));
      expect(server.requests, hasLength(2));
    },
  );

  for (final code in [401, 403]) {
    test(
      'expired credentials cannot send further requests after $code on info',
      () async {
        final server = _Server((_) => _json(null, code));
        var expired = 0;
        final api = Xboard(adapter: server)
          ..session = signedIn
          ..onExpired = () => expired++;
        addTearDown(api.close);
        await expectLater(api.get('info'), throwsA(isA<PanelExpired>()));
        await expectLater(api.get('info'), throwsA(isA<PanelExpired>()));
        expect(expired, 1);
        expect(server.requests, hasLength(1));
      },
    );
  }

  test(
    'a JSON login can load user info and subscription before downloading YAML',
    () async {
      final server = _Server(
        (r) => switch (r.uri.path) {
          '/api/v1/passport/auth/login' => _json({
            'auth_data': signedIn.authorization,
          }),
          '/api/v1/user/info' => _json({'email': 'demo@example.org'}),
          '/api/v1/user/getSubscribe' => _json({
            'subscribe_url': 'https://${signedIn.host}/sub',
          }),
          '/sub' => ResponseBody.fromString('proxies: []', 200),
          _ => throw StateError(r.uri.path),
        },
      );
      final api = Xboard(adapter: server);
      addTearDown(api.close);
      await api.login('demo@example.org', 'example');
      expect(await api.get('info'), {'email': 'demo@example.org'});
      final sub = panelMap(await api.get('getSubscribe'));
      final yaml = await api.download(
        panelSubscription(sub['subscribe_url'] as String),
      );
      expect(utf8.decode(yaml), 'proxies: []');
      expect(server.requests, hasLength(4));
      expect(server.requests.last.headers, isNot(contains('authorization')));
    },
  );

  for (final (status, body, issue) in [
    (200, '{"data":{}}', PanelIssue.session),
    (200, '{broken', PanelIssue.response),
    (403, '<html>Denied</html>', PanelIssue.http),
    (503, 'Unavailable', PanelIssue.http),
  ]) {
    test(
      'login reports $issue for HTTP $status without exposing the body',
      () async {
        final server = _Server(
          (_) => ResponseBody.fromString(body, status, headers: _jsonHeaders),
        );
        final api = Xboard(adapter: server);
        addTearDown(api.close);
        await expectLater(
          api.login('user@example.org', 'example'),
          throwsA(
            isA<PanelRequestFailure>()
                .having((e) => e.issue, 'issue', issue)
                .having(
                  (e) => e.status,
                  'status',
                  status >= 400 ? status : null,
                )
                .having(
                  (e) => e.host,
                  'host',
                  status == 503 ? panelHosts.last : panelHosts.first,
                )
                .having((e) => e.message, 'message', isNull),
          ),
        );
        expect(server.requests, hasLength(status == 503 ? 3 : 1));
        expect(api.session, isNull);
      },
    );
  }

  test('a forbidden feature does not invalidate an active account', () async {
    final server = _Server((_) => _json(null, 403));
    final api = Xboard(adapter: server)..session = signedIn;
    addTearDown(api.close);
    await expectLater(api.get('rule-studio'), throwsA(isA<PanelFailure>()));
    expect(api.session, signedIn);
  });

  test('old local, custom and external profiles stay out of the panel', () {
    final panel = Profile.normal(
      label: 'Zhendong',
      url: 'https://net.zhendong.gay',
    ).copyWith(url: '', autoUpdate: false);
    expect(
      panelProfiles([
        panel,
        Profile.custom(),
        Profile.normal(),
        Profile.normal(
          label: 'Zhendong',
          url: panel.url,
        ).copyWith(autoUpdate: false),
        panel.copyWith(url: 'https://example.org'),
        panel.copyWith(scriptId: 4),
        panel.copyWith(trustInbounds: true),
      ]),
      [panel],
    );
  });
}
