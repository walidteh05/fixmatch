import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../data/customer_address_repository.dart';

class CustomerAddressFormSheet extends StatefulWidget {
  const CustomerAddressFormSheet({required this.onSave, super.key});

  final Future<void> Function(CustomerAddressInput address) onSave;

  @override
  State<CustomerAddressFormSheet> createState() =>
      _CustomerAddressFormSheetState();
}

class _CustomerAddressFormSheetState extends State<CustomerAddressFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _controllers = List.generate(9, (_) => TextEditingController());
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _required(String? value) => value == null || value.trim().isEmpty
      ? '\u{e01}\u{e23}\u{e38}\u{e13}\u{e32}\u{e01}\u{e23}\u{e2d}\u{e01}\u{e02}\u{e49}\u{e2d}\u{e21}\u{e39}\u{e25}'
      : null;

  String? _phoneValidator(String? value) {
    final phone = value?.trim() ?? '';
    if (phone.isEmpty) return _required(value);
    if (!RegExp(r'^\+?[0-9\s-]{9,15}$').hasMatch(phone)) {
      return '\u{e01}\u{e23}\u{e38}\u{e13}\u{e32}\u{e15}\u{e23}\u{e27}\u{e08}\u{e2a}\u{e2d}\u{e1a}\u{e40}\u{e1a}\u{e2d}\u{e23}\u{e4c}\u{e42}\u{e17}\u{e23}\u{e28}\u{e31}\u{e1e}\u{e17}\u{e4c}';
    }
    return null;
  }

  String? _postalCodeValidator(String? value) {
    final postalCode = value?.trim() ?? '';
    if (postalCode.isEmpty) return _required(value);
    if (!RegExp(r'^\d{5}$').hasMatch(postalCode)) {
      return '\u{e23}\u{e2b}\u{e31}\u{e2a}\u{e44}\u{e1b}\u{e23}\u{e29}\u{e13}\u{e35}\u{e22}\u{e4c}\u{e15}\u{e49}\u{e2d}\u{e07}\u{e21}\u{e35} 5 \u{e2b}\u{e25}\u{e31}\u{e01}';
    }
    return null;
  }

  Future<void> _save() async {
    if (_isSaving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      await widget.onSave(
        CustomerAddressInput(
          label: _controllers[0].text.trim(),
          recipientName: _controllers[1].text.trim(),
          phone: _controllers[2].text.trim(),
          addressLine: _controllers[3].text.trim(),
          subdistrict: _controllers[4].text.trim(),
          district: _controllers[5].text.trim(),
          province: _controllers[6].text.trim(),
          postalCode: _controllers[7].text.trim(),
          additionalDetails: _controllers[8].text.trim().isEmpty
              ? null
              : _controllers[8].text.trim(),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = '\u{e1a}\u{e31}\u{e19}\u{e17}\u{e36}\u{e01}\u{e17}\u{e35}\u{e48}\u{e2d}\u{e22}\u{e39}\u{e48}\u{e44}\u{e21}\u{e48}\u{e2a}\u{e33}\u{e40}\u{e23}\u{e47}\u{e08} \u{e01}\u{e23}\u{e38}\u{e13}\u{e32}\u{e25}\u{e2d}\u{e07}\u{e2d}\u{e35}\u{e01}\u{e04}\u{e23}\u{e31}\u{e49}\u{e07}',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _field({
    required String label,
    required int index,
    required Key key,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    int maxLines = 1,
    int? maxLength,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextFormField(
        key: key,
        controller: _controllers[index],
        validator: validator,
        keyboardType: keyboardType,
        maxLines: maxLines,
        maxLength: maxLength,
        textCapitalization: TextCapitalization.words,
        textInputAction: maxLines > 1
            ? TextInputAction.newline
            : TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: AppColors.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .9,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '\u{e40}\u{e1e}\u{e34}\u{e48}\u{e21}\u{e17}\u{e35}\u{e48}\u{e2d}\u{e22}\u{e39}\u{e48}',
                    style: AppTextStyles.headingSmall,
                  ),
                  Text(
                    '\u{e01}\u{e23}\u{e2d}\u{e01}\u{e02}\u{e49}\u{e2d}\u{e21}\u{e39}\u{e25}\u{e17}\u{e35}\u{e48}\u{e2d}\u{e22}\u{e39}\u{e48}\u{e2a}\u{e33}\u{e2b}\u{e23}\u{e31}\u{e1a}\u{e40}\u{e23}\u{e35}\u{e22}\u{e01}\u{e43}\u{e0a}\u{e49}\u{e1a}\u{e23}\u{e34}\u{e01}\u{e32}\u{e23}\u{e0a}\u{e48}\u{e32}\u{e07}',
                    style: AppTextStyles.bodySmall,
                  ),
                  _field(
                    label: '\u{e0a}\u{e37}\u{e48}\u{e2d}\u{e40}\u{e23}\u{e35}\u{e22}\u{e01}\u{e17}\u{e35}\u{e48}\u{e2d}\u{e22}\u{e39}\u{e48} \u{e40}\u{e0a}\u{e48}\u{e19} \u{e1a}\u{e49}\u{e32}\u{e19} \u{e2b}\u{e23}\u{e37}\u{e2d}\u{e17}\u{e35}\u{e48}\u{e17}\u{e33}\u{e07}\u{e32}\u{e19}',
                    index: 0,
                    key: const ValueKey('customerAddressLabelField'),
                    validator: _required,
                    maxLength: 50,
                  ),
                  _field(
                    label: '\u{e0a}\u{e37}\u{e48}\u{e2d}\u{e1c}\u{e39}\u{e49}\u{e23}\u{e31}\u{e1a}',
                    index: 1,
                    key: const ValueKey('customerAddressRecipientField'),
                    validator: _required,
                  ),
                  _field(
                    label: '\u{e40}\u{e1a}\u{e2d}\u{e23}\u{e4c}\u{e42}\u{e17}\u{e23}\u{e28}\u{e31}\u{e1e}\u{e17}\u{e4c}',
                    index: 2,
                    key: const ValueKey('customerAddressPhoneField'),
                    keyboardType: TextInputType.phone,
                    validator: _phoneValidator,
                  ),
                  _field(
                    label: '\u{e1a}\u{e49}\u{e32}\u{e19}\u{e40}\u{e25}\u{e02}\u{e17}\u{e35}\u{e48} / \u{e23}\u{e32}\u{e22}\u{e25}\u{e30}\u{e40}\u{e2d}\u{e35}\u{e22}\u{e14}\u{e17}\u{e35}\u{e48}\u{e2d}\u{e22}\u{e39}\u{e48}',
                    index: 3,
                    key: const ValueKey('customerAddressLineField'),
                    validator: _required,
                    maxLines: 2,
                  ),
                  _field(
                    label: '\u{e41}\u{e02}\u{e27}\u{e07} / \u{e15}\u{e33}\u{e1a}\u{e25}',
                    index: 4,
                    key: const ValueKey('customerAddressSubdistrictField'),
                    validator: _required,
                  ),
                  _field(
                    label: '\u{e40}\u{e02}\u{e15} / \u{e2d}\u{e33}\u{e40}\u{e20}\u{e2d}',
                    index: 5,
                    key: const ValueKey('customerAddressDistrictField'),
                    validator: _required,
                  ),
                  _field(
                    label: '\u{e08}\u{e31}\u{e07}\u{e2b}\u{e27}\u{e31}\u{e14}',
                    index: 6,
                    key: const ValueKey('customerAddressProvinceField'),
                    validator: _required,
                  ),
                  _field(
                    label: '\u{e23}\u{e2b}\u{e31}\u{e2a}\u{e44}\u{e1b}\u{e23}\u{e29}\u{e13}\u{e35}\u{e22}\u{e4c}',
                    index: 7,
                    key: const ValueKey('customerAddressPostalCodeField'),
                    keyboardType: TextInputType.number,
                    validator: _postalCodeValidator,
                    maxLength: 5,
                  ),
                  _field(
                    label: '\u{e23}\u{e32}\u{e22}\u{e25}\u{e30}\u{e40}\u{e2d}\u{e35}\u{e22}\u{e14}\u{e40}\u{e1e}\u{e34}\u{e48}\u{e21}\u{e40}\u{e15}\u{e34}\u{e21} (\u{e44}\u{e21}\u{e48}\u{e1a}\u{e31}\u{e07}\u{e04}\u{e31}\u{e1a})',
                    index: 8,
                    key: const ValueKey('customerAddressDetailsField'),
                    maxLines: 3,
                    maxLength: 500,
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    key: const ValueKey('saveCustomerAddressButton'),
                    onPressed: _isSaving ? null : _save,
                    icon: _isSaving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_rounded),
                    label: Text(
                      _isSaving
                          ? '\u{e01}\u{e33}\u{e25}\u{e31}\u{e07}\u{e1a}\u{e31}\u{e19}\u{e17}\u{e36}\u{e01}...'
                          : '\u{e1a}\u{e31}\u{e19}\u{e17}\u{e36}\u{e01}\u{e17}\u{e35}\u{e48}\u{e2d}\u{e22}\u{e39}\u{e48}',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
