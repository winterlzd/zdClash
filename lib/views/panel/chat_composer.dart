part of 'panel.dart';

ButtonStyle _chipStyle(BuildContext context, {bool accent = false}) =>
    ButtonStyle.from(
      backgroundColor: accent
          ? context.colorScheme.primary.withValues(alpha: .13)
          : context.colorScheme.onSurface.withValues(alpha: .09),
      foregroundColor: accent
          ? context.colorScheme.primary
          : context.colorScheme.onSurface,
      minimumSize: const Size(0, 34),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      textStyle: AppTextStyle.footnote.of(context),
      tapTargetSize: TapTargetSize.shrinkWrap,
    );

extension _ChatComposer on _ChatState {
  void _toggle(_ChatMenu menu) =>
      _editDraft(() => _menu = _menu == menu ? null : menu);

  Widget _popup() {
    final colors = context.colorScheme;
    final effort = _menu == _ChatMenu.effort;
    final child = Padding(
      padding: EdgeInsets.all(effort ? 12 : 6),
      child: effort
          ? _ChatEffort(
              model: _config['model'] as String? ?? 'AI',
              levels: _levels,
              selected: _effort!,
              onChanged: _selectEffort,
            )
          : _tools(),
    );
    return Align(
      alignment: effort ? Alignment.bottomRight : Alignment.bottomLeft,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: SizedBox(
          width: effort ? 288 : 262,
          child: LiquidGlassScope.of(context)
              ? LiquidGlass(
                  style: LiquidGlassStyle.regular(colors),
                  borderRadius: AppRadius.lg,
                  child: child,
                )
              : DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: AppShape.lg,
                    color: SurfaceLevel.floatingOf(colors).colorOf(colors),
                    shadows: dockShadows(colors),
                  ),
                  child: child,
                ),
        ),
      ),
    );
  }

  Widget _tools() {
    Widget item(
      Glyph glyph,
      String label,
      VoidCallback action, {
      String? hint,
    }) => Card(
      onPressed: action,
      fill: const Color(0x00000000),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Row(
        spacing: 10,
        children: [
          GlyphIcon(glyph, size: 18),
          Expanded(
            child: Text(label, style: AppTextStyle.subheadline.of(context)),
          ),
          if (hint != null)
            Flexible(
              flex: 2,
              child: Text(
                hint,
                textAlign: TextAlign.end,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        item(AppGlyphs.photos, l.aiImage, () => _pick(true)),
        item(AppGlyphs.upload, l.aiFile, () => _pick(false), hint: '≤ 10 MiB'),
        if (_config['routing_available'] == true)
          item(
            _operate ? AppGlyphs.check : AppGlyphs.sliders,
            l.aiOperation,
            () => _editDraft(() {
              _operate = !_operate;
              _menu = null;
            }),
            hint: l.aiAllow,
          ),
        if (_undoId != null) item(AppGlyphs.undo, l.aiUndo, _undo),
      ],
    );
  }

  Widget _attachment(ChatAttachment file) {
    final image = RegExp(
      r'\.(png|jpe?g|webp|gif)$',
      caseSensitive: false,
    ).hasMatch(file.name);
    const icon = GlyphIcon(AppGlyphs.rules, size: 18);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: AppShape.md,
        color: context.colorScheme.onSurface.withValues(alpha: .09),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, top: 5, bottom: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (image)
              ClipRSuperellipse(
                borderRadius: AppRadius.sm,
                child: Image.memory(
                  file.bytes,
                  width: 35,
                  height: 35,
                  cacheWidth: 96,
                  cacheHeight: 96,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => icon,
                ),
              )
            else
              icon,
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.caption1.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    Text(
                      _bytes(file.bytes.length),
                      style: AppTextStyle.caption2.of(context),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: '${l.remove} ${file.name}',
              icon: const GlyphIcon(AppGlyphs.close, size: 14),
              onPressed: _busy
                  ? null
                  : () => _editDraft(() => _files.remove(file)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _draft(double maxHeight) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: maxHeight),
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (_operate)
            TextButton.icon(
              style: _chipStyle(context, accent: true),
              onPressed: _busy
                  ? null
                  : () => _editDraft(() => _operate = false),
              icon: const GlyphIcon(AppGlyphs.close, size: 12),
              label: Text('${l.aiOperation} · ${l.aiAllow}'),
            ),
          for (final file in _files) _attachment(file),
          if (_files.isNotEmpty)
            Text(
              l.aiPrivacy,
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    ),
  );

  Widget _composer(bool enabled, double draftHeight) {
    final colors = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final active = enabled && !_busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_operate || _files.isNotEmpty) _draft(draftHeight),
          GooSurface(
            glass: glass ? LiquidGlassStyle.pill(colors) : null,
            color: SurfaceLevel.floatingOf(colors).colorOf(colors),
            shadows: glass ? const [] : dockShadows(colors),
            child: GooPane(
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Row(
                  spacing: 4,
                  children: [
                    IconButton(
                      tooltip: _menu == null ? l.add : l.close,
                      icon: AnimatedRotation(
                        turns: _menu == null ? 0 : .125,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: const GlyphIcon(AppGlyphs.add),
                      ),
                      onPressed: active
                          ? () => _menu == null
                                ? _toggle(_ChatMenu.tools)
                                : _dismiss()
                          : null,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        enabled: active,
                        maxLines: 3,
                        minLines: 1,
                        onTap: _dismiss,
                        enableIMEPersonalizedLearning: false,
                        textInputAction: TextInputAction.send,
                        decoration: InputDecoration.collapsed(
                          hintText: l.aiAsk,
                          filled: false,
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    if (_levels.length > 1)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 100),
                        child: TextButton(
                          style: _chipStyle(context),
                          onPressed: active
                              ? () => _toggle(_ChatMenu.effort)
                              : null,
                          child: Text(
                            _effortLabel(l, _effort!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    IconButton.filled(
                      key: ValueKey(active),
                      tooltip: l.send,
                      icon: const GlyphIcon(AppGlyphs.arrowUp, fill: 1),
                      style: ButtonStyle.from(
                        backgroundColor: colors.onSurface,
                        foregroundColor: colors.surface,
                      ),
                      onPressed: active ? _send : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
