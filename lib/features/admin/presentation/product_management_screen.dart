import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../catalog/data/models/inventory_model.dart';
import '../../catalog/data/models/product_image_model.dart';
import '../../catalog/data/models/product_model.dart';
import '../../catalog/presentation/providers/catalog_providers.dart';
import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';

class ProductManagementScreen extends ConsumerStatefulWidget {
  const ProductManagementScreen({super.key});

  @override
  ConsumerState<ProductManagementScreen> createState() =>
      _ProductManagementScreenState();
}

class _ProductManagementScreenState
    extends ConsumerState<ProductManagementScreen> {
  List<ProductModel> _products = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(productRepositoryProvider);
      if (repo == null) {
        setState(() => _error = 'Supabase not configured');
        return;
      }
      final products = await repo.getProducts(activeOnly: false);
      if (mounted) setState(() => _products = products);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showEditDialog({ProductModel? product}) async {
    final repo = ref.read(productRepositoryProvider);
    final catRepo = ref.read(categoryRepositoryProvider);
    if (repo == null || catRepo == null) return;

    // Load supporting data before opening the dialog.
    final categories = await catRepo.getCategories(activeOnly: false);
    InventoryModel? inventory;
    List<ProductImageModel> images = const [];
    if (product != null) {
      inventory = await repo.getInventory(product.id);
      images = await repo.getProductImages(product.id);
    }
    if (!mounted) return;

    final nameController = TextEditingController(text: product?.name ?? '');
    final slugController = TextEditingController(text: product?.slug ?? '');
    final descController = TextEditingController(
      text: product?.description ?? '',
    );
    final priceController = TextEditingController(
      text: product != null
          ? (product.pricePaise / 100).toStringAsFixed(2)
          : '',
    );
    final stockController = TextEditingController(
      text: inventory != null ? _formatQuantity(inventory.quantity) : '0',
    );

    PricingType pricingType = product?.pricingType ?? PricingType.piece;
    ProductUnit unit = product?.unit ?? ProductUnit.piece;
    String? categoryId =
        product?.categoryId ??
        (categories.isNotEmpty ? categories.first.id : null);
    final formKey = GlobalKey<FormState>();

    Uint8List? pickedBytes;
    String? pickedFileName;
    bool saving = false;
    String? saveError;

    await showDialog<void>(
      context: context,
      barrierDismissible: !saving,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final ProductImageModel? currentPrimary = images.isEmpty
              ? null
              : images.firstWhere(
                  (e) => e.isPrimary,
                  orElse: () => images.first,
                );
          final bool isPiece = unit == ProductUnit.piece;

          return AlertDialog(
            title: Text(product == null ? 'New Product' : 'Edit Product'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ImagePickerBox(
                        pickedBytes: pickedBytes,
                        imageUrl: currentPrimary == null
                            ? null
                            : repo.getPublicImageUrl(
                                currentPrimary.storagePath,
                              ),
                        enabled: !saving,
                        onPick: () async {
                          final ImagePicker picker = ImagePicker();
                          final XFile? file = await picker.pickImage(
                            source: ImageSource.gallery,
                            imageQuality: 82,
                            maxWidth: 1600,
                          );
                          if (file == null) return;
                          final Uint8List bytes = await file.readAsBytes();
                          setDialogState(() {
                            pickedBytes = bytes;
                            pickedFileName = file.name;
                          });
                        },
                        onClear: () {
                          setDialogState(() {
                            pickedBytes = null;
                            pickedFileName = null;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      AppTextField(
                        controller: nameController,
                        label: 'Name',
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        controller: slugController,
                        label: 'Slug (unique, e.g. basmati-rice)',
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        controller: descController,
                        label: 'Description',
                        maxLines: 3,
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: categoryId,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                        ),
                        items: categories
                            .map(
                              (c) => DropdownMenuItem(
                                value: c.id,
                                child: Text(c.name),
                              ),
                            )
                            .toList(),
                        validator: (v) => v == null ? 'Required' : null,
                        onChanged: saving
                            ? null
                            : (v) => setDialogState(() => categoryId = v),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<PricingType>(
                        initialValue: pricingType,
                        decoration: const InputDecoration(
                          labelText: 'Pricing Type',
                        ),
                        items: PricingType.values
                            .map(
                              (e) => DropdownMenuItem(
                                value: e,
                                child: Text(e.name),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (v) => setDialogState(
                                () => pricingType = v ?? pricingType,
                              ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<ProductUnit>(
                        initialValue: unit,
                        decoration: const InputDecoration(labelText: 'Unit'),
                        items: ProductUnit.values
                            .map(
                              (e) => DropdownMenuItem(
                                value: e,
                                child: Text(e.name),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (v) => setDialogState(() => unit = v ?? unit),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        controller: priceController,
                        label: isPiece
                            ? 'Price per piece (rupees)'
                            : 'Price per ${unit.name} (rupees)',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) {
                          final paise = Money.parseRupeesToPaise(
                            v?.trim() ?? '',
                          );
                          if (paise == null) return 'Enter a valid price';
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        controller: stockController,
                        label: isPiece
                            ? 'Available quantity (pieces)'
                            : 'Available quantity (${unit.name})',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) {
                          final qty = double.tryParse(v?.trim() ?? '');
                          if (qty == null || qty < 0) {
                            return 'Enter a quantity of 0 or more';
                          }
                          if (isPiece && qty != qty.roundToDouble()) {
                            return 'Pieces must be a whole number';
                          }
                          return null;
                        },
                      ),
                      if (saveError != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          saveError!,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        if (categoryId == null) return;
                        setDialogState(() {
                          saving = true;
                          saveError = null;
                        });
                        try {
                          final int pricePaise = Money.parseRupeesToPaise(
                            priceController.text.trim(),
                          )!;
                          final double stock = double.parse(
                            stockController.text.trim(),
                          );
                          final ProductModel saved;
                          if (product == null) {
                            saved = await repo.createProduct(
                              ProductModel(
                                id: '',
                                categoryId: categoryId!,
                                name: nameController.text.trim(),
                                slug: slugController.text.trim(),
                                description: _nullable(descController.text),
                                pricingType: pricingType,
                                unit: unit,
                                pricePaise: pricePaise,
                                isActive: true,
                                createdAt: DateTime.now(),
                                updatedAt: DateTime.now(),
                              ),
                            );
                          } else {
                            saved = await repo.updateProduct(
                              product.copyWith(
                                categoryId: categoryId,
                                name: nameController.text.trim(),
                                slug: slugController.text.trim(),
                                description: _nullable(descController.text),
                                pricingType: pricingType,
                                unit: unit,
                                pricePaise: pricePaise,
                              ),
                            );
                          }

                          // Upload a newly selected photo and replace the
                          // existing primary image.
                          if (pickedBytes != null && pickedFileName != null) {
                            final String path = await repo.uploadProductImage(
                              productId: saved.id,
                              bytes: pickedBytes!,
                              fileName: pickedFileName!,
                            );
                            for (final ProductImageModel image in images) {
                              try {
                                await repo.deleteProductImage(image.id);
                              } catch (_) {
                                // Ignore orphaned metadata; the new image
                                // still needs to be saved.
                              }
                              try {
                                await repo.deleteProductImageFile(
                                  image.storagePath,
                                );
                              } catch (_) {
                                // Ignore a missing storage object.
                              }
                            }
                            await repo.addProductImage(
                              ProductImageModel(
                                id: '',
                                productId: saved.id,
                                storagePath: path,
                                altText: saved.name,
                                sortOrder: 0,
                                isPrimary: true,
                                createdAt: DateTime.now(),
                              ),
                            );
                          }

                          // Save the available quantity.
                          await repo.upsertInventory(
                            InventoryModel(
                              id: inventory?.id ?? '',
                              productId: saved.id,
                              quantity: stock,
                              lowStockThreshold:
                                  inventory?.lowStockThreshold ?? 5,
                              updatedAt: DateTime.now(),
                            ),
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          await _load();
                        } catch (e) {
                          setDialogState(() {
                            saving = false;
                            saveError = e.toString();
                          });
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ],
          );
        },
      ),
    );

    nameController.dispose();
    slugController.dispose();
    descController.dispose();
    priceController.dispose();
    stockController.dispose();
  }

  static String? _nullable(String value) {
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _formatQuantity(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  Future<void> _deleteProduct(ProductModel product) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete product?'),
        content: Text('Delete "${product.name}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final repo = ref.read(productRepositoryProvider);
      await repo?.deleteProduct(product.id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not delete product: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(productRepositoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Products'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showEditDialog(),
        child: const Icon(Icons.add),
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
          ? Center(child: Text(_error!))
          : _products.isEmpty
          ? const EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'No products',
              message: 'Tap + to create your first product.',
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                itemCount: _products.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final ProductModel p = _products[i];
                  final String? imageUrl =
                      p.primaryImagePath == null || repo == null
                      ? null
                      : repo.getPublicImageUrl(p.primaryImagePath!);
                  return Card(
                    child: ListTile(
                      onTap: () => _showEditDialog(product: p),
                      leading: _ProductThumbnail(url: imageUrl),
                      title: Text(p.name),
                      subtitle: Text(
                        '${Money.formatPaise(p.pricePaise)} / '
                        '${p.unit.name} · '
                        '${p.stockQuantity == null ? "no stock set" : "stock ${_formatQuantity(p.stockQuantity!)}"}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Edit',
                            icon: const Icon(Icons.edit),
                            onPressed: () => _showEditDialog(product: p),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _deleteProduct(p),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class _ImagePickerBox extends StatelessWidget {
  const _ImagePickerBox({
    required this.pickedBytes,
    required this.imageUrl,
    required this.enabled,
    required this.onPick,
    required this.onClear,
  });

  final Uint8List? pickedBytes;
  final String? imageUrl;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final bool hasImage = pickedBytes != null || imageUrl != null;
    return Column(
      children: [
        InkWell(
          onTap: enabled ? onPick : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 140,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: pickedBytes != null
                ? Image.memory(pickedBytes!, fit: BoxFit.cover)
                : imageUrl != null
                ? Image.network(
                    imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Center(
                      child: Icon(Icons.broken_image_outlined, size: 40),
                    ),
                  )
                : const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_a_photo_outlined, size: 32),
                        SizedBox(height: 6),
                        Text('Tap to choose a product photo'),
                      ],
                    ),
                  ),
          ),
        ),
        if (hasImage)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton.icon(
                onPressed: enabled ? onPick : null,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Change'),
              ),
              TextButton.icon(
                onPressed: enabled ? onClear : null,
                icon: const Icon(Icons.close),
                label: const Text('Clear selection'),
              ),
            ],
          ),
      ],
    );
  }
}

class _ProductThumbnail extends StatelessWidget {
  const _ProductThumbnail({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 48,
        height: 48,
        child: url == null
            ? Container(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Icon(Icons.image_outlined),
              )
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.broken_image_outlined),
                ),
              ),
      ),
    );
  }
}
