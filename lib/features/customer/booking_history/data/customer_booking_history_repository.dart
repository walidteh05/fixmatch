import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/customer_booking_history_models.dart';

abstract interface class CustomerBookingHistoryRepository {
  Future<List<CustomerBookingHistoryItem>> loadHistory();

  Future<CustomerBookingHistoryItem?> loadBooking({required String bookingId});
}

class SupabaseCustomerBookingHistoryRepository
    implements CustomerBookingHistoryRepository {
  SupabaseCustomerBookingHistoryRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<CustomerBookingHistoryItem>> loadHistory() async {
    final response = await _client.rpc(
      'get_customer_booking_history',
      params: const {'p_booking_id': null},
    );
    return _parseRows(response);
  }

  @override
  Future<CustomerBookingHistoryItem?> loadBooking({
    required String bookingId,
  }) async {
    final response = await _client.rpc(
      'get_customer_booking_history',
      params: {'p_booking_id': bookingId},
    );
    final rows = _parseRows(response);
    return rows.isEmpty ? null : rows.single;
  }

  List<CustomerBookingHistoryItem> _parseRows(Object? response) {
    if (response is! List) {
      throw const FormatException('Invalid booking history response.');
    }
    return response
        .whereType<Map<String, dynamic>>()
        .map(CustomerBookingHistoryItem.fromRow)
        .toList(growable: false);
  }
}
