import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/loading_view.dart';
import '../../settings/data/models/store_settings_model.dart';
import '../../settings/presentation/providers/settings_providers.dart';

class StoreSettingsScreen extends ConsumerStatefulWidget {
  const StoreSettingsScreen({super.key});

  @override
  ConsumerState<StoreSettingsScreen> createState() =>
      _StoreSettingsScreenState();
}

class _StoreSettingsScreenState extends ConsumerState<StoreSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _storeName = TextEditingController();
  final _upiId = TextEditingController();

  StoreSettingsModel? _storeNameSetting;
  StoreSettingsModel? _upiIdSetting;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(storeSettingsRepositoryProvider);
    if (repo == null) {
      setState(() {
        _error = 'Supabase is not configured.';
        _loading = false;
      });
      return;
    }
    try {
      final storeName = await repo.getSetting('store_name');
      final upiId = await repo.getSetting('upi_id');
      if (!mounted) return;
      setState(() {
        _storeNameSetting = storeName;
        _upiIdSetting = upiId;
        _storeName.text = storeName?.value?.toString() ?? 'Lee_shop';
        _upiId.text = upiId?.value?.toString() ?? '';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _storeName.dispose();
    _upiId.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final repo = ref.read(storeSettingsRepositoryProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      final DateTime now = DateTime.now();
      await repo.upsertSetting(
        StoreSettingsModel(
          id: _storeNameSetting?.id ?? '',
          key: 'store_name',
          value: _storeName.text.trim(),
          description: 'Store display name',
          updatedAt: now,
        ),
      );
      await repo.upsertSetting(
        StoreSettingsModel(
          id: _upiIdSetting?.id ?? '',
          key: 'upi_id',
          value: _upiId.text.trim(),
          description: 'UPI ID shown to customers at checkout',
          updatedAt: now,
        ),
      );
      ref.invalidate(upiIdProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Store settings saved.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save settings: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Store Settings')),
      body: _loading
          ? const LoadingView()
          : _error != null
          ? Center(child: Text(_error!))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppTextField(
                      controller: _storeName,
                      label: 'Store name',
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    AppTextField(
                      controller: _upiId,
                      label: 'UPI ID (e.g. store@upi)',
                      hint: 'Shown to customers who choose UPI payment',
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (value.isEmpty) return null;
                        if (!RegExp(r'^[\w.\-]{2,}@[A-Za-z0-9]{2,}$')
                            .hasMatch(value)) {
                          return 'Enter a valid UPI ID';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Leave the UPI ID empty if you want to share payment '
                      'details manually after the order is placed.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 24),
                    AppButton(
                      label: 'Save settings',
                      icon: Icons.save_outlined,
                      isLoading: _saving,
                      onPressed: _saving ? null : _save,
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
