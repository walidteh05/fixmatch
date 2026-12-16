import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/customer_booking_history_models.dart';

abstract interface class CustomerBookingHistoryRepository {
  Future<List<CustomerBookingHistoryItem>> loadHistory();

  Future<CustomerBookingHistoryItem?> loadBooking({required String bookingId});

  Future<void> cancelBooking({required String bookingId});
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

  @override
  Future<void> cancelBooking({required String bookingId}) async {
    final response = await _client.rpc(
      'transition_booking',
      params: {
        'p_booking_id': bookingId,
        'p_target_status': 'cancelled',
        'p_reason_code': 'customer_request',
      },
    );
    if (response is! Map<String, dynamic> ||
        response['booking_id'] != bookingId ||
        response['status'] != 'cancelled' ||
        response['status_updated_at'] is! String ||
        DateTime.tryParse(response['status_updated_at'] as String) == null) {
      throw const FormatException('Invalid booking cancellation response.');
    }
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
