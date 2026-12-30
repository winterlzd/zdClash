part of 'xboard.dart';

class PanelVerificationRequired extends PanelFailure {
  const PanelVerificationRequired();
}

class PanelPasskeyFailure extends PanelFailure {
  const PanelPasskeyFailure({this.cancelled = false});
  final bool cancelled;
}

class PanelGuest {
  const PanelGuest(this.host, this.settings);
  final String host;
  final PanelData settings;

  bool _flag(String name) => const {true, 1, '1'}.contains(settings[name]);
  bool get emailRequired => _flag('is_email_verify');
  bool get inviteRequired => _flag('is_invite_force');
  bool get needsChallenge => _flag('is_captcha');
}

extension PanelIdentity on Xboard {
  Future<PanelGuest> guestSettings() async {
    final response = await _request('/api/v1/guest/comm/config', guest: true);
    final data = _decode(response)['data'];
    if (data is! PanelData || !data.containsKey('is_captcha')) {
      throw const PanelFailure();
    }
    return PanelGuest(response.requestOptions.uri.host, data);
  }

  Future<void> sendCode(PanelGuest guest, String email) async {
    if (guest.needsChallenge) throw const PanelVerificationRequired();
    _decode(
      await _request(
        '/api/v1/passport/comm/sendEmailVerify',
        guest: true,
        pinnedHost: guest.host,
        body: {'email': email.trim()},
      ),
    );
  }

  Future<PanelSession> register(
    PanelGuest guest,
    String email,
    String password,
    String code,
    String invite,
  ) async {
    if (guest.needsChallenge) throw const PanelVerificationRequired();
    return _acceptSession(
      await _request(
        '/api/v1/passport/auth/register',
        guest: true,
        pinnedHost: guest.host,
        body: {
          'email': email.trim(),
          'password': password,
          'email_code': code.trim(),
          'invite_code': invite.trim(),
        },
      ),
    );
  }

  Future<void> resetPassword(
    PanelGuest guest,
    String email,
    String password,
    String code,
  ) async {
    _decode(
      await _request(
        '/api/v1/passport/auth/forget',
        guest: true,
        pinnedHost: guest.host,
        body: {
          'email': email.trim(),
          'password': password,
          'email_code': code.trim(),
        },
      ),
    );
  }

  Future<void> passkey({String? name, String email = ''}) async {
    final creating = name != null;
    final start = session;
    if (creating != (start != null)) throw const PanelExpired();
    final path = creating
        ? '/api/v1/user/passkey/register'
        : '/api/v1/passport/passkey/login';
    final options = await _request(
      '$path/options',
      guest: !creating,
      body: {if (!creating && email.trim().isNotEmpty) 'email': email.trim()},
    );
    final server = options.requestOptions.uri.host;
    final data = panelMap(_decode(options)['data']);
    final id = data['challenge_id'];
    final key = panelMap(data['publicKey']);
    final rp = creating ? panelMap(key['rp'])['id'] : key['rpId'];
    if (id is! String ||
        id.isEmpty ||
        rp != server ||
        key['challenge'] is! String ||
        key['challenge'] == '') {
      throw const PanelPasskeyFailure();
    }
    final credential = await _credential(key, creating);
    credential.remove('clientExtensionResults');
    if (session != start) throw const PanelExpired();
    final reply = await _request(
      '$path/verify',
      guest: !creating,
      pinnedHost: server,
      body: {
        'challenge_id': id,
        if (creating) 'name': name.trim(),
        ...credential,
      },
    );
    if (creating) {
      _decode(reply);
    } else {
      _acceptSession(reply);
    }
  }

  Future<PanelData> _credential(PanelData key, bool creating) async {
    try {
      final provider = _authenticator ??= PasskeyAuthenticator();
      if (creating) {
        final result = await provider.register(
          keys.RegisterRequestType.fromJson(key),
        );
        final data = result.toJson();
        data['transports'] =
            panelMap(data['response']).remove('transports') ?? <String>[];
        return data;
      }
      final result = await provider.authenticate(
        keys.AuthenticateRequestType.fromJson(
          key,
          preferImmediatelyAvailableCredentials: false,
        ),
      );
      final data = result.toJson();
      panelMap(data['response']).putIfAbsent('userHandle', () => null);
      return data;
    } on keys.PasskeyAuthCancelledException {
      throw const PanelPasskeyFailure(cancelled: true);
    } catch (_) {
      throw const PanelPasskeyFailure();
    }
  }
}
