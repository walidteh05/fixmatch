import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../application/customer_address_providers.dart';
import '../../data/customer_address_repository.dart';
import 'customer_address_form_sheet.dart';

class CustomerAddressesPanel extends ConsumerStatefulWidget {
  const CustomerAddressesPanel({required this.userId, super.key});

  final String userId;

  @override
  ConsumerState<CustomerAddressesPanel> createState() =>
      _CustomerAddressesPanelState();
}

class _CustomerAddressesPanelState
    extends ConsumerState<CustomerAddressesPanel> {
  String? _busyAddressId;

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addAddress() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CustomerAddressFormSheet(
        onSave: (address) async {
          await ref
              .read(customerAddressRepositoryProvider)
              .createAddress(address: address);
          ref.invalidate(customerAddressesProvider(widget.userId));
        },
      ),
    );
    if (saved == true && mounted) {
      _showMessage(
        '\u{0e40}\u{0e1e}\u{0e34}\u{0e48}\u{0e21}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}\u{0e41}\u{0e25}\u{0e49}\u{0e27}',
      );
    }
  }

  Future<void> _setDefault(CustomerAddress address) async {
    if (_busyAddressId != null) return;
    setState(() => _busyAddressId = address.id);
    try {
      await ref
          .read(customerAddressRepositoryProvider)
          .setDefaultAddress(addressId: address.id);
      ref.invalidate(customerAddressesProvider(widget.userId));
    } catch (_) {
      if (mounted) {
        _showMessage(
          '\u{0e15}\u{0e31}\u{0e49}\u{0e07}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}\u{0e2b}\u{0e25}\u{0e31}\u{0e01}\u{0e44}\u{0e21}\u{0e48}\u{0e2a}\u{0e33}\u{0e40}\u{0e23}\u{0e47}\u{0e08}',
        );
      }
    } finally {
      if (mounted) setState(() => _busyAddressId = null);
    }
  }

  Future<void> _delete(CustomerAddress address) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          '\u{0e25}\u{0e1a}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}\u{0e19}\u{0e35}\u{0e49}?',
        ),
        content: Text(
          '\u{0e15}\u{0e49}\u{0e2d}\u{0e07}\u{0e01}\u{0e32}\u{0e23}\u{0e25}\u{0e1a} "${address.label}" \u{0e2b}\u{0e23}\u{0e37}\u{0e2d}\u{0e44}\u{0e21}\u{0e48}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              '\u{0e22}\u{0e01}\u{0e40}\u{0e25}\u{0e34}\u{0e01}',
            ),
          ),
          FilledButton(
            key: const ValueKey('confirmDeleteAddressButton'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              '\u{0e25}\u{0e1a}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busyAddressId != null) return;

    setState(() => _busyAddressId = address.id);
    try {
      await ref
          .read(customerAddressRepositoryProvider)
          .deleteAddress(addressId: address.id);
      ref.invalidate(customerAddressesProvider(widget.userId));
    } catch (_) {
      if (mounted) {
        _showMessage(
          '\u{0e25}\u{0e1a}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}\u{0e44}\u{0e21}\u{0e48}\u{0e2a}\u{0e33}\u{0e40}\u{0e23}\u{0e47}\u{0e08}',
        );
      }
    } finally {
      if (mounted) setState(() => _busyAddressId = null);
    }
  }

  Widget _addressCard(CustomerAddress address) {
    final busy = _busyAddressId == address.id;
    final fullAddress = [
      address.addressLine,
      '\u{0e41}\u{0e02}\u{0e27}\u{0e07}/\u{0e15}\u{0e33}\u{0e1a}\u{0e25} ${address.subdistrict}',
      '\u{0e40}\u{0e02}\u{0e15}/\u{0e2d}\u{0e33}\u{0e40}\u{0e20}\u{0e2d} ${address.district}',
      '\u{0e08}\u{0e31}\u{0e07}\u{0e2b}\u{0e27}\u{0e31}\u{0e14} ${address.province} ${address.postalCode}',
    ].join(' ');

    return Container(
      key: ValueKey('customerAddress-${address.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.customerBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(address.label, style: AppTextStyles.label)),
              if (address.isDefault)
                Chip(
                  key: const ValueKey('defaultAddressBadge'),
                  label: const Text(
                    '\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}\u{0e2b}\u{0e25}\u{0e31}\u{0e01}',
                  ),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: AppColors.customerSandSoft,
                  labelStyle: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.customerNavy,
                  ),
                ),
            ],
          ),
          Text(
            '${address.recipientName}  ·  ${address.phone}',
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(fullAddress, style: AppTextStyles.bodySmall),
          if (address.additionalDetails?.isNotEmpty == true) ...[
            const SizedBox(height: 4),
            Text(
              address.additionalDetails!,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 4,
            children: [
              if (!address.isDefault)
                TextButton.icon(
                  key: ValueKey('setDefaultAddress-${address.id}'),
                  onPressed: _busyAddressId == null
                      ? () => _setDefault(address)
                      : null,
                  icon: busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.star_outline_rounded),
                  label: const Text(
                    '\u{0e15}\u{0e31}\u{0e49}\u{0e07}\u{0e40}\u{0e1b}\u{0e47}\u{0e19}\u{0e2b}\u{0e25}\u{0e31}\u{0e01}',
                  ),
                ),
              TextButton.icon(
                key: ValueKey('deleteCustomerAddress-${address.id}'),
                onPressed: _busyAddressId == null
                    ? () => _delete(address)
                    : null,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.error,
                ),
                label: const Text(
                  '\u{0e25}\u{0e1a}',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final addresses = ref.watch(customerAddressesProvider(widget.userId));

    return addresses.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '\u{0e42}\u{0e2b}\u{0e25}\u{0e14}\u{0e23}\u{0e32}\u{0e22}\u{0e01}\u{0e32}\u{0e23}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}\u{0e44}\u{0e21}\u{0e48}\u{0e2a}\u{0e33}\u{0e40}\u{0e23}\u{0e47}\u{0e08}',
          ),
          TextButton.icon(
            key: const ValueKey('retryCustomerAddressesButton'),
            onPressed: () =>
                ref.invalidate(customerAddressesProvider(widget.userId)),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text(
              '\u{0e25}\u{0e2d}\u{0e07}\u{0e43}\u{0e2b}\u{0e21}\u{0e48}',
            ),
          ),
        ],
      ),
      data: (items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (items.isEmpty)
            Text(
              key: const ValueKey('emptyCustomerAddresses'),
              '\u{0e22}\u{0e31}\u{0e07}\u{0e44}\u{0e21}\u{0e48}\u{0e21}\u{0e35}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}\u{0e17}\u{0e35}\u{0e48}\u{0e1a}\u{0e31}\u{0e19}\u{0e17}\u{0e36}\u{0e01}\u{0e44}\u{0e27}\u{0e49}',
              style: AppTextStyles.bodySmall,
            ),
          for (var index = 0; index < items.length; index++) ...[
            if (index > 0) const SizedBox(height: 10),
            _addressCard(items[index]),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const ValueKey('addCustomerAddressButton'),
            onPressed: _busyAddressId == null ? _addAddress : null,
            icon: const Icon(Icons.add_rounded),
            label: const Text(
              '\u{0e40}\u{0e1e}\u{0e34}\u{0e48}\u{0e21}\u{0e17}\u{0e35}\u{0e48}\u{0e2d}\u{0e22}\u{0e39}\u{0e48}',
            ),
          ),
        ],
      ),
    );
  }
}
