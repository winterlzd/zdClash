import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/xboard.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/actions/panel_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart';

part 'xboard_chat_cases.dart';
part 'xboard_endpoint_cases.dart';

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

class _Keys extends Fake implements PasskeyAuthenticator {
  final domains = <String>[];

  @override
  Future<AuthenticateResponseType> authenticate(
    AuthenticateRequestType request,
  ) async {
    domains.add(request.relyingPartyId);
    return const AuthenticateResponseType(
      id: 'demo',
      rawId: 'demo',
      clientDataJSON: 'data',
      authenticatorData: 'auth',
      signature: 'sig',
      userHandle: '',
    );
  }

  @override
  Future<RegisterResponseType> register(RegisterRequestType request) async {
    domains.add(request.relyingParty.id);
    return const RegisterResponseType(
      id: 'demo',
      rawId: 'demo',
      clientDataJSON: 'data',
      attestationObject: 'attestation',
      transports: ['internal'],
    );
  }
}

void main() {
  const signedIn = PanelSession('net.zhendong.gay', 'Bearer example');
  _customEndpoints();
  _chatCases(signedIn);
  _routingEvents(signedIn);

  test(
    'manual host selection changes login priority without trusting other domains',
    () async {
      final adapter = _Server(
        (_) => _json({'auth_data': signedIn.authorization}),
      );
      final api = Xboard(adapter: adapter);
      addTearDown(api.close);
      expect(api.host, 'net.math-academy.top');
      expect(
        () => api.selectHost('http://example.org'),
        throwsA(isA<PanelFailure>()),
      );
      api.selectHost('net.zdk.cool');
      final session = await api.login('user@example.org', 'example');
      expect(session.host, 'net.zdk.cool');
      expect(adapter.requests.single.uri.host, session.host);
    },
  );

  test(
    'registration and recovery stay on the host that sent the code',
    () async {
      final server = _Server((r) {
        if (r.uri.host != panelHosts[1]) return _json(null, 503);
        return switch (r.uri.path) {
          '/api/v1/guest/comm/config' => _json({
            'is_captcha': 0,
            'is_email_verify': 1,
            'is_invite_force': 1,
          }),
          '/api/v1/passport/auth/register' => _json({'auth_data': 'session'}),
          _ => _json(true),
        };
      });
      final api = Xboard(adapter: server);
      addTearDown(api.close);
      final guest = await api.guestSettings();
      expect(guest.emailRequired && guest.inviteRequired, isTrue);
      const email = 'user@example.org';
      await api.sendCode(guest, email);
      await api.resetPassword(guest, email, 'password', '123456');
      expect(api.session, isNull);
      await api.register(guest, email, 'password', '123456', ' invite ');
      expect(api.session?.host, panelHosts[1]);
      final writes = server.requests.where((r) => r.method == 'POST');
      expect(writes.map((r) => r.uri.host), everyElement(panelHosts[1]));
      expect(writes.map((r) => r.uri.path), [
        '/api/v1/passport/comm/sendEmailVerify',
        '/api/v1/passport/auth/forget',
        '/api/v1/passport/auth/register',
      ]);
      expect(writes.last.data['invite_code'], 'invite');
      expect(writes.last.data['email_code'], '123456');
    },
  );

  test(
    'required human verification blocks unverified code and signup requests',
    () async {
      final server = _Server(
        (r) => _json({'is_captcha': 1, 'captcha_type': 'turnstile'}),
      );
      final api = Xboard(adapter: server);
      addTearDown(api.close);
      final guest = await api.guestSettings();
      await expectLater(
        api.sendCode(guest, 'demo@example.org'),
        throwsA(isA<PanelVerificationRequired>()),
      );
      await expectLater(
        api.register(guest, 'demo@example.org', 'password', '', ''),
        throwsA(isA<PanelVerificationRequired>()),
      );
      expect(server.requests, hasLength(1));
    },
  );

  test(
    'native passkey login and creation use the challenge host and Xboard payload',
    () async {
      final keys = _Keys();
      final server = _Server((r) {
        if (r.uri.host == panelHosts.first) return _json(null, 502);
        final create = r.uri.path.contains('/register/');
        if (r.uri.path.endsWith('/options')) {
          return _json({
            'challenge_id': 'token',
            'publicKey': {
              'challenge': 'test',
              if (create) ...{
                'rp': {'id': r.uri.host, 'name': 'Panel'},
                'user': {'id': 'demo', 'name': 'demo', 'displayName': 'demo'},
              } else
                'rpId': r.uri.host,
            },
          });
        }
        return _json(create ? true : {'auth_data': 'session'});
      });
      final api = Xboard(adapter: server, authenticator: keys);
      addTearDown(api.close);
      await api.passkey(email: ' user@example.org ');
      expect(server.requests.first.data, {'email': 'user@example.org'});
      expect(server.requests.last.headers, isNot(contains('authorization')));
      expect(server.requests.last.data['response'], {
        'clientDataJSON': 'data',
        'authenticatorData': 'auth',
        'signature': 'sig',
        'userHandle': null,
      });
      final session = api.session;
      expect(session?.host, panelHosts[1]);
      await api.passkey(name: ' Tablet ');
      expect(api.session, same(session));
      expect(keys.domains, [panelHosts[1], panelHosts[1]]);
      final verify = server.requests.last;
      expect(verify.uri.path, '/api/v1/user/passkey/register/verify');
      expect(verify.headers['authorization'], 'session');
      expect(verify.data['name'], 'Tablet');
      expect(verify.data['challenge_id'], 'token');
      expect(verify.data['transports'], ['internal']);
      expect(verify.data['response'], isNot(contains('transports')));
    },
  );

  test('a mismatched passkey domain never opens a credential prompt', () async {
    final keys = _Keys();
    final server = _Server(
      (r) => _json({
        'challenge_id': 'token',
        'publicKey': {'rpId': 'example.org', 'challenge': 'test'},
      }),
    );
    final api = Xboard(adapter: server, authenticator: keys);
    addTearDown(api.close);
    await expectLater(api.passkey(), throwsA(isA<PanelPasskeyFailure>()));
    expect(keys.domains, isEmpty);
    expect(server.requests, hasLength(1));
    expect(api.session, isNull);
  });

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
          'event: meta\ndata: {"model":"sample","reasoning_effort":"medium"}\n\n'
          'event: reasoning\ndata: {"text":"概要"}\n\n'
          'event: delta\ndata: {"text":"第一"}\n\n'
          'event: delta\ndata: {"text":"条"}\n\n'
          'event: done\ndata: {"action_id":"123456789abcdef123456789"}\n\n',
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
      final events = await api
          .chat(
            ChatRequest(
              messages: messages,
              version: '1.2.3',
              build: '4',
              effort: 'medium',
              operate: true,
            ),
          )
          .toList();
      expect(events.map((e) => e.text).join(), '第一条');
      expect(events.map((e) => e.summary).join(), '概要');
      expect(events.first.model, 'sample');
      expect(events.first.effort, 'medium');
      expect(events.last.actionId, '123456789abcdef123456789');
      final request = server.requests.single;
      expect(request.headers['Accept'], 'text/event-stream');
      final data = panelMap(request.data);
      expect(data['messages'], messages.sublist(1));
      expect(data['operate'], true);
      expect(data['reasoning_effort'], 'medium');
      final client = panelMap(panelMap(data['network'])['client']);
      expect(client['version'], '1.2.3');
      expect(client['build'], '4');
      expect(client['os'], isNotEmpty);
      expect(
        client.keys,
        everyElement(isIn(['version', 'build', 'os', 'os_version'])),
      );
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
        Uri.parse('https://${panelHosts.first}/sub?token=x'),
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
          'zdclash': '1',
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
