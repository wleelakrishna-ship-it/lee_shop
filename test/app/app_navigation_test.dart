import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/lee_shop_app.dart';
import 'package:lee_shop/core/widgets/app_button.dart';

void main() {
  testWidgets('startup screen continues to sign in when signed out', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: LeeShopApp()));
    await tester.pumpAndSettle();

    expect(find.text('Your neighbourhood store, delivered.'), findsOneWidget);

    await tester.tap(find.widgetWithText(AppButton, 'Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Create an account'), findsOneWidget);
  });
}
