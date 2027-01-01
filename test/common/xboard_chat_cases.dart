part of 'xboard_test.dart';

void _chatCases(PanelSession session) {
  ChatRequest request({List<ChatAttachment> files = const []}) => ChatRequest(
    messages: const [
      {'role': 'user', 'text': 'help', 'summary': 'private', 'operate': true},
    ],
    version: '1.2.3',
    build: '9',
    files: files,
    includeContext: false,
  );

  test(
    'attachments upload in order and only IDs accompany this turn',
    () async {
      final server = _Server(
        (r) => r.path.endsWith('/ai/attachment')
            ? ResponseBody.fromString(
                '{"status":"success"}',
                200,
                headers: _jsonHeaders,
              )
            : _json({
                'reply': 'Hello',
                'reasoning_summary': 'Details',
                'action_id': '123456789abcdef123456789',
              }),
      );
      final api = Xboard(adapter: server)..session = session;
      addTearDown(api.close);
      final bytes = Uint8List(524289)..last = 23;
      final event = await api
          .chat(request(files: [ChatAttachment('rules.yaml', bytes)]))
          .single;
      expect(event.text, 'Hello');
      expect(event.summary, 'Details');
      expect(event.actionId, isNull);
      final chunks = server.requests.map((r) => panelMap(r.data)).toList();
      expect(chunks, hasLength(3));
      final id = chunks.first['id'];
      expect(id, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(chunks.first['index'], 0);
      expect(chunks[1]['id'], id);
      expect(chunks[1]['index'], 1);
      expect(base64Decode(chunks[1]['data'] as String), [23]);
      expect(chunks.last, {
        'messages': [
          {'role': 'user', 'text': 'help'},
        ],
        'operate': false,
        'attachments': [id],
      });
    },
  );

  test(
    'invalid files and cancelled requests never start a conversation',
    () async {
      final server = _Server((_) => throw StateError('unexpected request'));
      final api = Xboard(adapter: server)..session = session;
      addTearDown(api.close);
      for (final turn in [
        request()..cancel(),
        request(files: [ChatAttachment('empty.txt', Uint8List(0))]),
        request(
          files: [
            ChatAttachment('oversize.txt', Uint8List(ChatAttachment.limit + 1)),
          ],
        ),
      ]) {
        await expectLater(
          api.chat(turn).drain<void>(),
          throwsA(isA<PanelFailure>()),
        );
      }
      expect(server.requests, isEmpty);
    },
  );

  test('rejected and truncated streams never report completion', () async {
    final replies = [
      ResponseBody.fromString(
        '{"status":"fail","message":"Quota"}',
        429,
        headers: _jsonHeaders,
      ),
      ResponseBody.fromString(
        'event: error\ndata: {"message":"Invalid"}\n\n',
        200,
      ),
      ResponseBody.fromString(
        'event: delta\ndata: {"text":"partial"}\n\n',
        200,
      ),
    ];
    final api = Xboard(adapter: _Server((_) => replies.removeAt(0)))
      ..session = session;
    addTearDown(api.close);
    for (final message in ['Quota', 'Invalid', null]) {
      await expectLater(
        api.chat(request()).drain<void>(),
        throwsA(
          isA<PanelFailure>().having((e) => e.message, 'message', message),
        ),
      );
    }
  });
}

void _routingEvents(PanelSession session) {
  test('only valid final IDs can acknowledge routing changes', () async {
    final api = Xboard(
      adapter: _Server(
        (_) => ResponseBody.fromString(
          'event: meta\ndata: {"action_id":"123456789abcdef123456789"}\n\n'
          'event: delta\ndata: {"text":"reply"}\n\n'
          'event: done\ndata: {"action_id":"invalid"}\n\n',
          200,
        ),
      ),
    )..session = session;
    addTearDown(api.close);
    final events = await api
        .chat(
          ChatRequest(
            version: '1.2.3',
            build: '4',
            operate: true,
            messages: const [
              {'role': 'user', 'text': 'help'},
            ],
          ),
        )
        .toList();
    expect(events, hasLength(3));
    expect(events.map((e) => e.actionId), everyElement(isNull));
  });
}
