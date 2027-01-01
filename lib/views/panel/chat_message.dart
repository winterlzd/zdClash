part of 'panel.dart';

class _ChatMessage {
  _ChatMessage({
    required this.mine,
    String text = '',
    this.model,
    this.effort,
    this.operate = false,
    this.names = const [],
  }) : _body = StringBuffer(text);
  final bool mine;
  final bool operate;
  final List<String> names;
  final StringBuffer _body;
  final _summary = StringBuffer();
  String get text => _body.toString();
  String get summary => _summary.toString().trim();
  String? model;
  String? effort;
  String? actionId;
  bool streaming = false;
  bool undone = false;
  bool? expanded;

  void append(ChatEvent event) {
    if (_body.isEmpty && event.text.isNotEmpty) expanded = false;
    _body.write(event.text);
    _summary.write(event.summary);
    model = event.model ?? model;
    effort = event.effort ?? effort;
    actionId = event.actionId ?? actionId;
  }
}

class _ChatBubble extends StatefulWidget {
  const _ChatBubble({
    super.key,
    required this.message,
    required this.viewRules,
    required this.undo,
  });
  final _ChatMessage message;
  final VoidCallback viewRules;
  final VoidCallback? undo;

  @override
  State<_ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<_ChatBubble> {
  Widget _reasoning(String summary) {
    final m = widget.message;
    final l = context.appLocalizations;
    final thinking = m.streaming && m.text.isEmpty;
    final expanded = m.expanded ?? thinking;
    final caption = thinking ? l.aiThinking : l.aiSummary;
    final level = _levelName(l, m.effort);
    final label = level.isEmpty ? caption : '$caption · $level';
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 250);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          expanded: expanded,
          child: TextButton.icon(
            style: ButtonStyle.from(
              minimumSize: const Size(0, 32),
              padding: EdgeInsets.zero,
              tapTargetSize: TapTargetSize.shrinkWrap,
              textStyle: AppTextStyle.footnote.of(context, emphasized: true),
            ),
            icon: AnimatedRotation(
              turns: expanded ? 0 : -.25,
              duration: duration,
              child: const GlyphIcon(AppGlyphs.chevronDown, size: 12),
            ),
            onPressed: () => setState(() => m.expanded = !expanded),
            label: Text(label),
          ),
        ),
        AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SelectableText(
                    summary,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: context.colorScheme.onSurfaceVariant),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final colors = context.colorScheme;
    final l = context.appLocalizations;
    final text = m.text;
    final summary = m.summary;
    final label = AppTextStyle.caption1
        .of(context)
        .copyWith(color: colors.onPrimary);
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: m.mine ? .84 : .96,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: m.mine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Card(
              inert: true,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              fill: m.mine ? colors.primary : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (m.operate)
                    Text('${l.aiOperation} · ${l.panelStudio}', style: label),
                  for (final name in m.names) Text(name, style: label),
                  if (summary.isNotEmpty) _reasoning(summary),
                  if (text.isNotEmpty)
                    SelectableText(
                      text,
                      style: AppTextStyle.body
                          .of(context)
                          .copyWith(
                            color: m.mine ? colors.onPrimary : colors.onSurface,
                          ),
                    )
                  else if (summary.isEmpty)
                    const RepaintBoundary(child: LinearProgressIndicator()),
                ],
              ),
            ),
            if (m.actionId != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      style: _chipStyle(context),
                      onPressed: widget.viewRules,
                      child: Text(l.aiView),
                    ),
                    if (m.undone)
                      Text(l.aiUndone, style: AppTextStyle.footnote.of(context))
                    else if (widget.undo != null)
                      TextButton(
                        style: _chipStyle(context),
                        onPressed: widget.undo,
                        child: Text(l.aiUndo),
                      ),
                  ],
                ),
              ),
            if (!m.mine)
              Row(
                children: [
                  Flexible(
                    child: Text(
                      m.model ?? l.panelAssistant,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                  if (!m.streaming && text.isNotEmpty)
                    IconButton(
                      tooltip: l.copy,
                      icon: const GlyphIcon(AppGlyphs.copy, size: 15),
                      onPressed: () => dialogs.copy(text),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
