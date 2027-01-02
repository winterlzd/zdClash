part of 'xboard_test.dart';

void _customEndpoints() {
  const domain = 'panel.example.org';
  const email = 'user@example.org';
  test('custom panel accepts HTTPS domains only', () {
    expect(panelDomain(' HTTPS://Panel.Example.Org/ '), domain);
    for (final bad in [
      'http://$domain',
      '$domain:8080',
      'one',
      '127.0.0.1',
      '$domain/sub',
      '$domain@other.example',
      '$domain?x',
      '$domain#x',
      'a..example',
      '-a.example',
      'a-.example',
      'a b.example',
      '$domain//',
      r'other.example\@panel.example.org',
    ]) {
      expect(panelDomain(bad), isNull, reason: bad);
    }
  });

  test(
    'a custom session and its subscription stay on the selected panel',
    () async {
      final server = _Server(
        (r) => r.uri.path == '/sub'
            ? ResponseBody.fromBytes([1, 2], 200)
            : _json({'auth_data': 'token'}),
      );
      final api = Xboard(adapter: server)..selectHost(domain);
      addTearDown(api.close);
      final session = await api.login(email, 'sample');
      expect(session.host, domain);
      expect(
        PanelSession.decode(session.encode(), endpoint: domain)?.host,
        domain,
      );
      expect(
        PanelSession.decode(session.encode(), endpoint: panelHosts.first),
        isNull,
      );
      expect(PanelSession.decode(session.encode()), isNull);
      expect(panelProfileId(email, host: domain), isNot(panelProfileId(email)));
      expect(await api.download(Uri.https(domain, '/sub')), [1, 2]);
      for (final other in [panelHosts.first, 'other.example.org']) {
        await expectLater(
          api.download(Uri.https(other, '/sub')),
          throwsA(isA<PanelFailure>()),
        );
      }
      expect(server.requests.map((r) => r.uri.host), [domain, domain]);
    },
  );

  test(
    'custom login, reads and downloads never fail over to a preset',
    () async {
      final server = _Server((_) => _json(null, 503));
      final api = Xboard(adapter: server)..selectHost(domain);
      addTearDown(api.close);
      await expectLater(
        api.login(email, 'sample'),
        throwsA(isA<PanelFailure>()),
      );
      api.session = const PanelSession(domain, 'token');
      await expectLater(api.get('info'), throwsA(isA<PanelFailure>()));
      await expectLater(
        api.download(Uri.https(domain, '/sub')),
        throwsA(isA<PanelFailure>()),
      );
      expect(server.requests.map((r) => r.uri.host), [domain, domain, domain]);
    },
  );
}
