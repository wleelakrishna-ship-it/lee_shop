import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/lee_shop_app.dart';
import 'package:lee_shop/core/widgets/app_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  testWidgets('app launches to the Lee_shop startup screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: LeeShopApp()));
    await tester.pumpAndSettle();

    expect(find.text('Lee_shop'), findsOneWidget);
    expect(find.text('Your neighbourhood store, delivered.'), findsOneWidget);
    expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);
    expect(find.widgetWithText(AppButton, 'Continue'), findsOneWidget);
  });
}
