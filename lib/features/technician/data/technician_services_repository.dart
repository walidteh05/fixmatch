import 'package:supabase_flutter/supabase_flutter.dart';

class TechnicianServiceCategory {
  const TechnicianServiceCategory({
    required this.id,
    required this.name,
    required this.slug,
    required this.description,
  });

  final String id;
  final String name;
  final String slug;
  final String? description;

  factory TechnicianServiceCategory.fromRow(Map<String, dynamic> row) {
    final id = row['id'];
    final name = row['name'];
    final slug = row['slug'];
    if (id is! String || name is! String || slug is! String) {
      throw const FormatException('Invalid service category row.');
    }
    return TechnicianServiceCategory(
      id: id,
      name: name,
      slug: slug,
      description: row['description'] as String?,
    );
  }
}

class TechnicianServicesSnapshot {
  const TechnicianServicesSnapshot({
    required this.available,
    required this.selectedIds,
  });

  final List<TechnicianServiceCategory> available;
  final Set<String> selectedIds;
}

class TechnicianServicesSaveException implements Exception {
  const TechnicianServicesSaveException({
    required this.message,
    required this.isPartial,
    required this.cause,
  });

  final String message;
  final bool isPartial;
  final Object cause;

  @override
  String toString() => '$message: $cause';
}

abstract interface class TechnicianServicesRepository {
  Future<TechnicianServicesSnapshot> load({required String profileId});

  Future<void> saveSelection({
    required String profileId,
    required Set<String> selectedIds,
  });
}

class SupabaseTechnicianServicesRepository
    implements TechnicianServicesRepository {
  SupabaseTechnicianServicesRepository(
    SupabaseClient client, {
    String? Function()? currentUserId,
  }) : _client = client,
       _currentUserId = currentUserId ?? (() => client.auth.currentUser?.id);

  final SupabaseClient _client;
  final String? Function() _currentUserId;

  void _requireOwner(String profileId) {
    if (profileId.isEmpty || _currentUserId() != profileId) {
      throw StateError('Signed-in user does not own these services.');
    }
  }

  Future<Set<String>> _readSelectedIds(String profileId) async {
    final rows = await _client
        .from('technician_service_categories')
        .select('category_id')
        .eq('technician_profile_id', profileId);
    return rows.map((row) {
      final id = row['category_id'];
      if (id is! String) {
        throw const FormatException('Invalid selected service category id.');
      }
      return id;
    }).toSet();
  }

  Future<List<TechnicianServiceCategory>> _readActiveCategories() async {
    final rows = await _client
        .from('service_categories')
        .select('id, name, slug, description')
        .eq('is_active', true)
        .order('name');
    return rows
        .map((row) => TechnicianServiceCategory.fromRow(row))
        .toList(growable: false);
  }

  @override
  Future<TechnicianServicesSnapshot> load({required String profileId}) async {
    _requireOwner(profileId);
    final results = await Future.wait<Object>([
      _readActiveCategories(),
      _readSelectedIds(profileId),
    ]);
    return TechnicianServicesSnapshot(
      available: results[0] as List<TechnicianServiceCategory>,
      selectedIds: results[1] as Set<String>,
    );
  }

  @override
  Future<void> saveSelection({
    required String profileId,
    required Set<String> selectedIds,
  }) async {
    _requireOwner(profileId);
    final existing = await _readSelectedIds(profileId);
    final added = selectedIds.difference(existing);
    final removed = existing.difference(selectedIds);
    final activeIds = (await _readActiveCategories())
        .map((item) => item.id)
        .toSet();
    if (!activeIds.containsAll(added)) {
      throw StateError('Only active service categories can be added.');
    }

    if (added.isEmpty && removed.isEmpty) return;

    if (added.isNotEmpty) {
      try {
        final inserted = await _client
            .from('technician_service_categories')
            .insert(
              added
                  .map(
                    (categoryId) => {
                      'technician_profile_id': profileId,
                      'category_id': categoryId,
                    },
                  )
                  .toList(),
            )
            .select('technician_profile_id, category_id');
        final insertedIds = inserted
            .where((row) => row['technician_profile_id'] == profileId)
            .map((row) => row['category_id'])
            .whereType<String>()
            .toSet();
        if (insertedIds.length != added.length ||
            !insertedIds.containsAll(added)) {
          throw StateError('Supabase did not confirm all added services.');
        }
      } catch (error) {
        throw await _saveFailure(
          profileId: profileId,
          original: existing,
          message: 'Could not confirm the added services',
          cause: error,
        );
      }
    }

    if (removed.isNotEmpty) {
      try {
        final deleted = await _client
            .from('technician_service_categories')
            .delete()
            .eq('technician_profile_id', profileId)
            .inFilter('category_id', removed.toList())
            .select('technician_profile_id, category_id');
        final deletedIds = deleted
            .where((row) => row['technician_profile_id'] == profileId)
            .map((row) => row['category_id'])
            .whereType<String>()
            .toSet();
        if (deletedIds.length != removed.length ||
            !deletedIds.containsAll(removed)) {
          throw StateError('Supabase did not confirm all removed services.');
        }
      } catch (error) {
        throw await _saveFailure(
          profileId: profileId,
          original: existing,
          message: added.isEmpty ? 'Could not confirm the removed services' : 'Services were added, but removed services could not be confirmed',
          cause: error,
        );
      }
    }

    late final Set<String> persisted;
    try {
      persisted = await _readSelectedIds(profileId);
    } catch (error) {
      throw await _saveFailure(
        profileId: profileId,
        original: existing,
        message: 'Could not verify the saved service list',
        cause: error,
      );
    }
    if (persisted.length != selectedIds.length ||
        !persisted.containsAll(selectedIds)) {
      throw await _saveFailure(
        profileId: profileId,
        original: existing,
        message: 'Saved services do not match the selected list',
        cause: StateError('Supabase returned a different saved selection.'),
      );
    }
  }

  Future<TechnicianServicesSaveException> _saveFailure({
    required String profileId,
    required Set<String> original,
    required String message,
    required Object cause,
  }) async {
    try {
      final actual = await _readSelectedIds(profileId);
      final partial =
          actual.difference(original).isNotEmpty ||
          original.difference(actual).isNotEmpty;
      return TechnicianServicesSaveException(
        message: partial
            ? '$message. Some changes were saved; the service list was refreshed.'
            : '$message. No changes were confirmed.',
        isPartial: partial,
        cause: cause,
      );
    } catch (verificationError) {
      return TechnicianServicesSaveException(
        message:
            '$message. Save status is unknown; refresh the service list before trying again.',
        isPartial: true,
        cause: Exception('$cause; verification failed: $verificationError'),
      );
    }
  }
}
