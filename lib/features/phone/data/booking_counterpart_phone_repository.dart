import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class BookingCounterpartPhoneRepository {
  Future<String?> loadCounterpartPhone({required String bookingId});
}

class SupabaseBookingCounterpartPhoneRepository
    implements BookingCounterpartPhoneRepository {
  SupabaseBookingCounterpartPhoneRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<String?> loadCounterpartPhone({required String bookingId}) async {
    final result = await _client.rpc(
      'get_booking_counterpart_phone',
      params: {'p_booking_id': bookingId},
    );
    if (result == null) return null;
    if (result is! String) {
      throw const FormatException('Phone RPC returned an invalid value.');
    }
    return result;
  }
}
