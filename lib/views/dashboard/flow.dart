import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'edit.dart';
import 'flow_layout.dart';
import 'grid.dart';
import 'layout.dart';
import 'status_settings.dart';
import 'style.dart';
import 'widget_registry.dart';

part 'flow_motion.dart';

// The iOS home screen's: Home screen edit mode in .agents/ios-measurements.md.
const _touchLiftDelay = Duration(milliseconds: 100);
const _makeWayDelay = Duration(milliseconds: 150);
const _makeWaySpring = SpringDescription(
  mass: 1,
  stiffness: 168.21,
  damping: 22.05,
);
const _roomWait = Duration(milliseconds: 260);
const _presenceDuration = Duration(milliseconds: 200);
const _liftDuration = Duration(milliseconds: 200);
const _collapseDuration = Duration(milliseconds: 250);
const _appearScale = 0.92;
const _addableTop = 14.0;
// A card a row wide sways less, so its ends travel no further than a phone
// card's.
const _wideCardSway = 0.5;
const _directDragKinds = {PointerDeviceKind.mouse, PointerDeviceKind.trackpad};

// The pace Flutter's own reorderable lists scroll at.
const _autoScrollVelocity = 50.0;

/// The saved cards, in one column as tall as each card's content or in two of
/// fixed rows. An edit keeps them where they stand: each sways, a removable
/// one wears a remove badge, and a held card drags to a new place while the
/// others close up around the room it leaves.
class DashboardFlow extends ConsumerWidget {
  const DashboardFlow({
    super.key,
    required this.platform,
    required this.widgets,
    required this.twoColumns,
    required this.gap,
    required this.editing,
    required this.revealPadding,
    required this.cardBuilder,
    required this.onDone,
  });

  final SupportPlatform platform;
  final List<DashboardWidget> widgets;
  final bool twoColumns;
  final double gap;
  final bool editing;

  /// What floats over the viewport's edges, kept clear of an added card.
  final EdgeInsets revealPadding;

  /// The card under a key that lasts, so it keeps its state as it moves.
  final Widget Function(DashboardWidget widget, {required bool editing})
  cardBuilder;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final heights = twoColumns ? DashboardRowHeights.of(context) : null;
    final density = DashboardDensityScope.of(context);
    return DashboardCardFlow<DashboardWidget>(
      widgets: widgets,
      available: DashboardWidget.values.where(
        (item) => item.platforms.contains(platform),
      ),
      grid: heights == null
          ? null
          : (
              rows: dashboardFlowRows,
              fillsRow: (card) => card.fillsRow,
              heightOf: (card) =>
                  card.gridRowHeight(heights) + DashboardEditBadge.overhang,
              shape: (card) => card.gridShape(density),
            ),
      gap: gap,
      editing: editing,
      revealPadding: revealPadding,
      cardBuilder: cardBuilder,
      removable: (card) => card.removable,
      label: (card) => card.label(context),
      addRow: (card, add) => DashboardEditRow(item: card, onAdd: add),
      settings: (card) => switch (card) {
        DashboardWidget.currentOutbound => const StatusSettingsBadge(),
        DashboardWidget.memoryInfo when platform != SupportPlatform.Android =>
          const MemorySettingsBadge(),
        _ => null,
      },
      onDone: onDone,
      onChanged: (shown) => ref
          .read(appSettingProvider.notifier)
          .update(
            (state) => state.copyWith(
              dashboardWidgets: dashboardWidgetsKeeping(
                state.dashboardWidgets,
                shown,
                platform,
              ),
            ),
          ),
    );
  }
}

class DashboardCardFlow<T extends Enum> extends StatefulWidget {
  const DashboardCardFlow({
    super.key,
    required this.widgets,
    required this.available,
    this.grid,
    this.divider,
    required this.gap,
    required this.editing,
    required this.revealPadding,
    required this.cardBuilder,
    required this.removable,
    required this.label,
    required this.addRow,
    required this.settings,
    required this.onDone,
    required this.onChanged,
  }) : assert(grid == null || divider == null);

