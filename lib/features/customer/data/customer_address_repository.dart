import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CustomerAddress {
  const CustomerAddress({
    required this.id,
    required this.userId,
    required this.label,
    required this.recipientName,
    required this.phone,
    required this.addressLine,
    required this.subdistrict,
    required this.district,
    required this.province,
    required this.postalCode,
    required this.isDefault,
    this.additionalDetails,
    this.createdAt,
  });

  final String id;
  final String userId;
  final String label;
  final String recipientName;
  final String phone;
  final String addressLine;
  final String subdistrict;
  final String district;
  final String province;
  final String postalCode;
  final String? additionalDetails;
  final bool isDefault;
  final DateTime? createdAt;

  factory CustomerAddress.fromRow(Map<String, dynamic> row) {
    String requiredString(String column) {
      final value = row[column];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Address field $column is missing or invalid.');
      }
      return value;
    }

    final isDefault = row['is_default'];
    if (isDefault is! bool) {
      throw const FormatException('Address field is_default is invalid.');
    }

    final additionalDetails = row['additional_details'];
    if (additionalDetails != null && additionalDetails is! String) {
      throw const FormatException(
        'Address field additional_details is invalid.',
      );
    }

    final createdAtValue = row['created_at'];
    return CustomerAddress(
      id: requiredString('id'),
      userId: requiredString('user_id'),
      label: requiredString('label'),
      recipientName: requiredString('recipient_name'),
      phone: requiredString('phone'),
      addressLine: requiredString('address_line'),
      subdistrict: requiredString('subdistrict'),
      district: requiredString('district'),
      province: requiredString('province'),
      postalCode: requiredString('postal_code'),
      additionalDetails: additionalDetails as String?,
      isDefault: isDefault,
      createdAt: createdAtValue is String
          ? DateTime.tryParse(createdAtValue)
          : null,
    );
  }
}

class CustomerAddressInput {
  const CustomerAddressInput({
    required this.label,
    required this.recipientName,
    required this.phone,
    required this.addressLine,
    required this.subdistrict,
    required this.district,
    required this.province,
    required this.postalCode,
    this.additionalDetails,
  });

  final String label;
  final String recipientName;
  final String phone;
  final String addressLine;
  final String subdistrict;
  final String district;
  final String province;
  final String postalCode;
  final String? additionalDetails;
}

abstract interface class CustomerAddressRepository {
  Future<List<CustomerAddress>> loadAddresses({required String userId});

  Future<void> createAddress({required CustomerAddressInput address});

  Future<void> setDefaultAddress({required String addressId});

  Future<void> deleteAddress({required String addressId});
}

class SupabaseCustomerAddressRepository implements CustomerAddressRepository {
  SupabaseCustomerAddressRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<CustomerAddress>> loadAddresses({required String userId}) async {
    try {
      final rows = await _client
          .from('addresses')
          .select(
            'id, user_id, label, recipient_name, phone, address_line, '
            'subdistrict, district, province, postal_code, '
            'additional_details, is_default, created_at',
          )
          .eq('user_id', userId)
          .order('is_default', ascending: false)
          .order('created_at');

      return rows
          .map((row) => CustomerAddress.fromRow(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    } on PostgrestException catch (error, stackTrace) {
      debugPrint(
        '[CustomerAddresses] SELECT failed '
        '(code: ${error.code ?? 'unknown'}): ${error.message}',
      );
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    } catch (error, stackTrace) {
      debugPrint('[CustomerAddresses] load failed (${error.runtimeType}).');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  @override
  Future<void> createAddress({required CustomerAddressInput address}) async {
    await _client.rpc(
      'create_customer_address',
      params: {
        'p_label': address.label,
        'p_recipient_name': address.recipientName,
        'p_phone': address.phone,
        'p_address_line': address.addressLine,
        'p_subdistrict': address.subdistrict,
        'p_district': address.district,
        'p_province': address.province,
        'p_postal_code': address.postalCode,
        'p_additional_details': address.additionalDetails,
      },
    );
  }

  @override
  Future<void> setDefaultAddress({required String addressId}) async {
    await _client.rpc(
      'set_default_address',
      params: {'p_address_id': addressId},
    );
  }

  @override
  Future<void> deleteAddress({required String addressId}) async {
    await _client.rpc(
      'delete_customer_address',
      params: {'p_address_id': addressId},
    );
  }
}
