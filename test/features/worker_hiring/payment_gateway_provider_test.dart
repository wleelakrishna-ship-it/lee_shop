import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/providers/supabase_provider.dart';
import 'package:lee_shop/features/worker_hiring/data/payment_gateway.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';

class _RecordingSdk implements RazorpayCheckoutSdk {
  int successRegistrations = 0;
  int errorRegistrations = 0;
  int walletRegistrations = 0;
  int clearCalls = 0;

  @override
  void open(Map<String, dynamic> options) {}

  @override
  void onSuccess(void Function(Object? payload) handler) {
    successRegistrations++;
  }

  @override
  void onError(void Function(Object? payload) handler) {
    errorRegistrations++;
  }

  @override
  void onExternalWallet(void Function(Object? payload) handler) {
    walletRegistrations++;
  }

  @override
  void clear() {
    clearCalls++;
  }
}

void main() {
  group('Work Hire payment gateway provider', () {
    test('uses the deterministic fake when Supabase is not configured', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final WorkPaymentGateway gateway = container.read(
        workPaymentGatewayProvider,
      );

      expect(gateway, isA<FakeCheckoutGateway>());
      expect(gateway.isFake, isTrue);
      expect(gateway.isTestMode, isTrue);
    });

    test('ignores the Razorpay SDK seam while unconfigured', () {
      final _RecordingSdk sdk = _RecordingSdk();
      final ProviderContainer container = ProviderContainer(
        overrides: [
          supabaseConfiguredProvider.overrideWithValue(false),
          razorpayCheckoutSdkProvider.overrideWithValue(sdk),
        ],
      );
      addTearDown(container.dispose);

      final WorkPaymentGateway gateway = container.read(
        workPaymentGatewayProvider,
      );

      expect(gateway, isA<FakeCheckoutGateway>());
      expect(sdk.successRegistrations, 0);
      expect(sdk.errorRegistrations, 0);
      expect(sdk.walletRegistrations, 0);
    });

    test(
      'selects Razorpay test mode when configured and disposes listeners',
      () {
        final _RecordingSdk sdk = _RecordingSdk();
        final ProviderContainer container = ProviderContainer(
          overrides: [
            supabaseConfiguredProvider.overrideWithValue(true),
            razorpayCheckoutSdkProvider.overrideWithValue(sdk),
          ],
        );

        final WorkPaymentGateway gateway = container.read(
          workPaymentGatewayProvider,
        );

        expect(gateway, isA<RazorpayCheckoutGateway>());
        expect(gateway.isFake, isFalse);
        expect(gateway.isTestMode, isTrue);
        expect(sdk.successRegistrations, 1);
        expect(sdk.errorRegistrations, 1);
        expect(sdk.walletRegistrations, 1);

        final RazorpayCheckoutGateway razorpay =
            gateway as RazorpayCheckoutGateway;
        expect(razorpay.isDisposed, isFalse);
        expect(
          identical(container.read(workPaymentGatewayProvider), gateway),
          isTrue,
        );

        container.dispose();

        expect(razorpay.isDisposed, isTrue);
        expect(sdk.clearCalls, 1);
      },
    );
  });
}
