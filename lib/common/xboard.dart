import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart' as keys;

part 'xboard_identity.dart';
part 'xboard_chat.dart';

typedef PanelData = Map<String, dynamic>;

PanelData panelMap(Object? data) => data is PanelData ? data : {};

List<PanelData> panelRows(Object? data) => switch (data) {
  List values => values.whereType<PanelData>().toList(),
  Map values => values.values.whereType<PanelData>().toList(),
  _ => [],
};

num panelNumber(Object? value) {
  final number = num.tryParse('$value');
  return number != null && number.isFinite ? number : 0;
}

class PanelFailure implements Exception {
  const PanelFailure([this.message]);
  final String? message;
}

class PanelExpired extends PanelFailure {
  const PanelExpired();
}

enum PanelIssue { timeout, lookup, tls, connection, http, response, session }

class PanelRequestFailure extends PanelFailure {
  const PanelRequestFailure(this.host, this.issue, {this.status});
  final String host;
  final PanelIssue issue;
  final int? status;

  factory PanelRequestFailure.transport(String host, DioException error) {
    final issue = switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.transformTimeout => PanelIssue.timeout,
      DioExceptionType.badCertificate => PanelIssue.tls,
      _ => switch (error.error) {
        TlsException() => PanelIssue.tls,
        SocketException(:final message)
            when message.startsWith('Failed host lookup') =>
          PanelIssue.lookup,
        _ => PanelIssue.connection,
      },
    };
    return PanelRequestFailure(host, issue);
  }
}

const panelHosts = ['net.math-academy.top', 'net.zhendong.gay', 'net.zdk.cool'];

final _domainLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');

String? panelDomain(String? input) {
  if (input == null) return null;
  var value = input.trim().toLowerCase();
  if (value.startsWith('https://')) value = value.substring(8);
  if (value.endsWith('/')) value = value.substring(0, value.length - 1);
  if (value.length > 253) return null;
  final labels = value.split('.');
  if (labels.length < 2 ||
      !labels.every(_domainLabel.hasMatch) ||
      !RegExp(r'^[a-z]').hasMatch(labels.last)) {
    return null;
  }
  return value;
}

// The preset mirrors share an account system. A custom panel stands alone.
bool _allowsHost(String candidate, String? endpoint) =>
    endpoint == null || panelHosts.contains(endpoint)
    ? panelHosts.contains(candidate)
    : candidate == endpoint && panelDomain(candidate) == candidate;

Uri panelSubscription(String value, {String? endpoint}) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      !_allowsHost(uri.host, endpoint) ||
      uri.path.length < 2 ||
      uri.hasFragment) {
    throw const PanelFailure();
  }
  return uri;
}

class PanelSession {
  const PanelSession(this.host, this.authorization, {this.marker, this.subId});
  final int? subId;
  final String host;
  final String authorization;
  final String? marker;

  Map<String, String> get headers => marker == null
      ? {HttpHeaders.authorizationHeader: authorization}
      : {
          HttpHeaders.cookieHeader: authorization,
          'X-XB-Client': 'LiquidGlass',
          'X-XB-Session': marker!,
          'Origin': 'https://$host',
        };

  String encode() => jsonEncode([host, authorization, ?marker, ?subId]);

  static PanelSession? decode(String? value, {String? endpoint}) {
    if (value == null) return null;
    try {
      final data = jsonDecode(value);
      final subId = data is List && data.isNotEmpty && data.last is int
          ? data.removeLast() as int
          : null;
      if (subId != null && subId <= 0) return null;
      if (data
          case [final String host, final String cookies, final String marker]
          when _allowsHost(host, endpoint) &&
              cookies.isNotEmpty &&
              marker.isNotEmpty) {
        return PanelSession(host, cookies, marker: marker, subId: subId);
      }
      if (data case [
        final String host,
        final String auth,
      ] when _allowsHost(host, endpoint) && auth.trim().isNotEmpty) {
        return PanelSession(host, auth, subId: subId);
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

class Xboard {
  Xboard({HttpClientAdapter? adapter, PasskeyAuthenticator? authenticator}) {
    _authenticator = authenticator;
    _http.httpClientAdapter =
        adapter ??
        IOHttpClientAdapter(
          createHttpClient: () => HttpClient()..badCertificateCallback = null,
        );
  }

  final _http = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 7),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 15),
      followRedirects: false,
      validateStatus: (code) => code != null,
      headers: {'Accept': 'application/json'},
    ),
  );
  PanelSession? session;
  PasskeyAuthenticator? _authenticator;
  void Function()? onExpired;
  String _preferredHost = panelHosts.first;
  String get host => session?.host ?? _preferredHost;

