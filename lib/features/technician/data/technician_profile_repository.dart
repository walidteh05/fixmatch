import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class TechnicianProfileRecord {
  const TechnicianProfileRecord({
    required this.fullName,
    required this.phone,
    required this.status,
    required this.bio,
    required this.yearsExperience,
    required this.serviceArea,
    required this.serviceRadiusKm,
    required this.categories,
    required this.avatarPath,
    required this.avatarColumnAvailable,
  });

  final String? fullName;
  final String? phone;
  final String? status;
  final String? bio;
  final int? yearsExperience;
  final String? serviceArea;
  final int? serviceRadiusKm;
  final List<String> categories;
  final String? avatarPath;
  final bool avatarColumnAvailable;
}

class TechnicianProfileSaveException implements Exception {
  const TechnicianProfileSaveException({
    required this.accountDetailsSaved,
    required this.cause,
  });

  final bool accountDetailsSaved;
  final Object cause;

  bool get isPartialSave => accountDetailsSaved;

  @override
  String toString() => isPartialSave
      ? 'Account name and phone were saved, but technician details could not be confirmed: $cause'
      : 'Could not confirm the account details save; technician details were not attempted: $cause';
}

class TechnicianAvatarCleanupException implements Exception {
  const TechnicianAvatarCleanupException({
    required this.message,
    required this.cause,
  });

  final String message;
  final Object cause;

  @override
  String toString() => '$message: $cause';
}

abstract interface class TechnicianProfileRepository {
  Future<TechnicianProfileRecord> load({required String profileId});
  Future<void> save({
    required String profileId,
    required String fullName,
    required String phone,
    required String bio,
    required int yearsExperience,
    required String serviceArea,
    required int serviceRadiusKm,
  });
  Future<String> avatarUrl(String path);
  Future<void> updateAvatar({
    required String profileId,
    required Uint8List bytes,
    required String extension,
  });
  Future<void> removeAvatar({required String profileId});
}

