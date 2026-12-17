import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../auth/data/models/address_model.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../cart/data/models/cart_line.dart';
import '../../cart/presentation/providers/cart_notifier.dart';
import '../../orders/data/models/order_model.dart';
import '../../orders/presentation/providers/order_providers.dart';
import '../../settings/presentation/providers/settings_providers.dart';
import '../../notifications/presentation/providers/notification_providers.dart';
import 'order_confirmation_screen.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key, required this.totalPaise});

  final int totalPaise;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  static const String _newAddress = '__new__';

  final _formKey = GlobalKey<FormState>();
  final _line1 = TextEditingController();
  final _line2 = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _pincode = TextEditingController();
  final _phone = TextEditingController();
  final _notes = TextEditingController();
  final _upiReference = TextEditingController();

  FulfillmentType _fulfillment = FulfillmentType.delivery;
  PaymentMethod _payment = PaymentMethod.cod;
  String _addressChoice = _newAddress;
  List<AddressModel> _addresses = const [];
  bool _loadingAddresses = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  Future<void> _loadAddresses() async {
    final userId = ref.read(authNotifierProvider).value?.id;
    final repo = ref.read(addressRepositoryProvider);
    if (userId == null || repo == null) {
      if (mounted) setState(() => _loadingAddresses = false);
      return;
    }
    try {
      final list = await repo.getAddresses(userId);
      if (!mounted) return;
      setState(() {
        _addresses = list;
        if (list.isNotEmpty) {
          final defaultAddress = list.firstWhere(
            (a) => a.isDefault,
            orElse: () => list.first,
          );
          _addressChoice = defaultAddress.id;
        }
        _loadingAddresses = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingAddresses = false);
    }
  }

  @override
  void dispose() {
    _line1.dispose();
    _line2.dispose();
    _city.dispose();
    _state.dispose();
    _pincode.dispose();
    _phone.dispose();
    _notes.dispose();
    _upiReference.dispose();
    super.dispose();
  }

  Future<void> _placeOrder() async {
    final CartState? cart = ref.read(cartNotifierProvider).value;
    final String? userId = ref.read(authNotifierProvider).value?.id;
    final orderRepo = ref.read(orderRepositoryProvider);
    if (cart == null || cart.isEmpty || userId == null || orderRepo == null) {
      _showError('Your cart is empty or you are not signed in.');
      return;
    }

    // Re-check stock before submitting.
    for (final CartLine line in cart.lines) {
      if (line.product.stockQuantity != null &&
          line.item.quantity > line.product.stockQuantity!) {
        _showError(
          'Only ${line.product.stockQuantity} ${line.product.unit.name} of '
          '${line.product.name} available. Please update your cart.',
        );
        return;
      }
    }

    final bool isDelivery = _fulfillment == FulfillmentType.delivery;
    final bool usingNewAddress = _addressChoice == _newAddress;

    // Delivery requires an address (existing or new).
    if (isDelivery && !usingNewAddress && _addressChoice.isEmpty) {
      _showError('Please select a delivery address.');
      return;
    }

    // New address form must be valid; phone is always required for delivery.
    if (isDelivery && usingNewAddress && !_formKey.currentState!.validate()) {
      return;
    }

    // Phone required for delivery even when using a saved address.
    if (isDelivery && !usingNewAddress && _phone.text.trim().isEmpty) {
      _showError('Phone number is required for delivery orders.');
      return;
    }

    setState(() => _submitting = true);
    try {
      String? addressId;
      if (isDelivery) {
        if (usingNewAddress) {
          final addressRepo = ref.read(addressRepositoryProvider);
          if (addressRepo == null) {
            throw Exception('Address service is not configured.');
          }
          final address = await addressRepo.createAddress(
            AddressModel(
              id: '',
              userId: userId,
              label: 'Delivery',
              line1: _line1.text.trim(),
              line2: _line2.text.trim().isEmpty ? null : _line2.text.trim(),
              city: _city.text.trim(),
              state: _state.text.trim(),
              pincode: _pincode.text.trim(),
              phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
              isDefault: _addresses.isEmpty,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            ),
          );
          addressId = address.id;
        } else {
          addressId = _addressChoice;
        }
      }

      final int subtotal = cart.totalPaise;
      final String orderNumber =
          'LS-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(900) + 100}';

      final List<String> noteParts = <String>[];
      if (_notes.text.trim().isNotEmpty) noteParts.add(_notes.text.trim());
      if (_payment == PaymentMethod.upi &&
          _upiReference.text.trim().isNotEmpty) {
        noteParts.add('UPI transaction ref: ${_upiReference.text.trim()}');
      }
      final String? notes = noteParts.isEmpty ? null : noteParts.join('\n');
      final List<OrderItemModel> orderItems = <OrderItemModel>[];

      final order = await orderRepo.createOrder(
        OrderModel(
          id: '',
          userId: userId,
          orderNumber: orderNumber,
          status: OrderStatus.pending,
          fulfillmentType: _fulfillment,
          deliveryAddressId: addressId,
          pickupNotes: isDelivery ? null : notes,
          paymentMethod: _payment,
          paymentStatus: PaymentStatus.pending,
          subtotalPaise: subtotal,
          deliveryFeePaise: 0,
          totalPaise: subtotal,
          notes: notes,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

      for (final CartLine line in cart.lines) {
        orderItems.add(
          OrderItemModel(
            id: '',
            orderId: order.id,
            productId: line.product.id,
            variantId: line.item.variantId,
            productName: line.product.name,
            unit: line.product.unit,
            quantity: line.item.quantity,
            unitPricePaise: line.product.pricePaise,
            lineTotalPaise: line.lineTotalPaise,
            createdAt: DateTime.now(),
          ),
        );
      }
      await orderRepo.addOrderItems(orderItems);

      // Notify admin(s) of the new order.
      try {
        final profileRepo = ref.read(profileRepositoryProvider);
        final notificationRepo = ref.read(notificationRepositoryProvider);
        if (profileRepo != null && notificationRepo != null) {
          final adminProfiles = await profileRepo.getAdminProfiles();
          final customerProfile = await profileRepo.getProfile(userId);
          final items = cart.lines.map((line) {
            return {
              'product_name': line.product.name,
              'quantity': line.item.quantity,
              'unit': line.product.unit.name,
              'line_total_paise': line.lineTotalPaise,
            };
          }).toList();
          final payload = <String, dynamic>{
            'order_id': order.id,
            'order_number': order.orderNumber,
            'customer_name': customerProfile?.fullName ?? 'Customer',
            'customer_email': '',
            'fulfillment': _fulfillment.name,
            'payment_method': _payment.name,
            'total_paise': order.totalPaise,
            'items': items,
          };
          for (final admin in adminProfiles) {
            await notificationRepo.createNotification(
              userId: admin.id,
              title: 'New Order Placed',
              body:
                  'Order #${order.orderNumber} has been placed by '
                  '${customerProfile?.fullName ?? 'a customer'}.',
              type: 'order_placed',
              payload: payload,
            );
          }
        }
      } catch (_) {
        // Notification failure must not roll back the order.
      }

      await ref.read(cartNotifierProvider.notifier).clear();

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => OrderConfirmationScreen(order: order),
        ),
      );
    } catch (e) {
      _showError('Could not place order: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final bool isDelivery = _fulfillment == FulfillmentType.delivery;
    final bool usingNewAddress = _addressChoice == _newAddress;
    final String? upiId = ref.watch(upiIdProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Fulfillment',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SegmentedButton<FulfillmentType>(
                segments: const [
                  ButtonSegment(
                    value: FulfillmentType.delivery,
                    label: Text('Delivery'),
                    icon: Icon(Icons.delivery_dining),
                  ),
                  ButtonSegment(
                    value: FulfillmentType.pickup,
                    label: Text('Pickup'),
                    icon: Icon(Icons.store),
                  ),
                ],
                selected: {_fulfillment},
                onSelectionChanged: _submitting
                    ? null
                    : (s) => setState(() => _fulfillment = s.first),
              ),
              const SizedBox(height: 16),
              if (isDelivery) ...[
                Text(
                  'Delivery Address',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_loadingAddresses)
                  const LinearProgressIndicator()
                else if (_addresses.isNotEmpty) ...[
                  for (final AddressModel address in _addresses)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        _addressChoice == address.id
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      title: Text(
                        '${address.label}'
                        '${address.isDefault ? ' (default)' : ''}',
                      ),
                      subtitle: Text(
                        '${address.line1}${address.line2 == null ? '' : ', ${address.line2}'}\n'
                        '${address.city}, ${address.state} - ${address.pincode}',
                      ),
                      isThreeLine: true,
                      onTap: _submitting
                          ? null
                          : () => setState(() => _addressChoice = address.id),
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _addressChoice == _newAddress
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: const Text('Use a new address'),
                    onTap: _submitting
                        ? null
                        : () => setState(() => _addressChoice = _newAddress),
                  ),
                ],
                if (usingNewAddress) ...[
                  const SizedBox(height: 4),
                  AppTextField(
                    controller: _line1,
                    label: 'Address line 1',
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: _line2,
                    label: 'Address line 2 (optional)',
                  ),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: _city,
                    label: 'City',
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: _state,
                    label: 'State',
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: _pincode,
                    label: 'Pincode (6 digits)',
                    keyboardType: TextInputType.number,
                    validator: (v) =>
                        v == null || !RegExp(r'^\d{6}$').hasMatch(v.trim())
                        ? 'Enter a 6-digit pincode'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: _phone,
                    label: 'Phone (required for delivery)',
                    keyboardType: TextInputType.phone,
                    validator: (v) {
                      final String phone = v?.trim() ?? '';
                      if (phone.isEmpty) {
                        return 'Phone number is required';
                      }
                      if (!RegExp(r'^\d{10}$').hasMatch(phone)) {
                        return 'Enter a 10-digit phone number';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 16),
              ] else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        const Icon(Icons.store),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Pick up your order from the store. '
                            'The store will confirm when it is ready.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Text('Payment', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<PaymentMethod>(
                segments: const [
                  ButtonSegment(
                    value: PaymentMethod.cod,
                    label: Text('Cash on Delivery'),
                    icon: Icon(Icons.payments_outlined),
                  ),
                  ButtonSegment(
                    value: PaymentMethod.upi,
                    label: Text('UPI'),
                    icon: Icon(Icons.qr_code),
                  ),
                ],
                selected: {_payment},
                onSelectionChanged: _submitting
                    ? null
                    : (s) => setState(() => _payment = s.first),
              ),
              if (_payment == PaymentMethod.upi) ...[
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'UPI payment',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Pay the store via UPI and enter the transaction '
                          'reference below. Your order stays pending until '
                          'the store verifies the payment.',
                        ),
                        if (upiId != null) ...[
                          const SizedBox(height: 8),
                          SelectableText(
                            'Store UPI ID: $upiId',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                          ),
                        ] else ...[
                          const SizedBox(height: 8),
                          const Text(
                            'The store will share its UPI ID/QR code when '
                            'confirming your order.',
                          ),
                        ],
                        const SizedBox(height: 8),
                        AppTextField(
                          controller: _upiReference,
                          label: 'UPI transaction reference (optional)',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              AppTextField(
                controller: _notes,
                label: 'Order notes (optional)',
                maxLines: 2,
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Total', style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    Money.formatPaise(widget.totalPaise),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _payment == PaymentMethod.cod
                    ? 'Pay in cash when you receive or pick up the order.'
                    : 'Pay via UPI; the store will verify your payment.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              AppButton(
                label: 'Place Order',
                icon: Icons.check_circle_outline,
                isLoading: _submitting,
                onPressed: _submitting ? null : _placeOrder,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
