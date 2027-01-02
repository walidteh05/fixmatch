import '../../customer/application/customer_marketplace_providers.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_providers.dart';
import '../data/review_repository.dart';
import '../domain/booking_review.dart';

final reviewClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);

final Provider<ReviewRepository> reviewRepositoryProvider =
    Provider<ReviewRepository>((ref) {
      final account = ref.watch(currentUserProvider.select((user) => user?.id));
      final client = ref.watch(reviewClientProvider);
      return ReviewRepository(
        client,
        isCurrent: () =>
            ref.mounted &&
            account != null &&
            ref.read(currentUserProvider)?.id == account,
        onPublished: () =>
            ref.container.invalidate(recommendedTechniciansProvider),
        onChange: (id) {
          ref.container.invalidate(bookingReviewProvider(id));
          ref.container.invalidate(technicianReviewsProvider);
        },
      );
    });

final bookingReviewProvider = FutureProvider.autoDispose
    .family<BookingReview?, String>(
      (ref, id) => ref.watch(reviewRepositoryProvider).booking(id),
    );

final technicianReviewsProvider = FutureProvider.autoDispose
    .family<ReviewPage, ReviewQuery>(
      (ref, query) => ref.watch(reviewRepositoryProvider).technician(query),
    );

final technicianRatingProvider = FutureProvider.autoDispose
    .family<RatingSummary, String>(
      (ref, id) async => (await ref.watch(
        technicianReviewsProvider((technicianId: id, limit: 20, offset: 0))
            .future,
      )).summary,
    );
