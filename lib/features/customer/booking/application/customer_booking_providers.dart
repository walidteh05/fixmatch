import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/customer_booking_image_repository.dart';
import '../data/customer_booking_repository.dart';
import '../domain/booking_models.dart';

final customerBookingRepositoryProvider = Provider<CustomerBookingRepository>(
  (_) => SupabaseCustomerBookingRepository(Supabase.instance.client),
);

final customerBookingImageRepositoryProvider =
    Provider<CustomerBookingImageRepository>(
      (_) => CustomerBookingImageRepository(
        SupabaseBookingImageDataSource(Supabase.instance.client),
      ),
    );

final technicianBookingCategoriesProvider = FutureProvider.autoDispose
    .family<List<BookingServiceCategory>, String>((ref, technicianProfileId) {
      return ref
          .watch(customerBookingRepositoryProvider)
          .loadTechnicianCategories(technicianProfileId: technicianProfileId);
    }, retry: (retryCount, error) => null);
