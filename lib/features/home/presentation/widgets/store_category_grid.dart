import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../catalog/data/models/category_model.dart';

/// Pastel category grid used on the storefront.
class StoreCategoryGrid extends StatelessWidget {
  const StoreCategoryGrid({
    super.key,
    required this.categories,
    required this.onCategoryTap,
    this.shrinkWrap = true,
    this.physics = const NeverScrollableScrollPhysics(),
    this.padding = EdgeInsets.zero,
    this.maxItems,
    this.crossAxisCount = 2,
  });

  final List<CategoryModel> categories;
  final ValueChanged<CategoryModel> onCategoryTap;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry padding;
  final int? maxItems;
  final int crossAxisCount;

  static const List<Color> _pastelColors = <Color>[
    Color(0xFFE8F1FF),
    Color(0xFFFFEDD5),
    Color(0xFFFFF7E6),
    Color(0xFFFCE7F3),
    Color(0xFFEAF7EE),
    Color(0xFFF1EAFE),
  ];

  @override
  Widget build(BuildContext context) {
    final List<CategoryModel> items = maxItems == null
        ? categories
        : categories.take(maxItems!).toList();
    return GridView.builder(
      padding: padding,
      shrinkWrap: shrinkWrap,
      primary: false,
      physics: physics,
      itemCount: items.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.28,
      ),
      itemBuilder: (BuildContext context, int index) {
        final CategoryModel category = items[index];
        final Color bg = _pastelColors[index % _pastelColors.length];
        final String? imageUrl = category.imageUrl;
        final bool hasNetworkImage =
            imageUrl != null &&
            (imageUrl.startsWith('http://') || imageUrl.startsWith('https://'));

        return Container(
          key: Key('category_card_${category.id}'),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white, width: 1.5),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => onCategoryTap(category),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: Column(
                  children: <Widget>[
                    Expanded(
                      child: Center(
                        child: hasNetworkImage
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: Image.network(
                                  imageUrl,
                                  fit: BoxFit.cover,
                                  width: double.infinity,
                                  height: double.infinity,
                                  errorBuilder: (_, _, _) =>
                                      _CategoryIcon(category: category),
                                ),
                              )
                            : _CategoryIcon(category: category),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      category.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.brandNavy,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CategoryIcon extends StatelessWidget {
  const _CategoryIcon({required this.category});

  final CategoryModel category;

  IconData get _icon {
    final String name = category.name.toLowerCase();
    if (name.contains('rice')) return Icons.rice_bowl_rounded;
    if (name.contains('fish') || name.contains('sea')) {
      return Icons.set_meal_rounded;
    }
    if (name.contains('dress') ||
        name.contains('cloth') ||
        name.contains('fashion')) {
      return Icons.checkroom_rounded;
    }
    if (name.contains('biscuit') ||
        name.contains('snack') ||
        name.contains('bakery')) {
      return Icons.cookie_rounded;
    }
    if (name.contains('fruit')) return Icons.apple_rounded;
    if (name.contains('veg')) return Icons.eco_rounded;
    if (name.contains('oil') ||
        name.contains('ghee') ||
        name.contains('dairy')) {
      return Icons.local_drink_rounded;
    }
    if (name.contains('spice') || name.contains('masala')) {
      return Icons.local_fire_department_rounded;
    }
    if (name.contains('grocery') || name.contains('provision')) {
      return Icons.shopping_basket_rounded;
    }
    return Icons.category_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.75),
        shape: BoxShape.circle,
      ),
      child: Icon(_icon, size: 30, color: AppTheme.brandOrange),
    );
  }
}
