import 'dart:math' as math;

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'layout.dart';
import 'widgets/card.dart';
import 'widgets/widgets.dart';

// Narrower columns leave a pair of service cells too tight for a status, so
// the card stacks them in one.
const _servicePairColumnMin = 290.0;

extension DashboardWidgetGrid on DashboardWidget {
  bool get fillsRow => switch (this) {
    DashboardWidget.currentOutbound ||
    DashboardWidget.networkSpeed ||
    DashboardWidget.outboundMode ||
    DashboardWidget.vpnButton ||
    DashboardWidget.networkTakeover => true,
    DashboardWidget.serviceStatus ||
    DashboardWidget.profiles ||
    DashboardWidget.proxyGroups ||
    DashboardWidget.connectionStats ||
    DashboardWidget.intranetIp ||
    DashboardWidget.memoryInfo ||
    DashboardWidget.usageToday => false,
  };

  double gridRowHeight(DashboardRowHeights heights) => switch (this) {
    DashboardWidget.currentOutbound ||
    DashboardWidget.networkSpeed => heights.top,
    DashboardWidget.outboundMode ||
    DashboardWidget.vpnButton ||
    DashboardWidget.networkTakeover => heights.control,
    DashboardWidget.serviceStatus ||
    DashboardWidget.profiles ||
    DashboardWidget.intranetIp ||
    DashboardWidget.memoryInfo ||
    DashboardWidget.usageToday => heights.middle,
    DashboardWidget.proxyGroups ||
    DashboardWidget.connectionStats => heights.summary,
  };

  bool get _standsAsOneCard => switch (this) {
    DashboardWidget.networkSpeed ||
    DashboardWidget.outboundMode ||
    DashboardWidget.vpnButton ||
    DashboardWidget.networkTakeover => false,
    DashboardWidget.currentOutbound ||
    DashboardWidget.serviceStatus ||
    DashboardWidget.profiles ||
    DashboardWidget.proxyGroups ||
    DashboardWidget.connectionStats ||
    DashboardWidget.intranetIp ||
    DashboardWidget.memoryInfo ||
    DashboardWidget.usageToday => true,
  };

  /// The outline of what [gridCard] draws, or null where that is no one card.
  ShapeBorder? gridShape(DashboardDensity density) =>
      _standsAsOneCard ? AppShape.all(dashboardCardRadius(density)) : null;

  Widget gridCard({required double gap}) {
    Widget pair(Widget first, Widget second) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: [
        Expanded(child: RepaintBoundary(child: first)),
        Expanded(child: RepaintBoundary(child: second)),
      ],
    );
    return switch (this) {
      DashboardWidget.currentOutbound => const StatusCard(),
      DashboardWidget.networkSpeed => pair(
        const SpeedCard(direction: TrafficDirection.upload),
        const SpeedCard(direction: TrafficDirection.download),
      ),
      DashboardWidget.outboundMode => const OutboundModeBar(),
      DashboardWidget.vpnButton => const VpnTile(),
      DashboardWidget.networkTakeover => pair(
        const NetworkTakeoverTile(TakeoverSwitch.systemProxy),
        const NetworkTakeoverTile(TakeoverSwitch.tun),
      ),
      DashboardWidget.serviceStatus => WidthBuilder(
        builder: (context, width) {
          final scale = DashboardDensityScope.scaleOf(context);
          return ServiceStatusCard(
            columns: width >= _servicePairColumnMin * scale ? 2 : 1,
          );
        },
      ),
      DashboardWidget.profiles => const ProfilesCard(),
      DashboardWidget.proxyGroups => const ProxyGroupsSummaryCard(),
      DashboardWidget.connectionStats => const ConnectionStatsCard(),
      DashboardWidget.intranetIp => const IntranetIpCard(),
      DashboardWidget.memoryInfo => const MemoryInfo(),
      DashboardWidget.usageToday => const UsageTodayCard(),
    };
  }
}

/// The rows of the two column grid. A card that fills half a row sits beside
/// the earlier one still without a partner, whatever rows lie between.
List<List<DashboardWidget>> dashboardFlowRows(
  Iterable<DashboardWidget> widgets,
) {
  final rows = <List<DashboardWidget>>[];
  List<DashboardWidget>? unpaired;
  for (final widget in widgets) {
    if (widget.fillsRow) {
      rows.add([widget]);
    } else if (unpaired != null) {
      unpaired.add(widget);
      unpaired = null;
    } else {
      rows.add(unpaired = [widget]);
    }
  }
  return rows;
}

typedef DashboardGrid<T> = ({
  List<List<T>> Function(Iterable<T>) rows,
  bool Function(T) fillsRow,
  double Function(T) heightOf,
  ShapeBorder? Function(T) shape,
});

({Map<T, Rect> rects, double height}) dashboardFlowLayout<T extends Enum>(
  Iterable<T> widgets, {
  required double width,
  required double gap,
  required DashboardGrid<T>? grid,
  required T? divider,
  required double Function(T widget) heightOf,
}) {
  final rects = <T, Rect>{};
  final half = (width - gap) / 2;
  var top = 0.0;
  if (grid == null) {
    final column = divider == null ? width : half;
    var start = 0.0;
    var end = 0.0;
    for (final card in widgets) {
      if (card == divider) {
        rects[card] = Rect.zero;
        start = column + gap;
        top = 0;
        continue;
      }
      final rect = Rect.fromLTWH(start, top, column, heightOf(card));
      rects[card] = rect;
      top = rect.bottom + gap;
      end = math.max(end, rect.bottom);
    }
    return (rects: rects, height: end);
  }
  for (final row in grid.rows(widgets)) {
    final height = row.map(grid.heightOf).reduce(math.max);
    if (grid.fillsRow(row.first)) {
      rects[row.single] = Rect.fromLTWH(0, top, width, height);
    } else {
      rects[row.first] = Rect.fromLTWH(0, top, half, height);
      if (row.length == 2) {
        rects[row.last] = Rect.fromLTWH(half + gap, top, half, height);
      }
    }
    top += height + gap;
  }
  return (rects: rects, height: math.max(0, top - gap));
}
