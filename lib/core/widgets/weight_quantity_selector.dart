import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Widget for editing quantity of weight-based products (kg/gram).
///
/// Shows a text field for manual entry with +/- buttons to adjust.
/// Default value is 1.0 kg.
///
/// Usage:
/// WeightQuantitySelector(
///   initialValue: 1.0,
///   unit: 'kg',
///   min: 0.1,
///   step: 0.25,
///   onChanged: (value) => setState(() => _quantity = value),
/// )
class WeightQuantitySelector extends StatefulWidget {
  /// Initial quantity.
  final double initialValue;

  /// Unit label (kg, gram, etc.).
  final String unit;

  /// Minimum allowed quantity.
  final double min;

  /// Step size for +/- buttons.
  final double step;

  /// Callback when quantity changes.
  final ValueChanged<double> onChanged;

  const WeightQuantitySelector({
    required this.initialValue,
    required this.unit,
    required this.min,
    required this.step,
    required this.onChanged,
    super.key,
  });

  @override
  State<WeightQuantitySelector> createState() => _WeightQuantitySelectorState();
}

class _WeightQuantitySelectorState extends State<WeightQuantitySelector> {
  late TextEditingController _controller;
  late double _quantity;

  @override
  void initState() {
    super.initState();
    _quantity = widget.initialValue;
    _controller = TextEditingController(text: _formatValue(_quantity));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatValue(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  void _updateQuantity(double newValue) {
    if (newValue < widget.min) return;
    setState(() {
      _quantity = newValue;
      _controller.text = _formatValue(_quantity);
    });
    widget.onChanged(newValue);
  }

  void _onTextChanged(String text) {
    final double? parsed = double.tryParse(text);
    if (parsed != null && parsed >= widget.min) {
      _quantity = parsed;
      widget.onChanged(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Decrement button
        IconButton(
          icon: const Icon(Icons.remove_circle_outline),
          tooltip: 'Decrease quantity',
          onPressed: _quantity <= widget.min
              ? null
              : () => _updateQuantity(_quantity - widget.step),
        ),
        // Editable text field
        SizedBox(
          width: 70,
          child: TextField(
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
            ],
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              suffixText: widget.unit,
              suffixStyle: Theme.of(context).textTheme.bodySmall,
            ),
            onChanged: _onTextChanged,
            onSubmitted: (text) {
              final double? parsed = double.tryParse(text);
              if (parsed != null && parsed >= widget.min) {
                _updateQuantity(parsed);
              } else {
                // Reset to current valid value if invalid input.
                _controller.text = _formatValue(_quantity);
              }
            },
          ),
        ),
        // Increment button
        IconButton(
          icon: const Icon(Icons.add_circle_outline),
          tooltip: 'Increase quantity',
          onPressed: () => _updateQuantity(_quantity + widget.step),
        ),
      ],
    );
  }
}