class SupabaseTechnicianProfileRepository
    implements TechnicianProfileRepository {
  SupabaseTechnicianProfileRepository(
    SupabaseClient client, {
    String? Function()? currentUserId,
  }) : _client = client,
       _currentUserId = currentUserId ?? (() => client.auth.currentUser?.id);

  final SupabaseClient _client;
  final String? Function() _currentUserId;
  static const _bucket = 'technician-portfolio';
  static const _maxAvatarBytes = 5 * 1024 * 1024;

  int? _asInt(Object? value) => value is num ? value.toInt() : null;

  void _requireOwner(String profileId) {
    if (_currentUserId() != profileId) {
      throw StateError('Signed-in user does not own this profile.');
    }
  }

  @override
  Future<TechnicianProfileRecord> load({required String profileId}) async {
    _requireOwner(profileId);
    final profile = await _client
        .from('profiles')
        .select('full_name, phone')
        .eq('id', profileId)
        .maybeSingle();
    final tech = await _client
        .from('technician_profiles')
        .select(
          'status, bio, years_experience, service_area, service_radius_km',
        )
        .eq('profile_id', profileId)
        .maybeSingle();
    if (profile == null || tech == null) {
      throw StateError(
        'Technician profile data is unavailable for this account.',
      );
    }
    var avatarAvailable = true;
    String? avatarPath;
    try {
      final row = await _client
          .from('technician_profiles')
          .select('avatar_path')
          .eq('profile_id', profileId)
          .maybeSingle();
      avatarPath = row?['avatar_path'] as String?;
    } on PostgrestException catch (error) {
      if (error.code == '42703' || error.code == 'PGRST204') {
        avatarAvailable = false;
      } else {
        rethrow;
      }
    }
    final categoryRows = await _client
        .from('technician_service_categories')
        .select('category_id')
        .eq('technician_profile_id', profileId);
    final categoryIds = categoryRows
        .map((row) => row['category_id'])
        .whereType<Object>()
        .toList();
    final categories = categoryIds.isEmpty
        ? <String>[]
        : (await _client
                  .from('service_categories')
                  .select('id, name')
                  .inFilter('id', categoryIds))
              .map((row) => row['name']?.toString())
              .whereType<String>()
              .toList();
    return TechnicianProfileRecord(
      fullName: profile['full_name']?.toString(),
      phone: profile['phone']?.toString(),
      status: tech['status']?.toString(),
      bio: tech['bio']?.toString(),
      yearsExperience: _asInt(tech['years_experience']),
      serviceArea: tech['service_area']?.toString(),
      serviceRadiusKm: _asInt(tech['service_radius_km']),
      categories: categories,
      avatarPath: avatarPath,
      avatarColumnAvailable: avatarAvailable,
    );
  }

  @override
  Future<void> save({
    required String profileId,
    required String fullName,
    required String phone,
    required String bio,
    required int yearsExperience,
    required String serviceArea,
    required int serviceRadiusKm,
  }) async {
    _requireOwner(profileId);
    late final Map<String, dynamic>? updatedProfile;
    try {
      updatedProfile = await _client
          .from('profiles')
          .update({'full_name': fullName, 'phone': phone})
          .eq('id', profileId)
          .select('id, full_name, phone')
          .maybeSingle();
    } catch (error) {
      throw TechnicianProfileSaveException(
        accountDetailsSaved: false,
        cause: error,
      );
    }
    if (updatedProfile == null ||
        updatedProfile['id'] != profileId ||
        updatedProfile['full_name'] != fullName ||
        updatedProfile['phone'] != phone) {
      throw StateError('Supabase did not confirm the saved account details.');
    }
    try {
      final updatedTechnician = await _client
          .from('technician_profiles')
          .update({
            'bio': bio,
            'years_experience': yearsExperience,
            'service_area': serviceArea,
            'service_radius_km': serviceRadiusKm,
          })
          .eq('profile_id', profileId)
          .select(
            'profile_id, bio, years_experience, service_area, service_radius_km',
          )
          .maybeSingle();
      if (updatedTechnician == null ||
          updatedTechnician['profile_id'] != profileId ||
          updatedTechnician['bio'] != bio ||
          _asInt(updatedTechnician['years_experience']) != yearsExperience ||
          updatedTechnician['service_area'] != serviceArea ||
          _asInt(updatedTechnician['service_radius_km']) != serviceRadiusKm) {
        throw StateError(
          'Supabase did not confirm the saved technician details.',
        );
      }
    } catch (error) {
      throw TechnicianProfileSaveException(
        accountDetailsSaved: true,
        cause: error,
      );
    }
  }

  @override
  Future<String> avatarUrl(String path) {
    if (!_ownedPath(path, _currentUserId() ?? '')) {
      throw StateError('Avatar path does not belong to the signed-in user.');
    }
    return _client.storage.from(_bucket).createSignedUrl(path, 3600);
  }

  bool _ownedPath(String path, String id) =>
      id.isNotEmpty && path.startsWith('$id/avatar/') && !path.contains('..');

  bool _matchesImageType(Uint8List bytes, String extension) {
    final ext = extension.toLowerCase();
    if ((ext == 'jpg' || ext == 'jpeg') && bytes.length >= 3) {
      return bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff;
    }
    if (ext == 'png' && bytes.length >= 8) {
      return const [
        0x89,
        0x50,
        0x4e,
        0x47,
        0x0d,
        0x0a,
        0x1a,
        0x0a,
      ].asMap().entries.every((entry) => bytes[entry.key] == entry.value);
    }
    if (ext == 'webp' && bytes.length >= 12) {
      return String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
    }
    return false;
  }

  @override
  Future<void> updateAvatar({
    required String profileId,
    required Uint8List bytes,
    required String extension,
  }) async {
    _requireOwner(profileId);
    if (!const {
          'jpg',
          'jpeg',
          'png',
          'webp',
        }.contains(extension.toLowerCase()) ||
        bytes.isEmpty ||
        bytes.length > _maxAvatarBytes ||
        !_matchesImageType(bytes, extension)) {
      throw ArgumentError('Choose a valid JPG, PNG or WebP image up to 5 MB.');
    }
    final current = await _client
        .from('technician_profiles')
        .select('avatar_path')
        .eq('profile_id', profileId)
        .single();
    final oldPath = current['avatar_path'] as String?;
    if (oldPath != null && !_ownedPath(oldPath, profileId)) {
      throw StateError('Stored avatar path is outside the user folder.');
    }
    final path =
        '$profileId/avatar/${DateTime.now().toUtc().microsecondsSinceEpoch}.$extension';
    final contentType = switch (extension.toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      _ => 'image/webp',
    };
    final storage = _client.storage.from(_bucket);
    await storage.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: contentType),
    );
    Object? updateFailure;
    try {
      final updated = await _client
          .from('technician_profiles')
          .update({'avatar_path': path})
          .eq('profile_id', profileId)
          .select('profile_id, avatar_path')
          .maybeSingle();
      if (updated == null || updated['avatar_path'] != path) {
        throw StateError('Supabase did not confirm the saved avatar path.');
      }
    } catch (error) {
      updateFailure = error;
    }
    if (updateFailure != null) {
      Map<String, dynamic>? persisted;
      try {
        persisted = await _client
            .from('technician_profiles')
            .select('avatar_path')
            .eq('profile_id', profileId)
            .maybeSingle();
      } catch (verificationError) {
        throw TechnicianAvatarCleanupException(
          message: 'Avatar update outcome is unknown; the uploaded file was retained for safety',
          cause: Exception(
            '$updateFailure; verification failed: $verificationError',
          ),
        );
      }
      if (persisted?['avatar_path'] != path) {
        try {
          await storage.remove([path]);
        } catch (cleanupError) {
          throw TechnicianAvatarCleanupException(
            message:
                'Avatar update failed and the new file could not be cleaned up',
            cause: Exception('$updateFailure; cleanup failed: $cleanupError'),
          );
        }
        Error.throwWithStackTrace(updateFailure, StackTrace.current);
      }
    }
    if (oldPath != null && oldPath != path) {
      try {
        await storage.remove([oldPath]);
      } catch (error) {
        throw TechnicianAvatarCleanupException(
          message: 'The new avatar is active, but the previous file remains in Storage',
          cause: error,
        );
      }
    }
  }

  @override
  Future<void> removeAvatar({required String profileId}) async {
    _requireOwner(profileId);
    final row = await _client
        .from('technician_profiles')
        .select('avatar_path')
        .eq('profile_id', profileId)
        .single();
    final path = row['avatar_path'] as String?;
    if (path == null) {
      return;
    }
    if (!_ownedPath(path, profileId)) {
      throw StateError('Stored avatar path is outside the user folder.');
    }
    final cleared = await _client
        .from('technician_profiles')
        .update({'avatar_path': null})
        .eq('profile_id', profileId)
        .select('profile_id, avatar_path')
        .maybeSingle();
    if (cleared == null || cleared['avatar_path'] != null) {
      throw StateError('Supabase did not confirm the avatar path was cleared.');
    }
    try {
      await _client.storage.from(_bucket).remove([path]);
    } catch (error) {
      try {
        final restored = await _client
            .from('technician_profiles')
            .update({'avatar_path': path})
            .eq('profile_id', profileId)
            .select('profile_id, avatar_path')
            .maybeSingle();
        if (restored == null || restored['avatar_path'] != path) {
          throw StateError(
            'Supabase did not confirm restoration of avatar_path.',
          );
        }
      } catch (restoreError) {
        throw TechnicianAvatarCleanupException(
          message: 'Avatar reference was cleared, file deletion failed, and restoring the reference also failed',
          cause: Exception('$error; restore failed: $restoreError'),
        );
      }
      throw TechnicianAvatarCleanupException(
        message: 'Avatar deletion failed; the database reference was restored',
        cause: error,
      );
    }
  }
}