  void selectHost(String value) {
    final domain = panelDomain(value);
    if (domain == null) throw const PanelFailure();
    _preferredHost = domain;
  }

  void close() => _http.close(force: true);

  Future<void> logout() async {
    final previous = session;
    session = null;
    if (previous == null || previous.marker == null) return;
    try {
      await _http.postUri<void>(
        Uri.https(previous.host, '/api/v1/user/browser-logout'),
        options: Options(
          headers: previous.headers,
          responseType: ResponseType.plain,
        ),
      );
    } on DioException {
      // Local sign-out must work even when the session host is unreachable.
    }
  }

  Future<PanelSession> login(String email, String password) async {
    final response = await _request(
      '/api/v1/passport/auth/login',
      body: {'email': email.trim(), 'password': password},
      guest: true,
    );
    return _acceptSession(response);
  }

  PanelSession _acceptSession(Response<Object?> response) {
    final data = panelMap(_decode(response)['data']);
    final host = response.requestOptions.uri.host;
    final token = data['auth_data'];
    if (token is String && token.trim().isNotEmpty) {
      return session = PanelSession(host, token);
    }
    if (data['browser_session'] == true) {
      final cookies = <String, String>{};
      for (final raw
          in response.headers[HttpHeaders.setCookieHeader] ??
              const <String>[]) {
        final cookie = Cookie.fromSetCookieValue(raw);
        if (!cookie.secure ||
            cookie.domain != null ||
            cookie.path != '/' ||
            cookie.value.isEmpty) {
          continue;
        }
        if (cookie.httpOnly || cookie.name == '__Host-xb-ui') {
          cookies[cookie.name] = cookie.value;
        }
      }
      final marker = cookies['__Host-xb-ui'];
      if (marker != null && cookies.length >= 2) {
        final header = cookies.entries
            .map((e) => '${e.key}=${e.value}')
            .join('; ');
        return session = PanelSession(
          host,
          header,
          marker: Uri.decodeComponent(marker),
        );
      }
    }
    throw PanelRequestFailure(host, PanelIssue.session);
  }

