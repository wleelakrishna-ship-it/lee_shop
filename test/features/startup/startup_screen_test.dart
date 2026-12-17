import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/lee_shop_app.dart';
import 'package:lee_shop/core/widgets/app_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  testWidgets('app launches to login screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: LeeShopApp()));
    await tester.pumpAndSettle();

    // App now goes directly to login screen (startup screen removed)
    expect(find.text('Create an account'), findsOneWidget);
  });
}
