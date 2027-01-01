part of 'panel.dart';

class _Chat extends StatefulWidget {
  const _Chat({
    super.key,
    required this.panel,
    required this.messages,
    required this.viewRules,
  });
  final UserPanel panel;
  final List<_ChatMessage> messages;
  final VoidCallback viewRules;
  @override
  State<_Chat> createState() => _ChatState();
}

enum _ChatMenu { tools, effort }

class _ChatState extends State<_Chat> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  late final ScrollController _scroll;
  final _updates = ValueNotifier(0);
  final _files = <ChatAttachment>[];
  List<_ChatMessage> get _messages => widget.messages;
  Xboard get _api => widget.panel.api;
  AppLocalizations get l => context.appLocalizations;
  ChatRequest? _request;
  bool _busy = false;
  bool _operate = false;
  _ChatMenu? _menu;
  PanelData _config = {};
  List<String> _levels = const [];
  String? _effort;
  String? _undoId;
  String? get _preferenceKey {
    final id = widget.panel.account.user['id'];
    return id == null ? null : 'zd.ai.effort.$id';
  }

  @override
  void initState() {
    super.initState();
    _scroll = sheetScrollController(context);
    unawaited(_loadConfig());
  }

  Future<void> _loadConfig() async {
    try {
      final config = panelMap(await _api.get('ai/config'));
      if (!mounted) return;
      final available = config['reasoning_levels'];
      final levels = [
        for (final level in const ['none', 'low', 'medium', 'high', 'xhigh'])
          if (available is List && available.contains(level)) level,
      ];
      final fallback = config['default_reasoning_effort'];
      setState(() {
        _config = config;
        _undoId = config['routing_undo'] as String?;
        _levels = levels;
        _effort = levels.contains(fallback)
            ? fallback as String
            : levels.firstOrNull;
      });
      if (_preferenceKey case final key?) {
        final saved = (await SharedPreferences.getInstance()).getString(key);
        if (mounted && _menu == null && !_busy && levels.contains(saved)) {
          setState(() => _effort = saved);
        }
      }
    } catch (error) {
      if (mounted && _config.isEmpty) {
        dialogs.showBanner(
          panelError(context, error),
          level: BannerLevel.error,
        );
      }
    }
  }

  Future<void> _selectEffort(String value) async {
    setState(() => _effort = value);
    if (_preferenceKey case final key?) {
      try {
        await (await SharedPreferences.getInstance()).setString(key, value);
      } catch (_) {
        // The current chat can still use the selected level without storage.
      }
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    if (_messages.lastOrNull case final reply? when reply.streaming) {
      reply.streaming = false;
      if (reply.text.trim().isEmpty ||
          _request?.operate == true && reply.actionId == null) {
        _messages.removeRange(_messages.length - 2, _messages.length);
      }
    }
    _updates.dispose();
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _menu = null;
    });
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

  Future<void> clear() => _run(() async {
    await _api.request('ai/clear', body: {});
    if (mounted) {
      _messages.clear();
      _operate = false;
    }
  });

  Future<void> _undo() => _run(() async {
    final id = _undoId;
    if (id == null) return;
    final response = await _api.request('ai/routing/undo', body: {'id': id});
    if (!mounted) return;
    final result = panelMap(response['data']);
    setState(() {
      _undoId = result['id'] as String?;
      for (final m in _messages) {
        if (m.actionId == id) m.undone = true;
      }
    });
    dialogs.showBanner(result['message'] as String? ?? l.done);
    await widget.panel.refresh();
  });

  Future<void> _pick(bool image) => _run(() async {
    final picked = await FilePicker.pickFiles(
      type: image ? FileType.image : FileType.any,
    );
    if (!mounted || picked.isEmpty) return;
    final error = PanelFailure(l.aiFileLimit);
    if (picked.length + _files.length > ChatAttachment.count) throw error;
    final files = <ChatAttachment>[];
    var left =
        ChatAttachment.limit - _files.fold(0, (n, f) => n + f.bytes.length);
    for (final file in picked) {
      if ((await file.length() ?? 0) > left) throw error;
      final data = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (!mounted) return;
        left -= chunk.length;
        if (left < 0) throw error;
        data.add(chunk);
      }
      if (data.isEmpty) throw error;
      files.add(ChatAttachment(file.name, data.takeBytes()));
    }
    if (mounted) _files.addAll(files);
  });

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty && (_files.isEmpty || _operate)) return;
    await _run(() async {
      final info = globalState.packageInfo;
      final user = _ChatMessage(
        mine: true,
        text: text.isEmpty ? l.aiAnalyzeFiles : text,
        operate: _operate,
        names: [for (final f in _files) f.name],
      );
      final answer = _ChatMessage(
        mine: false,
        model: _config['model'] as String?,
        effort: _effort,
      )..streaming = true;
      _messages.add(user);
      final request = ChatRequest(
        messages: [
          for (final m in _messages.skip(math.max(0, _messages.length - 24)))
            {'role': m.mine ? 'user' : 'model', 'text': m.text},
        ],
        version: installedVersionName(info.version),
        build: info.buildNumber,
        includeContext: _config['include_user_context'] == true,
        effort: _effort,
        operate: _operate,
        files: List.of(_files),
      );
      _request = request;
      _messages.add(answer);
      _files.clear();
      _operate = false;
      _input.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      try {
        await for (final event in _api.chat(request)) {
          if (!mounted) return;
          answer.append(event);
          _updates.value++;
        }
        if (!mounted) return;
        if (answer.text.trim().isEmpty) {
          if (answer.actionId == null) throw const PanelFailure();
          answer.append(ChatEvent(text: l.done));
        }
      } catch (_) {
        if (mounted && (answer.text.trim().isEmpty || request.operate)) {
          _messages.removeRange(_messages.length - 2, _messages.length);
          _input.text = text;
          _files.addAll(request.files);
        }
        rethrow;
      } finally {
        answer.streaming = false;
        _request = null;
      }
      if (answer.actionId case final id?) {
        setState(() => _undoId = id);
        await widget.panel.refresh();
      }
    });
  }

  Widget _welcome(bool enabled) {
    final prompts = _config['quick_prompts'];
    final message = enabled
        ? _config['welcome_message']?.toString()
        : l.disabled;
    final colors = context.colorScheme;
    final content = Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (_config['model'] case final String model)
            DecoratedBox(
              decoration: ShapeDecoration(
                shape: AppShape.full,
                color: colors.primary.withValues(alpha: .12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    GlyphIcon(
                      AppGlyphs.sparkle,
                      size: 12,
                      fill: 1,
                      color: colors.primary,
                    ),
                    Flexible(
                      child: Text(
                        model,
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: colors.primary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Text(
            l.panelAssistant,
            style: AppTextStyle.headline.of(context, emphasized: true),
          ),
          if (message != null && message.isNotEmpty)
            Text(
              message.replaceAll(
                RegExp(r'Google\s+(?=AI\b)', caseSensitive: false),
                '',
              ),
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: colors.onSurfaceVariant),
            ),
          if (enabled && prompts is List)
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final text in prompts.whereType<String>().take(8))
                  TextButton(
                    style: _chipStyle(context),
                    onPressed: () {
                      _input.value = TextEditingValue(
                        text: text,
                        selection: TextSelection.collapsed(offset: text.length),
                      );
                      _focus.requestFocus();
                    },
                    child: Text(text),
                  ),
              ],
            ),
        ],
      ),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: LiquidGlassScope.of(context)
              ? LiquidGlass(
                  style: LiquidGlassStyle.regular(colors),
                  borderRadius: AppRadius.lg,
                  child: content,
                )
              : Card(inert: true, padding: EdgeInsets.zero, child: content),
        ),
      ),
    );
  }

  Widget _bubble(BuildContext context, int index) {
    final message = _messages[_messages.length - 1 - index];
    Widget bubble() => _ChatBubble(
      key: ObjectKey(message),
      message: message,
      viewRules: widget.viewRules,
      undo: !_busy && _undoId == message.actionId ? _undo : null,
    );
    return message.streaming
        ? ListenableBuilder(listenable: _updates, builder: (_, _) => bubble())
        : bubble();
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        _config['enabled'] != false && _config['configured'] != false;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_messages.isEmpty)
                      _welcome(enabled)
                    else
                      PrismListView(
                        reverse: true,
                        controller: _scroll,
                        padding: const EdgeInsets.all(16),
                        gap: 12,
                        itemCount: _messages.length,
                        itemBuilder: _bubble,
                      ),
                    if (_menu != null) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _dismiss,
                      ),
                      _popup(),
                    ],
                  ],
                ),
              ),
              _composer(enabled, math.min(150, box.maxHeight * .4)),
            ],
          ),
        ),
      ),
    );
  }

  void _dismiss() {
    if (_menu != null) setState(() => _menu = null);
  }

  void _editDraft(VoidCallback edit) => setState(edit);
}
