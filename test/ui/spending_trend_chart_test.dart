import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/widgets/spending_trend_chart.dart';

void main() {
  Future<void> show(WidgetTester tester, List<SpendingData> data,
      {ThemeData? theme, Size size = const Size(400, 300)}) async {
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.lightTheme(null),
      home: Scaffold(
        body: Center(
          child: SizedBox.fromSize(
              size: size, child: SpendingTrendChart(data: data)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  LineChartData chart(WidgetTester tester) =>
      tester.widget<LineChart>(find.byType(LineChart)).data;

  final week = [
    for (final (i, amount) in const [12.0, 45.0, 30.0, 90.0, 60.0].indexed)
      SpendingData(DateTime(2026, 3, 27 + i), amount),
  ];

  testWidgets('Plots every point in date order without dipping below zero',
      (tester) async {
    await show(tester, week.reversed.toList());
    final data = chart(tester);
    final bar = data.lineBarsData.single;
    expect(bar.spots.map((s) => s.y), [12, 45, 30, 90, 60]);
    // One day apart, including across a daylight saving change.
    expect(bar.spots.last.x - bar.spots.first.x, 4);
    expect(bar.preventCurveOverShooting, isTrue);
    expect(data.minY, 0);
    expect(data.maxY, greaterThanOrEqualTo(90));
    expect(find.text('3/27'), findsOneWidget);
    expect(find.text(r'$0.00'), findsOneWidget);
  });

  testWidgets('Follows light and dark theme colors', (tester) async {
    for (final theme in [AppTheme.lightTheme(null), AppTheme.darkTheme(null)]) {
      await show(tester, week, theme: theme);
      final data = chart(tester);
      final bar = data.lineBarsData.single;
      expect(bar.color, theme.colorScheme.primary);
      expect(bar.belowBarData.gradient!.colors.first.toARGB32(),
          theme.colorScheme.primary.withValues(alpha: 0.3).toARGB32());
      expect(
          data.lineTouchData.touchTooltipData
              .getTooltipColor(LineBarSpot(bar, 0, bar.spots.first)),
          theme.colorScheme.inverseSurface);
    }
  });

  testWidgets('Tooltip names the day and amount', (tester) async {
    await show(tester, week);
    final data = chart(tester);
    final bar = data.lineBarsData.single;
    final item = data.lineTouchData.touchTooltipData
        .getTooltipItems([LineBarSpot(bar, 0, bar.spots[3])]).single!;
    expect(item.text, 'Spending\n');
    expect(item.children!.single.toPlainText(), r'3/30 : $90.00');
  });

  testWidgets('Empty and single-day data draw stable axes', (tester) async {
    await show(tester, const []);
    expect(chart(tester).lineBarsData.single.spots, isEmpty);
    expect(find.text(r'$0.00'), findsOneWidget);
    expect(find.textContaining('/'), findsNothing);

    await show(tester, [week.first]);
    expect(chart(tester).lineBarsData.single.dotData.show, isTrue);
    expect(find.text('3/27'), findsOneWidget);
    expect(find.textContaining('/'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Fits narrow, year-long and unbounded layouts', (tester) async {
    final year = [
      for (var i = 0; i < 365; i++) SpendingData(DateTime(2026, 1, 1 + i), 5),
    ];
    await show(tester, year, size: const Size(240, 160));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('/').evaluate().length, inInclusiveRange(1, 4));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [SpendingTrendChart(data: week)]))));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SpendingTrendChart)).height, 300);
  });
}
