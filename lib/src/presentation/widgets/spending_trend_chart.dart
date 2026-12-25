import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class SpendingTrendChart extends StatelessWidget {
  final List<SpendingData> data;

  const SpendingTrendChart({super.key, required this.data});

  static const _fallbackHeight = 300.0;
  static const _margin = 10.0;
  static const _yLabelWidth = 54.0;
  static const _xLabelHeight = 26.0;

  /// Narrowest space for one date label and one amount label.
  static const _xLabelSpace = 64.0;
  static const _yLabelSpace = 36.0;

  // Count calendar days in UTC so daylight saving changes cannot shift labels.
  static double _day(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day, d.hour, d.minute)
          .millisecondsSinceEpoch /
      Duration.millisecondsPerDay;

  static DateTime _date(double day) => DateTime.fromMillisecondsSinceEpoch(
      (day * Duration.millisecondsPerDay).round(),
      isUtc: true);

  /// Round [raw] up to 1, 2 or 5 times a power of ten.
  static double _niceStep(double raw) {
    final magnitude =
        math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    for (final factor in const [1, 2, 5]) {
      if (raw <= factor * magnitude) return factor * magnitude;
    }
    return 10 * magnitude;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelStyle =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final money = NumberFormat.compactSimpleCurrency(name: 'USD');
    final dates = DateFormat.Md();

    final points = [...data]..sort((a, b) => a.date.compareTo(b.date));
    final spots = [for (final p in points) FlSpot(_day(p.date), p.amount)];
    // A lone point or an empty chart still needs a range to draw on.
    final minX = spots.length > 1 ? spots.first.x : (_first(spots) ?? 0) - 1;
    final maxX = spots.length > 1 ? spots.last.x : (_first(spots) ?? 0) + 1;
    final low = spots.fold<double>(0, (v, s) => math.min(v, s.y));
    final high = spots.fold<double>(0, (v, s) => math.max(v, s.y));

    return LayoutBuilder(builder: (context, size) {
      final height = size.hasBoundedHeight ? size.maxHeight : _fallbackHeight;
      final rows =
          math.max(1, (height - 2 * _margin - _xLabelHeight) ~/ _yLabelSpace);
      final step = high > low ? _niceStep((high - low) / rows) : 1.0;
      final width = size.maxWidth - 2 * _margin - _yLabelWidth;
      final columns = math.max(1, width ~/ _xLabelSpace);
      final days = math.max(1, ((maxX - minX) / columns).ceil()).toDouble();
      final firstLabel = minX.ceilToDouble();

      return Container(
        height: height,
        padding: const EdgeInsets.all(_margin),
        child: LineChart(
          LineChartData(
            baselineX: firstLabel,
            minX: minX,
            maxX: math.max(maxX, minX + 1),
            minY: (low / step).floor() * step,
            maxY: high > low ? (high / step).ceil() * step : step * rows,
            clipData: const FlClipData.none(),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: step,
              getDrawingHorizontalLine: (_) => FlLine(
                color: colors.outlineVariant.withValues(alpha: 0.5),
                strokeWidth: 1,
              ),
            ),
            borderData: FlBorderData(
              border: Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: _yLabelWidth,
                  interval: step,
                  getTitlesWidget: (value, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text(money.format(value),
                        style: labelStyle, maxLines: 1),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: _xLabelHeight,
                  interval: days,
                  getTitlesWidget: (value, meta) {
                    // The chart also asks for labels at its fractional ends.
                    final offset = value - firstLabel;
                    if (spots.isEmpty ||
                        offset < 0 ||
                        offset % days != 0 ||
                        spots.length == 1 && value != spots.first.x.floor()) {
                      return const SizedBox.shrink();
                    }
                    return SideTitleWidget(
                      meta: meta,
                      child:
                          Text(dates.format(_date(value)), style: labelStyle),
                    );
                  },
                ),
              ),
            ),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipColor: (_) => colors.inverseSurface,
                getTooltipItems: (touched) => [
                  for (final spot in touched)
                    LineTooltipItem(
                      'Spending\n',
                      theme.textTheme.labelMedium!.copyWith(
                          color: colors.onInverseSurface,
                          fontWeight: FontWeight.bold),
                      children: [
                        TextSpan(
                          text: '${dates.format(_date(spot.x))} : '
                              '${money.format(spot.y)}',
                          style: const TextStyle(fontWeight: FontWeight.normal),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: true,
                preventCurveOverShooting: true,
                color: colors.primary,
                barWidth: 2,
                dotData: FlDotData(show: spots.length == 1),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    colors: [
                      colors.primary.withValues(alpha: 0.3),
                      colors.primary.withValues(alpha: 0.0),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  static double? _first(List<FlSpot> spots) =>
      spots.isEmpty ? null : spots.first.x;
}

class SpendingData {
  SpendingData(this.date, this.amount);
  final DateTime date;
  final double amount;
}
