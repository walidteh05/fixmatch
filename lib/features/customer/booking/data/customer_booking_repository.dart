import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/booking_models.dart';

abstract interface class CustomerBookingRepository {
  Future<List<BookingServiceCategory>> loadTechnicianCategories({
    required String technicianProfileId,
  });

  Future<String> createBooking(CreateBookingRequest request);
}

class SupabaseCustomerBookingRepository implements CustomerBookingRepository {
  SupabaseCustomerBookingRepository(
    this._client, {
    this.serviceCategoryRequestTimeout = const Duration(seconds: 15),
  });

  final SupabaseClient _client;
  final Duration serviceCategoryRequestTimeout;

  @override
  Future<List<BookingServiceCategory>> loadTechnicianCategories({
    required String technicianProfileId,
  }) async {
    final rows = await _client
        .rpc(
          'get_technician_service_categories',
          params: {'p_technician_profile_id': technicianProfileId},
        )
        .retry(enabled: false, requestTimeout: serviceCategoryRequestTimeout);
    if (rows is! List) {
      throw const FormatException('Invalid service category response.');
    }
    return rows
        .whereType<Map<String, dynamic>>()
        .map(BookingServiceCategory.fromRow)
        .toList(growable: false);
  }

  @override
  Future<String> createBooking(CreateBookingRequest request) async {
    final result = await _client.rpc(
      'create_booking',
      params: request.toRpcParameters(),
    );
    if (result is! String || result.isEmpty) {
      throw const FormatException('Booking RPC returned an invalid ID.');
    }
    return result;
  }
}
