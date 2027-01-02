part of 'panel.dart';

class _Docs extends StatefulWidget {
  const _Docs({required this.data, required this.go});

  final dynamic data;
  final _Go go;

  @override
  State<_Docs> createState() => _DocsState();
}

class _DocsState extends State<_Docs> {
  String _query = '';
  String? _category;
  ScrollController? _indexScroll;

  @override
  void dispose() {
    _indexScroll?.dispose();
    super.dispose();
  }

  // Xboard versions return either a category index or a flat article list.
  Map<String, List<PanelData>> _groups(String fallback) {
    final data = widget.data;
    final raw = data is PanelData ? data : <String, dynamic>{'': data};
    final result = <String, List<PanelData>>{};
    for (final group in raw.entries) {
      for (final doc in panelRows(group.value)) {
        if (doc['id'] == null || doc['title'] == null) continue;
        final name = group.key.trim().isEmpty
            ? '${doc['category'] ?? ''}'.trim()
            : group.key.trim();
        (result[name.isEmpty ? fallback : name] ??= []).add(doc);
      }
    }
    return result;
  }

  Widget _index(Map<String, List<PanelData>> groups, bool wide) {
    final entries = <String?, int>{
      null: groups.values.fold<int>(0, (sum, rows) => sum + rows.length),
      for (final e in groups.entries) e.key: e.value.length,
    }.entries.toList();
    Widget item(int i) {
      final key = entries[i].key;
      final selected = key == _category;
      return Card(
        isSelected: selected,
        fillsSelection: true,
        onPressed: () => setState(() => _category = key),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Text(
                key ?? context.appLocalizations.connectionsAll,
                style: AppTextStyle.subheadline.of(
                  context,
                  emphasized: selected,
                ),
                maxLines: wide ? 2 : 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '${entries[i].value}',
              style: AppTextStyle.footnote.of(context),
            ),
          ],
        ),
      );
    }

    if (wide) {
      return SizedBox(
        width: 222,
        child: PrismListView(
          controller: _indexScroll ??= sheetScrollController(context),
          padding: EdgeInsets.only(bottom: context.bottomInset + 16),
          itemCount: entries.length,
          gap: 6,
          itemBuilder: (_, index) => item(index),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 6,
        children: [
          for (var i = 0; i < entries.length; i++)
            SizedBox(width: 140, child: item(i)),
        ],
      ),
    );
  }

  Widget _article(PanelData doc, bool wide) {
    final date = doc['updated_at'];
    final caption = date == null
        ? null
        : Text(
            _date(date),
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          );
    return Card(
      onPressed: () => widget.go(_Page.article, '${doc['id']}'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        spacing: 12,
        children: [
          GlyphIcon(
            AppGlyphs.rules,
            size: 20,
            color: context.colorScheme.primary,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text('${doc['title']}', style: AppTextStyle.body.of(context)),
                if (!wide && caption != null) caption,
              ],
            ),
          ),
          if (wide && caption != null) caption,
          const GlyphIcon(AppGlyphs.chevronForward, size: 16),
        ],
      ),
    );
  }

  Widget _articles(Map<String, List<PanelData>> groups, bool wide) {
    final rows = <Object>[];
    for (final group in groups.entries) {
      if (_category != null && group.key != _category) continue;
      final filtered = group.value
          .where(
            (doc) =>
                '${group.key} ${doc['title']}'.toLowerCase().contains(_query),
          )
          .toList();
      if (filtered.isNotEmpty) rows.addAll([group.key, ...filtered]);
    }
    if (rows.isEmpty) {
      return Center(child: Text(context.appLocalizations.noData));
    }
    return PrismListView(
      key: ValueKey((_category, _query)),
      padding: EdgeInsets.only(bottom: context.bottomInset + 16),
      itemCount: rows.length,
      gap: 6,
      itemBuilder: (_, index) {
        final row = rows[index];
        if (row is PanelData) return _article(row, wide);
        return Padding(
          padding: EdgeInsets.fromLTRB(4, index == 0 ? 4 : 16, 4, 6),
          child: Text('$row', style: AppTextStyle.title3.of(context)),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final groups = _groups(l.other);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = _wide(context, box);
              return Column(
                spacing: 16,
                children: [
                  TextField(
                    decoration: InputDecoration(hintText: l.search),
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                  ),
                  if (!wide && groups.length > 1) _index(groups, false),
                  Expanded(
                    child: Row(
                      spacing: 24,
                      children: [
                        if (wide && groups.length > 1) _index(groups, true),
                        Expanded(child: _articles(groups, wide)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
