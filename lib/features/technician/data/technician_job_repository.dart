import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/technician_job.dart';

abstract interface class TechnicianJobRepository {
  Future<List<TechnicianJob>> load({required String technicianProfileId});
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
}
