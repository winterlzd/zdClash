part of 'panel.dart';

class _Article extends StatefulWidget {
  const _Article({
    required this.title,
    required this.body,
    required this.origin,
    required this.open,
  });
  final String title;
  final String body;
  final Uri origin;
  final ValueChanged<String> open;

  @override
  State<_Article> createState() => _ArticleState();
}

class _ArticleState extends State<_Article> {
  late final _blocks = _parse();

  List<md.Node> _parse() {
    final body = widget.body.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '').trim();
    final html = RegExp(
      r'^<(p|div|h[1-6]|ul|ol|section|article)\b',
      caseSensitive: false,
    ).hasMatch(body);
    return md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parse(html ? _plain(body) : body);
  }

  Uri? _url(String? value) {
    if (value == null || value.isEmpty) return null;
    final ref = Uri.tryParse(value);
    if (ref == null) return null;
    final uri = widget.origin.resolveUri(ref);
    return uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty
        ? uri
        : null;
  }

  InlineSpan _inline(md.Node node) {
    if (node is! md.Element) return TextSpan(text: node.textContent);
    final children = node.children ?? const <md.Node>[];
    final colors = context.colorScheme;
    if (node.tag == 'br') return const TextSpan(text: '\n');
    if (node.tag == 'img') {
      final url = _url(node.attributes['src']);
      final alt = node.attributes['alt'] ?? '';
      if (url == null) return TextSpan(text: alt);
      return WidgetSpan(
        child: Image.network(
          url.toString(),
          semanticLabel: alt,
          cacheWidth: 1000,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Text(alt),
        ),
      );
    }
    if ((node.tag, _url(node.attributes['href'])) case ('a', final Uri uri)) {
      return WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Semantics(
          link: true,
          child: GestureDetector(
            onTap: () => widget.open(uri.toString()),
            child: Text.rich(
              TextSpan(children: children.map(_inline).toList()),
              style: TextStyle(
                color: colors.primary,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
      );
    }
    final style = switch (node.tag) {
      'strong' || 'th' => AppTextStyle.emphasis,
      'em' => const TextStyle(fontStyle: FontStyle.italic),
      'del' => const TextStyle(decoration: TextDecoration.lineThrough),
      'code' => TextStyle(
        fontFamily: 'monospace',
        backgroundColor: colors.surfaceContainerHigh,
      ),
      _ => null,
    };
    return TextSpan(style: style, children: children.map(_inline).toList());
  }

  Widget _block(md.Node node) {
    final body = AppTextStyle.body.of(context);
    if (node is! md.Element) return Text(node.textContent, style: body);
    final children = node.children ?? const <md.Node>[];
    switch (node.tag) {
      case 'hr':
        return const Divider();
      case 'blockquote':
        return Card(
          inert: true,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: children.map(_block).toList(),
          ),
        );
      case 'pre':
        return Card(
          inert: true,
          padding: const EdgeInsets.all(14),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              node.textContent.trimRight(),
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(fontFamily: 'monospace'),
            ),
          ),
        );
      case 'ol':
      case 'ul':
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        return Column(
          spacing: 8,
          children: [
            for (final (i, li) in children.whereType<md.Element>().indexed)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(node.tag == 'ol' ? '${start + i}.' : '•', style: body),
                  Expanded(child: _listItem(li)),
                ],
              ),
          ],
        );
      case 'table':
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            children: [
              for (final section in children.whereType<md.Element>())
                for (final row
                    in (section.children ?? const <md.Node>[])
                        .whereType<md.Element>())
                  TableRow(
                    children: [
                      for (final cell in row.children ?? const <md.Node>[])
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 6,
                            horizontal: 12,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Text.rich(_inline(cell), style: body),
                          ),
                        ),
                    ],
                  ),
            ],
          ),
        );
      default:
        final style = switch (node.tag) {
          'h1' => AppTextStyle.title1,
          'h2' => AppTextStyle.title2,
          'h3' => AppTextStyle.title3,
          'h4' || 'h5' || 'h6' => AppTextStyle.headline,
          _ => AppTextStyle.body,
        };
        return Text.rich(_inline(node), style: style.of(context));
    }
  }

  Widget _listItem(md.Element item) {
    final nodes = item.children ?? const <md.Node>[];
    final parts = <Widget>[];
    final line = <InlineSpan>[];
    void flush() {
      if (line.isEmpty) return;
      parts.add(
        Text.rich(
          TextSpan(children: line.toList()),
          style: AppTextStyle.body.of(context),
        ),
      );
      line.clear();
    }

    for (final n in nodes) {
      if (n is md.Element &&
          const {'p', 'ol', 'ul', 'pre', 'blockquote'}.contains(n.tag)) {
        flush();
        parts.add(_block(n));
      } else {
        line.add(_inline(n));
      }
    }
    flush();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: parts,
    );
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 800),
      child: SelectionArea(
        child: PrismListView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 32 + context.bottomInset),
          gap: 16,
          itemCount: _blocks.length + 1,
          itemBuilder: (_, i) => i == 0
              ? Text(widget.title, style: AppTextStyle.title1.of(context))
              : _block(_blocks[i - 1]),
        ),
      ),
    ),
  );
}
