import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/customer_booking_history_repository.dart';
import '../data/customer_booking_images_repository.dart';
import '../domain/customer_booking_history_models.dart';

final customerBookingHistoryRepositoryProvider =
    Provider<CustomerBookingHistoryRepository>(
      (_) => SupabaseCustomerBookingHistoryRepository(Supabase.instance.client),
    );

final customerBookingHistoryProvider = FutureProvider.autoDispose
    .family<List<CustomerBookingHistoryItem>, String>((ref, customerId) {
      if (customerId.trim().isEmpty) {
        throw StateError('A signed-in customer is required.');
      }
      return ref.watch(customerBookingHistoryRepositoryProvider).loadHistory();
    });

final customerBookingDetailProvider = FutureProvider.autoDispose
    .family<CustomerBookingHistoryItem?, String>((ref, bookingId) {
      return ref
          .watch(customerBookingHistoryRepositoryProvider)
          .loadBooking(bookingId: bookingId);
    });

final customerBookingImagesRepositoryProvider =
    Provider<CustomerBookingImagesRepository>(
      (_) => CustomerBookingImagesRepository(
        SupabaseCustomerBookingImagesDataSource(Supabase.instance.client),
      ),
    );

final customerBookingImagesProvider = FutureProvider.autoDispose
    .family<List<CustomerBookingImage>, String>((ref, bookingId) {
      return ref
          .watch(customerBookingImagesRepositoryProvider)
          .loadImages(bookingId);
    });
