import 'package:flutter/material.dart';

import '../format/money.dart';

/// Displays an integer paise amount using Indian currency formatting.
class PriceText extends StatelessWidget {
  const PriceText(this.paise, {super.key, this.style});

  final int paise;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text(
      Money.formatPaise(paise),
      style: style ?? Theme.of(context).textTheme.titleMedium,
    );
  }
}
