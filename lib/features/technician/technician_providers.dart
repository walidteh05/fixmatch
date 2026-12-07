import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/technician_registration_repository.dart';
import 'data/technician_profile_repository.dart';
import 'data/technician_services_repository.dart';
import 'data/technician_job_repository.dart';
import 'domain/technician_job.dart';
import 'domain/technician_job_detail.dart';

final technicianRegistrationRepositoryProvider =
    Provider<TechnicianRegistrationRepository>(
      (_) => SupabaseTechnicianRegistrationRepository(Supabase.instance.client),
    );

final technicianProfileRepositoryProvider =
    Provider<TechnicianProfileRepository>(
      (_) => SupabaseTechnicianProfileRepository(Supabase.instance.client),
    );

final technicianProfileProvider =
    FutureProvider.family<TechnicianProfileRecord, String>((ref, profileId) {
      return ref
          .watch(technicianProfileRepositoryProvider)
          .load(profileId: profileId);
    });

final technicianServicesRepositoryProvider =
    Provider<TechnicianServicesRepository>(
      (_) => SupabaseTechnicianServicesRepository(Supabase.instance.client),
    );

final technicianServicesProvider =
    FutureProvider.family<TechnicianServicesSnapshot, String>((ref, profileId) {
      return ref
          .watch(technicianServicesRepositoryProvider)
          .load(profileId: profileId);
    });

final technicianJobRepositoryProvider = Provider<TechnicianJobRepository>(
  (_) => SupabaseTechnicianJobRepository(Supabase.instance.client),
);

final technicianJobsProvider =
    FutureProvider.family<List<TechnicianJob>, String>((ref, profileId) {
      return ref
          .watch(technicianJobRepositoryProvider)
          .load(technicianProfileId: profileId);
    });

final technicianJobDetailProvider =
    FutureProvider.family<TechnicianJobDetail?, String>((ref, bookingId) {
      return ref
          .watch(technicianJobRepositoryProvider)
          .loadDetail(bookingId: bookingId);
    });