  final List<T> widgets;
  final Iterable<T> available;
  final DashboardGrid<T>? grid;
  final T? divider;
  final double gap;
  final bool editing;
  final EdgeInsets revealPadding;
  final Widget Function(T, {required bool editing}) cardBuilder;
  final bool Function(T) removable;
  final String Function(T) label;
  final Widget Function(T, VoidCallback) addRow;
  final Widget? Function(T) settings;
  final VoidCallback onDone;
  final ValueChanged<List<T>> onChanged;
  bool get twoColumns => grid != null || divider != null;

  @override
  State<DashboardCardFlow<T>> createState() => _DashboardFlowState<T>();
}

class _DashboardFlowState<T extends Enum> extends State<DashboardCardFlow<T>>
    with TickerProviderStateMixin {
  late final _sway = AnimationController(
    vsync: this,
    duration: DashboardEditSway.loop,
  );
  late final _move = AnimationController.unbounded(vsync: this, value: 1);
  late final _mouseDrag = ImmediateMultiDragGestureRecognizer(debugOwner: this)
    ..onStart = _lift;
  late final _touchDrag = DelayedMultiDragGestureRecognizer(
    delay: _touchLiftDelay,
    debugOwner: this,
  )..onStart = _lift;
  final _flow = GlobalKey();
  final _heldOffset = ValueNotifier(Offset.zero);

  late var _cards = widget.widgets;
  final _leaving = <T>{};
  final _entering = <T>{};
  final _collapsing = <T>{};

  /// Counts the changes of order the cards travel for, where any other
  /// change of place, a resize among them, is taken at once.
  var _moves = 0;

  T? _pressed;
  T? _held;

  /// Drawn over the others: the held card, and the last one let go while it
  /// flies to its place.
  T? _raised;
  var _heldFrom = Rect.zero;
  var _orderBefore = <T>[];

  /// The order the held card hangs over, taken once it has hung there for
  /// [_makeWayDelay].
  List<T>? _aimed;
  Timer? _makeWay;
  var _grabbedAt = Offset.zero;
  var _pointer = Offset.zero;
  var _grabbedPixels = 0.0;
  ScrollPosition? _position;
  EdgeDraggingAutoScroller? _scroller;
  VoidCallback? _followRoom;

  List<T> get _shown => [
    for (final card in _cards)
      if (!_leaving.contains(card)) card,
  ];

  RenderDashboardFlow<T>? get _box {
    final box = _flow.currentContext?.findRenderObject();
    return box is RenderDashboardFlow<T> && box.hasSize ? box : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _touchDrag.gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    _mouseDrag.gestureSettings = _touchDrag.gestureSettings;
    _syncSway();
  }

  @override
  void didUpdateWidget(DashboardCardFlow<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.editing ||
        (!listEquals(widget.widgets, oldWidget.widgets) &&
            !listEquals(widget.widgets, _shown))) {
      _release(keep: false);
      _cards = widget.widgets;
      _leaving.clear();
      _entering.clear();
      _collapsing.clear();
    }
    _syncSway();
  }

  @override
  void dispose() {
    _stopFollowingRoom();
    _makeWay?.cancel();
    _position?.removeListener(_follow);
    _scroller?.stopAutoScroll();
    _mouseDrag.dispose();
    _touchDrag.dispose();
    _heldOffset.dispose();
    _move.dispose();
    _sway.dispose();
    super.dispose();
  }

  void _syncSway() {
    if (!widget.editing || context.disableAnimations) {
      _sway.stop();
    } else if (!_sway.isAnimating) {
      _sway.repeat();
    }
  }

  void _reorder(VoidCallback change) {
    _stopFollowingRoom();
    setState(() {
      change();
      _moves++;
    });
    if (context.disableAnimations) {
      _move.value = 1;
    } else {
      _move.animateWith(
        SpringSimulation(_makeWaySpring, 0, 1, 0, snapToEnd: true),
      );
    }
  }

  void _save() {
    final shown = _shown;
    if (listEquals(shown, widget.widgets)) {
      return;
    }
    widget.onChanged(shown);
  }

  void _remove(T card) {
    setState(() => _leaving.add(card));
    _save();
  }

  void _add(T card) {
    if (_collapsing.contains(card)) {
      return;
    }
    if (_leaving.remove(card)) {
      setState(() => _collapsing.add(card));
    } else {
      _reorder(() {
        _collapsing.add(card);
        _entering.add(card);
        _cards = [..._cards, card];
      });
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToRoomOf(card),
      );
    }
    _save();
  }

  // With animations off an animation's end arrives while it is being built.
  void _outsideBuild(VoidCallback run) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => run());
    } else {
      run();
    }
  }

  void _collapsed(T card) => _outsideBuild(() {
    if (mounted && _collapsing.remove(card)) {
      setState(() {});
    }
  });

  void _settle(T card) => _outsideBuild(() {
    _entering.remove(card);
    if (mounted && _leaving.remove(card)) {
      _reorder(() => _cards = [..._cards]..remove(card));
    }
  });

  void _scrollToRoomOf(T card) {
    final box = _box;
    final place = box?.targetOf(card);
    final position = Scrollable.maybeOf(context)?.position;
    final viewport = box == null ? null : RenderAbstractViewport.maybeOf(box);
    if (box == null || place == null || position == null || viewport == null) {
      return;
    }
    final rect = widget.revealPadding.inflateRect(box.visual(place));
    final leading = viewport.getOffsetToReveal(box, 0, rect: rect).offset;
    final trailing = viewport.getOffsetToReveal(box, 1, rect: rect).offset;
    final from = position.pixels;
    final to = clampDouble(
      trailing > leading ? leading : clampDouble(from, trailing, leading),
      position.minScrollExtent,
      position.maxScrollExtent + box.targetHeight - box.size.height,
    );
    if ((to - from).abs() < precisionErrorTolerance) {
      return;
    }
    if (!_move.isAnimating) {
      position.jumpTo(to);
      return;
    }
    // Moved once each frame has laid the grown room out: a jump past the old
    // scroll end would send the position bouncing back to it.
    void follow() {
      final room = clampDouble(_move.value, 0, 1);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && position.hasPixels) {
          position.jumpTo(lerpDouble(from, to, room)!);
        }
      });
      if (!_move.isAnimating) {
        _stopFollowingRoom();
      }
    }

    _followRoom = follow;
    _move.addListener(follow);
  }

  void _stopFollowingRoom() {
    final follow = _followRoom;
    if (follow != null) {
      _move.removeListener(follow);
      _followRoom = null;
    }
  }

  double get _boxGap => widget.gap - DashboardEditBadge.overhang;

  void _press(T card, PointerDownEvent event) {
    if (_held != null || _leaving.contains(card)) {
      return;
    }
    _pressed = card;
    (_directDragKinds.contains(event.kind) ? _mouseDrag : _touchDrag)
        .addPointer(event);
  }

  Drag? _lift(Offset at) {
    final card = _pressed;
    final from = card == null ? null : _box?.shownOf(card);
    if (card == null || from == null || _held != null || !widget.editing) {
      return null;
    }
    final scrollable = Scrollable.of(context);
    _position = scrollable.position..addListener(_follow);
    _scroller = EdgeDraggingAutoScroller(
      scrollable,
      velocityScalar: _autoScrollVelocity,
    );
    _grabbedPixels = scrollable.position.pixels;
    _grabbedAt = at;
    _pointer = at;
    _heldOffset.value = Offset.zero;
    _orderBefore = _cards;
    setState(() {
      _held = card;
      _raised = card;
      _heldFrom = from;
    });
    return _HeldCard(
      onMoved: (at) {
        _pointer = at;
        _follow();
      },
      onLetGo: _letGo,
    );
  }

  /// How much of the held card and a place lie over each other, as a share
  /// of what the two cover together: a place of another size has to be aimed
  /// at, not merely passed over.
  double _coverOf(Rect hangs, Rect place) {
    final shared = hangs.intersect(place);
    if (shared.width <= 0 || shared.height <= 0) {
      return 0;
    }
    final area = shared.width * shared.height;
    return area /
        (hangs.width * hangs.height + place.width * place.height - area);
  }

  void _follow() {
    final held = _held;
    final position = _position;
    final box = _box;
    if (held == null || position == null || box == null) {
      return;
    }
    // A scroll corrected while the page lays out cannot rebuild it.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
      return;
    }
    final offset =
        _pointer - _grabbedAt + Offset(0, position.pixels - _grabbedPixels);
    _heldOffset.value = offset;
    final hangs = _heldFrom.shift(box.fromStart(offset));
    final grid = widget.grid;
    ({Map<T, Rect> rects, double height}) layoutOf(List<T> order) =>
        dashboardFlowLayout(
          order,
          width: box.size.width,
          gap: _boxGap,
          grid: grid,
          divider: widget.divider,
          heightOf: box.heightOf,
        );
    final others = [
      for (final card in _cards)
        if (card != held) card,
    ];
    // The order as it is goes first, so it stays unless another is better.
    var nearest = _cards;
    var nearestCover = _coverOf(hangs, layoutOf(_cards).rects[held]!);
    for (var index = 0; index <= others.length; index++) {
      final placed = [...others]..insert(index, held);
      // Two columns seat a card beside an earlier one, so the order saved is
      // the one the rows read in.
      final order = grid?.rows(placed).expand((row) => row).toList() ?? placed;
      final cover = _coverOf(hangs, layoutOf(order).rects[held]!);
      if (cover - nearestCover > precisionErrorTolerance) {
        nearest = order;
        nearestCover = cover;
      }
    }
    if (listEquals(nearest, _cards)) {
      _aimAt(null);
    } else if (!listEquals(nearest, _aimed)) {
      _aimAt(nearest);
    }
    _scroller?.startAutoScrollIfNecessary(
      box.localToGlobal(Offset(0, _heldFrom.top + offset.dy)) & _heldFrom.size,
    );
  }

  void _aimAt(List<T>? order) {
    _makeWay?.cancel();
    _aimed = order;
    _makeWay = order == null ? null : Timer(_makeWayDelay, _takeAim);
  }

  void _takeAim() {
    final aimed = _aimed;
    _aimAt(null);
    if (mounted && _held != null && aimed != null) {
      _reorder(() => _cards = aimed);
    }
  }

  void _release({required bool keep}) {
    _pressed = null;
    final aimed = _aimed;
    _aimAt(null);
    if (_held == null) {
      return;
    }
    if (aimed != null) {
      _cards = aimed;
    }
    _position?.removeListener(_follow);
    _position = null;
    _scroller?.stopAutoScroll();
    _scroller = null;
    _held = null;
    if (!keep) {
      _cards = _orderBefore;
    }
  }

  void _letGo({required bool keep}) {
    if (!mounted) {
      return;
    }
    _reorder(() => _release(keep: keep));
    if (keep) {
      _save();
    }
  }

  Widget _editable(T card) {
    final colorScheme = context.colorScheme;
    final content = Stack(
      fit: StackFit.passthrough,
      children: [
        Padding(
          padding: DashboardEditBadge.room,
          child: Listener(
            onPointerDown: (event) => _press(card, event),
            child: AbsorbPointer(
              child: widget.cardBuilder(card, editing: true),
            ),
          ),
        ),
        if (widget.settings(card) case final settings?)
          PositionedDirectional(
            top: 0,
            end: widget.removable(card) ? DashboardEditBadge.size : 0,
            child: settings,
          ),
        if (widget.removable(card))
          PositionedDirectional(
            top: 0,
            end: 0,
            child: DashboardEditBadge(
              glyph: AppGlyphs.remove,
              tooltip:
                  '${context.appLocalizations.remove} ${widget.label(card)}',
              color: colorScheme.destructive,
              onPressed: () => _remove(card),
            ),
          ),
      ],
    );
    if (context.disableAnimations) {
      return content;
    }
    final sway = widget.grid?.fillsRow(card) == true ? _wideCardSway : 1.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: card == _held ? 0 : sway),
      duration: _liftDuration,
      curve: Curves.easeOut,
      builder: (_, strength, child) => DashboardEditSway(
        sway: _sway,
        seed: card.index,
        strength: strength,
        child: child!,
      ),
      child: content,
    );
  }

  List<Widget> _addable(List<T> cards) {
    Widget row(T card) => _Collapse(
      key: ValueKey(card),
      collapsing: _collapsing.contains(card),
      vertical: !widget.twoColumns,
      onCollapsed: () => _collapsed(card),
      child: ExcludeSemantics(
        excluding: _collapsing.contains(card),
        child: widget.twoColumns
            ? widget.addRow(card, () => _add(card))
            : Padding(
                padding: const EdgeInsets.only(bottom: DashboardEditRow.gap),
                child: widget.addRow(card, () => _add(card)),
              ),
      ),
    );
    const below = EdgeInsets.only(bottom: DashboardEditRow.gap);
    return [
      const SizedBox(height: _addableTop),
      DashboardEditSectionLabel(
        context.appLocalizations.dashboardAddableSection,
      ),
      IgnorePointer(
        ignoring: _collapsing.isNotEmpty,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.twoColumns)
              for (var index = 0; index < cards.length; index += 2)
                Padding(
                  padding: below,
                  child: Row(
                    spacing: widget.gap,
                    children: [
                      Expanded(child: row(cards[index])),
                      Expanded(
                        child: index + 1 < cards.length
                            ? row(cards[index + 1])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                )
            else
              for (final card in cards) row(card),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final grid = widget.grid;
    final held = _held;
    final shown = _shown;
    final addable = [
      for (final card in widget.available)
        if (!shown.contains(card) || _collapsing.contains(card)) card,
    ];
    final phoneShape = AppShape.all(DashboardCorner.mobileCard);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (editing)
          BackLayerScope(onBack: widget.onDone, child: const SizedBox.shrink()),
        DashboardFlowLayout<T>(
          key: _flow,
          divider: widget.divider,
          gap: _boxGap,
          grid: grid,
          moves: _moves,
          move: _move,
          held: held,
          heldFrom: _heldFrom,
          heldOffset: _heldOffset,
          raised: _raised,
          children: [
            for (final card in _cards)
              DashboardFlowChild<T>(
                key: ValueKey(card),
                card: card,
                // The sway and the held card repaint every frame; the
                // boundary keeps that to this card.
                child: card == widget.divider
                    ? const SizedBox.shrink()
                    : editing
                    ? RepaintBoundary(
                        child: _Presence(
                          held: card == held,
                          entering: _entering.contains(card),
                          leaving: _leaving.contains(card),
                          shape: grid != null ? grid.shape(card) : phoneShape,
                          onSettled: () => _settle(card),
                          child: _editable(card),
                        ),
                      )
                    : Padding(
                        padding: DashboardEditBadge.room,
                        child: widget.cardBuilder(card, editing: false),
                      ),
              ),
          ],
        ),
        if (editing && addable.isNotEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              end: DashboardEditBadge.overhang,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _addable(addable),
            ),
          ),
      ],
    );
  }
}

class _HeldCard extends Drag {
  _HeldCard({required this.onMoved, required this.onLetGo});

  final ValueChanged<Offset> onMoved;
  final void Function({required bool keep}) onLetGo;

  @override
  void update(DragUpdateDetails details) => onMoved(details.globalPosition);

  @override
  void end(DragEndDetails details) => onLetGo(keep: true);

  @override
  void cancel() => onLetGo(keep: false);
}
