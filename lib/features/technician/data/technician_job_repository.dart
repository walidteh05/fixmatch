import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/technician_job.dart';
import '../domain/technician_job_detail.dart';

abstract interface class TechnicianJobRepository {
  Future<List<TechnicianJob>> load({required String technicianProfileId});

  Future<TechnicianJobDetail?> loadDetail({required String bookingId});

  Future<TechnicianBookingTransition> transition({
    required String bookingId,
    required TechnicianJobStatus targetStatus,
    TechnicianRejectionReason? rejectionReason,
  });
}

class TechnicianBookingTransition {
  const TechnicianBookingTransition({
    required this.bookingId,
    required this.status,
    required this.statusUpdatedAt,
  });

  final String bookingId;
  final TechnicianJobStatus status;
  final DateTime statusUpdatedAt;

  factory TechnicianBookingTransition.fromJson(Map<String, dynamic> json) {
    final bookingId = json['booking_id'];
    final status = json['status'];
    final updatedAt = json['status_updated_at'];
    if (bookingId is! String || status is! String || updatedAt is! String) {
      throw const FormatException('Invalid booking transition response.');
    }
    final parsedUpdatedAt = DateTime.tryParse(updatedAt);
    if (parsedUpdatedAt == null) {
      throw const FormatException('Invalid booking transition timestamp.');
    }
    return TechnicianBookingTransition(
      bookingId: bookingId,
      status: TechnicianJobStatus.fromDatabase(status),
      statusUpdatedAt: parsedUpdatedAt,
    );
  }
}

class SupabaseTechnicianJobRepository implements TechnicianJobRepository {
  SupabaseTechnicianJobRepository(
    SupabaseClient client, {
    String? Function()? currentUserId,
  }) : _client = client,
       _currentUserId = currentUserId ?? (() => client.auth.currentUser?.id);

  final SupabaseClient _client;
  final String? Function() _currentUserId;

  @override
  Future<List<TechnicianJob>> load({
    required String technicianProfileId,
  }) async {
    if (technicianProfileId.isEmpty ||
        _currentUserId() != technicianProfileId) {
      throw StateError('Signed-in user does not own these technician jobs.');
    }

    final response = await _client
        .from('bookings')
        .select(
          'id, service_category_id, service_categories(name), scheduled_at, '
          'status, accepted_at, rejected_at, cancelled_at, started_at, '
          'completed_at, status_updated_at, created_at',
        )
        .eq('technician_profile_id', technicianProfileId)
        .order('scheduled_at')
        .order('created_at', ascending: false);

    return response.map(TechnicianJob.fromRow).toList(growable: false);
  }

  @override
  Future<TechnicianJobDetail?> loadDetail({required String bookingId}) async {
    if (_currentUserId() == null) {
      throw StateError('A signed-in technician is required.');
    }
    final response = await _client.rpc(
      'get_booking_details',
      params: {'p_booking_id': bookingId},
    );
    if (response == null) return null;
    if (response is! Map<String, dynamic>) {
      throw const FormatException('Invalid booking detail response.');
    }
    final detail = TechnicianJobDetail.fromJson(response);
    if (detail.bookingId != bookingId) {
      throw const FormatException('Booking detail ID does not match request.');
    }
    return detail;
  }

  @override
  Future<TechnicianBookingTransition> transition({
    required String bookingId,
    required TechnicianJobStatus targetStatus,
    TechnicianRejectionReason? rejectionReason,
  }) async {
    if (_currentUserId() == null) {
      throw StateError('A signed-in technician is required.');
    }
    final validTarget = switch (targetStatus) {
      TechnicianJobStatus.inProgress ||
      TechnicianJobStatus.completed => rejectionReason == null,
      TechnicianJobStatus.awaitingQuote => rejectionReason == null,
      TechnicianJobStatus.rejected => rejectionReason != null,
      TechnicianJobStatus.pending ||
      TechnicianJobStatus.awaitingQuote ||
      TechnicianJobStatus.quoteSent ||
      TechnicianJobStatus.accepted ||
      TechnicianJobStatus.cancelled => false,
    };
    if (!validTarget) {
      throw ArgumentError('Invalid technician booking transition.');
    }

    final response = await _client.rpc(
      'transition_booking',
      params: {
        'p_booking_id': bookingId,
        'p_target_status': targetStatus.databaseValue,
        'p_reason_code': rejectionReason?.databaseValue,
      },
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException('Invalid booking transition response.');
    }
    final result = TechnicianBookingTransition.fromJson(response);
    if (result.bookingId != bookingId || result.status != targetStatus) {
      throw const FormatException(
        'Booking transition response does not match request.',
      );
    }
    return result;
  }
}
