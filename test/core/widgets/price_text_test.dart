import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/widgets/price_text.dart';

void main() {
  testWidgets('renders paise as Indian rupees', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PriceText(123456))),
    );

    expect(find.text('₹1,234.56'), findsOneWidget);
  });
}
