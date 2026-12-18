import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/widgets/piece_quantity_selector.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('accepts manual integer entry', (WidgetTester tester) async {
    double? received;
    await tester.pumpWidget(
      wrap(
        PieceQuantitySelector(
          initialValue: 1,
          unit: 'piece',
          min: 1,
          step: 1,
          onChanged: (v) => received = v,
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), '5');
    expect(received, 5.0);
  });

  testWidgets('increments by step when add button tapped', (
    WidgetTester tester,
  ) async {
    double? received;
    await tester.pumpWidget(
      wrap(
        PieceQuantitySelector(
          initialValue: 1,
          unit: 'piece',
          min: 1,
          step: 1,
          onChanged: (v) => received = v,
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.add_circle_outline));
    expect(received, 2.0);
  });

  testWidgets('decrement button is disabled at min', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        PieceQuantitySelector(
          initialValue: 1,
          unit: 'piece',
          min: 1,
          step: 1,
          onChanged: (v) {},
        ),
      ),
    );

    final List<IconButton> buttons = tester
        .widgetList<IconButton>(find.byType(IconButton))
        .toList();
    expect(buttons.first.onPressed, isNull);
  });
}
