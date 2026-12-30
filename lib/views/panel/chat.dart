part of 'panel.dart';

class _Chat extends StatefulWidget {
  const _Chat({required this.api, required this.messages});
  final Xboard api;
  final List<PanelData> messages;
  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final _input = TextEditingController();
  List<PanelData> get _messages => widget.messages;
  bool _busy = false;
  PanelData _config = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadConfig());
  }

  Future<void> _loadConfig() async {
    try {
      final config = panelMap(await widget.api.get('ai/config'));
      if (mounted) setState(() => _config = config);
    } on PanelFailure {
      return;
    }
  }

  @override
  void dispose() {
    if (_messages.lastOrNull?['text'] == '') _messages.removeLast();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send({bool clear = false}) async {
    final text = _input.text.trim();
    if (_busy || (!clear && text.isEmpty)) return;
    setState(() => _busy = true);
    try {
      if (clear) {
        await widget.api.request('ai/clear', body: {});
        if (!mounted) return;
        _messages.clear();
        return;
      }
      _input.clear();
      _messages.add({'role': 'user', 'text': text});
      final answer = widget.api.chat(List.of(_messages));
      final message = <String, dynamic>{'role': 'model', 'text': ''};
      _messages.add(message);
      await for (final part in answer) {
        if (!mounted) return;
        setState(() => message['text'] = '${message['text']}$part');
      }
      if (message['text'] == '') throw const PanelFailure();
    } catch (error) {
      if (!mounted) return;
      if (!clear && _messages.last['text'] == '') {
        _messages.removeLast();
        _messages.removeLast();
        _input.text = text;
      }
      dialogs.showBanner(panelError(context, error), level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final name = '${_config['assistant_name'] ?? l.panelAssistant}';
    final enabled =
        _config['enabled'] != false && _config['configured'] != false;
    final prompts = _config['quick_prompts'];
    return Column(
      children: [
        Expanded(
          child: _messages.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: _Box(
                      name,
                      detail: enabled
                          ? _config['welcome_message']?.toString()
                          : l.disabled,
                      actions: [
                        if (enabled && prompts is List)
                          for (final text in prompts.whereType<String>())
                            TextButton(
                              onPressed: () => _input.text = text,
                              child: Text(text),
                            ),
                      ],
                    ),
                  ),
                )
              : PrismListView(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  gap: 10,
                  itemCount: _messages.length,
                  itemBuilder: (_, index) {
                    final message = _messages[_messages.length - 1 - index];
                    return _Box(
                      message['role'] == 'model' ? name : l.account,
                      content: SelectableText(message['text'] as String),
                    );
                  },
                ),
        ),
        if (_busy) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              IconButton(
                tooltip: l.delete,
                icon: const GlyphIcon(AppGlyphs.delete),
                onPressed: _busy ? null : () => _send(clear: true),
              ),
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: enabled && !_busy,
                  decoration: InputDecoration(hintText: l.panelMessage),
                  onSubmitted: (_) => _send(),
                ),
              ),
              IconButton(
                tooltip: l.send,
                icon: const GlyphIcon(AppGlyphs.send),
                onPressed: _busy || !enabled ? null : _send,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
