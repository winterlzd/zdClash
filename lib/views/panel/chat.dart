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
    _focus.dispose();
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

  Widget _welcome(String name, bool enabled) {
    final l = context.appLocalizations;
    final prompts = _config['quick_prompts'];
    final message = enabled
        ? _config['welcome_message']?.toString()
        : l.disabled;
    final colors = context.colorScheme;
    final content = Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          GlyphIcon(
            AppGlyphs.sparkle,
            fill: 1,
            size: 48,
            color: colors.primary,
          ),
          Text(
            name,
            style: AppTextStyle.title2.of(context, emphasized: true),
            textAlign: TextAlign.center,
          ),
          if (message != null && message.isNotEmpty)
            Text(message, textAlign: TextAlign.center),
          if (enabled && prompts is List && prompts.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final text in prompts.whereType<String>())
                  TextButton(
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
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 88),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: LiquidGlassScope.of(context)
              ? LiquidGlass(
                  style: LiquidGlassStyle.regular(colors),
                  borderRadius: AppRadius.xxl,
                  child: content,
                )
              : Card(inert: true, padding: EdgeInsets.zero, child: content),
        ),
      ),
    );
  }

  final _focus = FocusNode();

  Widget _bubble(BuildContext context, int index) {
    final message = _messages[_messages.length - 1 - index];
    final mine = message['role'] == 'user';
    final text = message['text'] as String;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: mine ? .83 : .94,
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Card(
            inert: true,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            fill: mine ? context.colorScheme.primary : null,
            child: text.isEmpty
                ? const LinearProgressIndicator()
                : SelectableText(
                    text,
                    style: AppTextStyle.body
                        .of(context)
                        .copyWith(
                          color: mine
                              ? context.colorScheme.onPrimary
                              : context.colorScheme.onSurface,
                        ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _composer(bool enabled) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    return LiquidGlassGroup(
      child: TonalButtonTheme(
        glass: glass,
        child: Row(
          spacing: 8,
          children: [
            IconButton(
              tooltip: l.delete,
              icon: const GlyphIcon(AppGlyphs.delete),
              onPressed: _busy ? null : () => _send(clear: true),
            ),
            Expanded(
              child: GooSurface(
                glass: glass ? LiquidGlassStyle.pill(colors) : null,
                color: SurfaceLevel.floatingOf(colors).colorOf(colors),
                shadows: glass ? const [] : dockShadows(colors),
                child: GooPane(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: SizedBox(
                      height: 50,
                      child: Center(
                        child: TextField(
                          controller: _input,
                          focusNode: _focus,
                          enabled: enabled && !_busy,
                          decoration: InputDecoration.collapsed(
                            hintText: l.panelMessage,
                            filled: false,
                          ),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton.filled(
              tooltip: l.send,
              icon: const GlyphIcon(AppGlyphs.send, fill: 1),
              onPressed: _busy || !enabled ? null : _send,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name =
        '${_config['assistant_name'] ?? context.appLocalizations.panelAssistant}';
    final enabled =
        _config['enabled'] != false && _config['configured'] != false;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_messages.isEmpty)
              _welcome(name, enabled)
            else
              PrismListView(
                reverse: true,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
                gap: 12,
                itemCount: _messages.length,
                itemBuilder: _bubble,
              ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: _composer(enabled),
            ),
          ],
        ),
      ),
    );
  }
}
