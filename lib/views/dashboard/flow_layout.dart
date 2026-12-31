import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'grid.dart';

class _ParentData<T extends Enum> extends ContainerBoxParentData<RenderBox> {
  T? card;
  Rect? from;
  Rect? to;

  /// Where the card was last drawn, from which it sets out for a new place.
  Rect? shown;
}

class DashboardFlowChild<T extends Enum>
    extends ParentDataWidget<_ParentData<T>> {
  const DashboardFlowChild({
    super.key,
    required this.card,
    required super.child,
  });

  final T card;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _ParentData<T>;
    if (data.card != card) {
      data.card = card;
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => DashboardFlowLayout;
}

class DashboardFlowLayout<T extends Enum> extends MultiChildRenderObjectWidget {
  const DashboardFlowLayout({
    super.key,
    required this.divider,
    required this.gap,
    required this.grid,
    required this.moves,
    required this.move,
    required this.held,
    required this.heldFrom,
    required this.heldOffset,
    required this.raised,
    required super.children,
  });

  final T? divider;
  final double gap;

  final DashboardGrid<T>? grid;
  final int moves;
  final Animation<double> move;
  final T? held;
  final Rect heldFrom;
  final ValueListenable<Offset> heldOffset;
  final T? raised;

  @override
  RenderDashboardFlow<T> createRenderObject(BuildContext context) {
    final flow = RenderDashboardFlow<T>(move: move, heldOffset: heldOffset);
    updateRenderObject(context, flow);
    return flow;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderDashboardFlow<T> renderObject,
  ) {
    renderObject
      ..divider = divider
      ..gap = gap
      ..grid = grid
      ..moves = moves
      ..held = held
      ..heldFrom = heldFrom
      ..raised = raised
      ..textDirection = Directionality.of(context)
      ..markNeedsLayout();
  }
}

/// Lays the cards out by [dashboardFlowLayout] and, when the order changes,
/// draws each on its way from where it stood: the cards are placed as they
/// are painted, so only one that changes size is laid out again as it goes.
class RenderDashboardFlow<T extends Enum> extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ParentData<T>>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ParentData<T>> {
  RenderDashboardFlow({
    required Animation<double> move,
    required ValueListenable<Offset> heldOffset,
  }) : _move = move,
       _heldOffset = heldOffset;

  final Animation<double> _move;
  final ValueListenable<Offset> _heldOffset;

  T? divider;
  var gap = 0.0;
  DashboardGrid<T>? grid;
  var moves = 0;
  T? held;
  var heldFrom = Rect.zero;
  T? raised;
  var textDirection = TextDirection.ltr;

  int? _laidMoves;
  var _fromHeight = 0.0;
  var _shownHeight = 0.0;

  /// The height the cards take once they have arrived.
  var targetHeight = 0.0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ParentData<T>) {
      child.parentData = _ParentData<T>();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _move.addListener(markNeedsLayout);
    _heldOffset.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _move.removeListener(markNeedsLayout);
    _heldOffset.removeListener(markNeedsPaint);
    super.detach();
  }

  _ParentData<T> _dataOf(RenderBox child) =>
      child.parentData! as _ParentData<T>;

  RenderBox? _childOf(T card) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (_dataOf(child).card == card) {
        return child;
      }
    }
    return null;
  }

  /// An offset on screen as one from the start edge, and back.
  Offset fromStart(Offset offset) => textDirection == TextDirection.rtl
      ? Offset(-offset.dx, offset.dy)
      : offset;

  /// A rect measured from the start edge as one measured from the left.
  Rect visual(Rect rect) => textDirection == TextDirection.rtl
      ? Rect.fromLTWH(
          size.width - rect.right,
          rect.top,
          rect.width,
          rect.height,
        )
      : rect;

  Rect? targetOf(T card) {
    final child = _childOf(card);
    return child == null ? null : _dataOf(child).to;
  }

  Rect? shownOf(T card) {
    final child = _childOf(card);
    return child == null ? null : _dataOf(child).shown;
  }

  double heightOf(T card) => _childOf(card)?.size.height ?? 0;

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final grid = this.grid;
    final columnWidth = divider == null ? width : (width - gap) / 2;
    final moving = _laidMoves != null && _laidMoves != moves;
    _laidMoves = moves;
    final t = _move.value;
    final children = <T, RenderBox>{};
    for (var child = firstChild; child != null; child = childAfter(child)) {
      children[_dataOf(child).card!] = child;
      if (grid == null) {
        child.layout(
          BoxConstraints.tightFor(width: columnWidth),
          parentUsesSize: true,
        );
      }
    }
    final layout = dashboardFlowLayout(
      children.keys,
      width: width,
      gap: gap,
      grid: grid,
      divider: divider,
      heightOf: (card) => children[card]!.size.height,
    );
    for (final MapEntry(key: card, value: child) in children.entries) {
      final data = _dataOf(child);
      final target = layout.rects[card]!;
      if (moving) {
        data.from = data.shown ?? target;
      } else if (data.to != target) {
        data.from = target;
      }
      data.to = target;
      if (card != held) {
        data.shown = Rect.lerp(data.from, target, t);
      }
      if (grid != null) {
        child.layout(
          BoxConstraints.tight(card == held ? heldFrom.size : data.shown!.size),
          parentUsesSize: true,
        );
      }
    }
    if (moving) {
      _fromHeight = _shownHeight;
    } else if (targetHeight != layout.height) {
      _fromHeight = layout.height;
    }
    targetHeight = layout.height;
    _shownHeight = lerpDouble(_fromHeight, targetHeight, t)!;
    size = constraints.constrain(Size(width, _shownHeight));
  }

  Offset _placeOf(RenderBox child) {
    final data = _dataOf(child);
    if (data.card == held) {
      data.shown = heldFrom.shift(fromStart(_heldOffset.value));
    }
    return visual(data.shown ?? Rect.zero).topLeft;
  }

  Iterable<RenderBox> get _paintOrder sync* {
    RenderBox? top;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (_dataOf(child).card == raised) {
        top = child;
      } else {
        yield child;
      }
    }
    if (top != null) {
      yield top;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _paintOrder) {
      context.paintChild(child, offset + _placeOf(child));
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _paintOrder.toList().reversed) {
      final hit = result.addWithPaintOffset(
        offset: _placeOf(child),
        position: position,
        hitTest: (result, position) =>
            child.hitTest(result, position: position),
      );
      if (hit) {
        return true;
      }
    }
    return false;
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final place = _placeOf(child);
    transform.translateByDouble(place.dx, place.dy, 0, 1);
  }
}
