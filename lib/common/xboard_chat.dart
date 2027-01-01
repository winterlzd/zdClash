part of 'xboard.dart';

Stream<String> _chatInput(Response<Object?> response) =>
    (response.data! as ResponseBody).stream.cast<List<int>>().transform(
      utf8.decoder,
    );

class ChatEvent {
  const ChatEvent({
    this.text = '',
    this.summary = '',
    this.model,
    this.effort,
    this.actionId,
  });
  final String text;
  final String summary;
  final String? model;
  final String? effort;
  final String? actionId;
}

class ChatAttachment {
  const ChatAttachment(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
  static const limit = 10 * 1024 * 1024;
  static const count = 4;
  static const _chunk = 512 * 1024;

  Future<String> _upload(
    Xboard api,
    void Function() check,
    CancelToken token,
  ) async {
    final random = math.Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    for (var start = 0; start < bytes.length; start += _chunk) {
      check();
      final end = math.min(start + _chunk, bytes.length);
      api._decode(
        await api._request(
          '/api/v1/user/ai/attachment',
          cancelToken: token,
          body: {
            'id': id,
            'index': start ~/ _chunk,
            'size': bytes.length,
            'name': name,
            'data': base64Encode(Uint8List.sublistView(bytes, start, end)),
          },
        ),
      );
    }
    return id;
  }
}

class ChatRequest {
  ChatRequest({
    required this.messages,
    required this.version,
    required this.build,
    this.effort,
    this.operate = false,
    this.files = const [],
    this.includeContext = true,
  });

  final List<PanelData> messages;
  final String version;
  final String build;
  final String? effort;
  final bool operate;
  final bool includeContext;
  final List<ChatAttachment> files;
  final _token = CancelToken();
  void cancel() => _token.cancel();

  PanelData get _client {
    final raw = Platform.operatingSystemVersion;
    final match = Platform.isAndroid
        ? RegExp(r'Android (\d+(?:\.\d+){0,3})').firstMatch(raw)
        : null;
    final osVersion =
        match?[1] ?? RegExp(r'\d+(?:\.\d+){1,3}').firstMatch(raw)?[0];
    return {
      'os': Platform.operatingSystem,
      'os_version': ?osVersion,
      'version': version,
      'build': build,
    };
  }

  Stream<ChatEvent> _send(Xboard api) async* {
    final session = api.session;
    void check() {
      if (session == null || api.session != session || _token.isCancelled) {
        throw const PanelExpired();
      }
    }

    if (files.length > ChatAttachment.count ||
        files.any((f) => f.bytes.isEmpty) ||
        files.fold(0, (n, f) => n + f.bytes.length) > ChatAttachment.limit) {
      throw const PanelFailure();
    }
    final ids = [
      for (final file in files) await file._upload(api, check, _token),
    ];
    check();
    final response = await api._request(
      '/api/v1/user/ai/chat/stream',
      stream: true,
      cancelToken: _token,
      body: {
        'messages': [
          for (final m in messages.skip(math.max(0, messages.length - 24)))
            {'role': m['role'], 'text': m['text']},
        ],
        if (includeContext) 'network': {'client': _client},
        'reasoning_effort': ?effort,
        'operate': operate,
        'attachments': ids,
      },
    );
    final input = _chatInput(response);
    if (response.headers.value('content-type')?.contains('application/json') ==
        true) {
      response.data = await input.join();
      check();
      final data = panelMap(api._decode(response)['data']);
      yield _event('reply', data);
      return;
    }
    var event = '';
    final lines = <String>[];
    await for (final line in input.transform(const LineSplitter())) {
      check();
      if (line.startsWith('event:')) event = line.substring(6).trim();
      if (line.startsWith('data:')) lines.add(line.substring(5).trimLeft());
      if (line.isNotEmpty) continue;
      if (lines.isNotEmpty &&
          const {
            'meta',
            'reasoning',
            'delta',
            'error',
            'done',
          }.contains(event)) {
        yield _event(event, panelMap(jsonDecode(lines.join('\n'))));
        if (event == 'done') return;
      }
      lines.clear();
      event = '';
    }
    throw PanelRequestFailure(api.host, PanelIssue.response);
  }

  ChatEvent _event(String event, PanelData data) {
    if (event == 'error') throw PanelFailure(data['message'] as String?);
    final id = data['action_id'];
    return ChatEvent(
      model: data['model'] as String?,
      effort: data['reasoning_effort'] as String?,
      text: switch (event) {
        'delta' => data['text'] as String,
        'reply' => data['reply'] as String,
        _ => '',
      },
      summary: switch (event) {
        'reasoning' => data['text'] as String,
        'reply' => data['reasoning_summary'] as String? ?? '',
        _ => '',
      },
      actionId:
          operate &&
              (event == 'done' || event == 'reply') &&
              id is String &&
              RegExp(r'^[a-f0-9]{24}$').hasMatch(id)
          ? id
          : null,
    );
  }
}
