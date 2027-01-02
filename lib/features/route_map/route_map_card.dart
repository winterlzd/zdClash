import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dot_map.dart';
import 'session.dart';
import 'world.dart';

class RouteMapCard extends ConsumerWidget {
  const RouteMapCard({
    super.key,
    required this.editing,
    required this.fade,
    required this.hints,
    required this.includeOverview,
    required this.badges,
  });

  final bool editing;
  final bool fade;
  final Map<String, List<String>> hints;
  final bool includeOverview;
  final Set<String> badges;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(currentProfileIdProvider);
    final groups = ref.watch(groupsProvider);
    final preview = profileId == null
        ? null
        : ref.watch(sourcePreviewProvider(profileId)).value;
    final groupNames = groups.map((g) => g.name).toSet();
    final nodes = <String>{
      if (preview != null)
        for (final proxy in preview.proxies) proxy.name,
      for (final group in groups)
        for (final proxy in group.all)
          if (!groupNames.contains(proxy.name)) proxy.name,
    };
    return FutureBuilder<World>(
      future: World.load,
      initialData: World.cached,
      builder: (context, snapshot) {
        final world = snapshot.data;
        if (world == null) return const AspectRatio(aspectRatio: 1.3);
        final regions = world.subscriptionRegions(
          nodes.isEmpty && includeOverview ? hints.keys : nodes,
          hints,
          badges,
        );
        return Consumer(
          builder: (context, ref, _) {
            final session = ref.watch(routeSessionProvider);
            return ListenableBuilder(
              listenable: session,
              builder: (context, _) => _RouteCard(
                key: ObjectKey(session),
                world: world,
                regions: regions,
                session: session,
                editing: editing,
                fade: fade,
              ),
            );
          },
        );
      },
    );
  }
}

class _RouteCard extends StatefulWidget {
  const _RouteCard({
    super.key,
    required this.world,
    required this.regions,
    required this.editing,
    required this.fade,
    required this.session,
  });

  final World world;
  final Set<String> regions;
  final bool editing;
  final bool fade;
  final RouteSession session;
  @override
  State<_RouteCard> createState() => _RouteCardState();
}

class _RouteCardState extends State<_RouteCard> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    final session = widget.session;
    final origin = session.origin;
    final exit = session.exit;
    final hops = session.hops;
    final trace = session.trace;
    final regions = widget.regions.toList()..sort();
    final caption = AppTextStyle.footnote
        .of(context)
        .copyWith(color: colors.onSurfaceVariant);
    final reached = hops.isNotEmpty && hops.last.ip == exit?.ip;
    final card = Card(
      inert: true,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const GlyphIcon(AppGlyphs.radar, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l.routeMap,
                  style: AppTextStyle.headline.of(context),
                ),
              ),
              Text('${l.panelRegions}  ${regions.length}', style: caption),
            ],
          ),
          const SizedBox(height: 8),
          DotMap(
            world: widget.world,
            regions: widget.regions,
            origin:
                session.start ??
                widget.world.regions[origin?.countryCode.toUpperCase()],
            exit:
                session.end ??
                widget.world.regions[exit?.countryCode.toUpperCase()],
            hops: List.of(hops),
            accent: colors.primary,
            land: colors.onSurface,
            editing: widget.editing,
          ),
          if (regions.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                regions.map((c) => '${c.countryFlagEmoji} $c').join('    '),
                style: caption,
              ),
            ),
          const SizedBox(height: 6),
          _controls(context, caption),
          if (session.failed)
            Text(l.traceUnavailable, style: caption)
          else if (trace == null && hops.isNotEmpty && !reached)
            Text(l.traceIncomplete, style: caption),
          if (session.ready && !expanded)
            Text('IP.SB · ${l.traceEstimate}', style: caption),
          if (expanded) ...[
            Text(l.traceDisclosure, style: caption),
            for (final row in [
              (l.traceDevice, origin?.ip ?? '—'),
              for (final hop in hops)
                (
                  '${hop.ttl}',
                  [
                    hop.ip ?? l.traceNoReply,
                    if (hop.place?.isNotEmpty == true) hop.place!,
                  ].join('   '),
                ),
              (l.panelExit, exit?.ip ?? '—'),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 74, child: Text(row.$1, style: caption)),
                    Expanded(
                      child: Text(
                        row.$2,
                        style: AppTextStyle.footnote.of(context),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
    if (expanded ||
        !widget.fade ||
        widget.editing ||
        MediaQuery.disableAnimationsOf(context)) {
      return card;
    }
    final position = Scrollable.of(context).position;
    final height = math.min(640.0, MediaQuery.sizeOf(context).width) / 2 + 112;
    return ListenableBuilder(
      listenable: position,
      builder: (context, child) => Opacity(
        opacity: 1 - (position.pixels / height).clamp(0.0, 1.0),
        child: child,
      ),
      child: card,
    );
  }

  Widget _controls(BuildContext context, TextStyle caption) {
    final l = context.appLocalizations;
    final session = widget.session;
    final origin = session.origin;
    final exit = session.exit;
    final hops = session.hops;
    final trace = session.trace;
    final label = session.loading
        ? l.loading
        : session.retry == null
        ? l.traceConnect
        : origin == null || exit == null
        ? l.retry
        : origin.ip == exit.ip
        ? l.direct
        : l.traceRoute;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (origin != null && exit != null)
          Text(
            '${origin.countryCode.toUpperCase()}  →  ${exit.countryCode.toUpperCase()}',
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
        if (trace != null)
          TextButton(
            onPressed: session.stop,
            child: Text('${l.stop} · ${hops.length}'),
          )
        else if (session.ready)
          TextButton(onPressed: session.run, child: Text(label))
        else if (!session.loading &&
            (origin == null || exit == null) &&
            session.retry != null)
          TextButton(onPressed: session.retry, child: Text(label))
        else
          Text(label, style: caption),
        if (expanded || hops.isNotEmpty)
          TextButton(
            onPressed: () => setState(() => expanded = !expanded),
            child: Text(expanded ? l.close : l.details('${hops.length}')),
          ),
      ],
    );
  }
}
