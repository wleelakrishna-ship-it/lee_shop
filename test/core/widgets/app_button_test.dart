import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/widgets/app_button.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: child),
  );

  testWidgets('calls onPressed when enabled', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(
      wrap(AppButton(label: 'Save', onPressed: () => taps++)),
    );

    await tester.tap(find.byType(FilledButton));
    expect(taps, 1);
  });

  testWidgets('shows a spinner and blocks taps while loading', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      wrap(AppButton(label: 'Save', isLoading: true, onPressed: () => taps++)),
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Save'), findsNothing);

    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    expect(taps, 0);
  });

  testWidgets('is disabled when onPressed is null', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrap(const AppButton(label: 'Save', onPressed: null)),
    );

    final FilledButton button = tester.widget<FilledButton>(
      find.byType(FilledButton),
    );
    expect(button.onPressed, isNull);
  });
}