  Future<Response<Object?>> _request(
    String path, {
    PanelData? body,
    String? method,
    bool guest = false,
    String? pinnedHost,
    Map<String, String>? query,
    Uri? subscription,
    bool stream = false,
    CancelToken? cancelToken,
  }) async {
    final current = session;
    if (!guest && current == null) throw const PanelExpired();
    final endpoint = host;
    final preferred = pinnedHost ?? subscription?.host ?? endpoint;
    if (!_allowsHost(preferred, endpoint)) throw const PanelFailure();
    final verb = method ?? (body == null ? 'GET' : 'POST');
    // A timed out checkout, transfer or ticket may already have succeeded.
    final retry =
        panelHosts.contains(preferred) &&
        pinnedHost == null &&
        (path == '/api/v1/passport/auth/login' ||
            path == '/api/v1/passport/passkey/login/options' ||
            (verb == 'GET' &&
                (subscription != null || current?.marker == null) &&
                !path.endsWith('/resetSecurity') &&
                !path.endsWith('/invite/save')));
    PanelRequestFailure? lastFailure;
    for (final server in {preferred, if (retry) ...panelHosts}) {
      if (current != session || host != endpoint) throw const PanelExpired();
      final uri =
          subscription?.replace(host: server) ?? Uri.https(server, path, query);
      try {
        // Dio overrides ResponseType.plain with JSON for a non-dynamic Object? result.
        final response = await _http.requestUri<dynamic>(
          uri,
          data: body,
          cancelToken: cancelToken,
          options: Options(
            method: verb,
            receiveTimeout: stream ? const Duration(minutes: 3) : null,
            headers: subscription != null
                ? {
                    'User-Agent': 'Clash.Meta/1.19.0',
                    'Accept': 'application/yaml, text/plain',
                  }
                : guest
                ? null
                : {
                    ...current!.headers,
                    if (stream) 'Accept': 'text/event-stream',
                  },
            responseType: subscription != null
                ? ResponseType.bytes
                : stream
                ? ResponseType.stream
                : ResponseType.plain,
          ),
        );
        if (current != session || host != endpoint) throw const PanelExpired();
        final code = response.statusCode!;
        if (code >= 500 || (code >= 300 && code < 400)) {
          lastFailure = PanelRequestFailure(
            server,
            PanelIssue.http,
            status: code,
          );
          continue;
        }
        if (!guest &&
            subscription == null &&
            (code == 401 || (code == 403 && path == '/api/v1/user/info'))) {
          session = null;
          onExpired?.call();
          throw const PanelExpired();
        }
        if (code >= 400) {
          if (stream && response.data is ResponseBody) {
            response.data = await _chatInput(response).join();
          }
          if (subscription == null) _decode(response);
          throw PanelRequestFailure(server, PanelIssue.http, status: code);
        }
        if (!stream &&
            subscription == null &&
            !response.data.toString().trimLeft().startsWith('{')) {
          lastFailure = PanelRequestFailure(server, PanelIssue.response);
          continue;
        }
        return response;
      } on DioException catch (error) {
        lastFailure = PanelRequestFailure.transport(server, error);
        if (!retry || error.type == DioExceptionType.cancel) throw lastFailure;
      }
    }
    throw lastFailure ?? const PanelFailure();
  }

  PanelData _decode(Response<Object?> response) {
    final host = response.requestOptions.uri.host;
    final status = response.statusCode!;
    final failure = status >= 400
        ? PanelRequestFailure(host, PanelIssue.http, status: status)
        : PanelRequestFailure(host, PanelIssue.response);
    try {
      final raw = response.data;
      final result = raw is String ? jsonDecode(raw) : raw;
      if (result is! PanelData) throw failure;
      if (result['status'] == 'fail' ||
          status >= 400 ||
          (!result.containsKey('data') &&
              result['status'] != 'success' &&
              result['type'] != -1)) {
        final errors = panelMap(result['errors']).values.firstOrNull;
        final message = errors is List ? errors.firstOrNull : result['message'];
        if (message is String && message.trim().isNotEmpty) {
          throw PanelFailure(message);
        }
        throw failure;
      }
      return result;
    } on FormatException {
      throw failure;
    }
  }

  Future<PanelData> request(
    String endpoint, {
    PanelData? body,
    String? method,
    Map<String, String>? query,
  }) async => _decode(
    await _request(
      '/api/v1/user/$endpoint',
      body: body,
      method: method,
      query: query,
    ),
  );

  Future<dynamic> get(String endpoint, [Map<String, String>? query]) async =>
      (await request(endpoint, query: query))['data'];

  Future<Uint8List> download(Uri source) async {
    final uri = panelSubscription(source.toString(), endpoint: host);
    final response = await _request(
      '',
      subscription: uri.replace(
        queryParameters: {
          ...uri.queryParameters,
          'flag': 'clashmeta',
          'zdclash': '1',
        },
      ),
    );
    final bytes = response.data;
    if (bytes is! Uint8List || bytes.isEmpty) throw const PanelFailure();
    return bytes;
  }

  Stream<ChatEvent> chat(ChatRequest request) => request._send(this);
}
