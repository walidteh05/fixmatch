import '../../reviews/domain/booking_review.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

class RecommendedTechnician {
  const RecommendedTechnician({
    required this.profileId,
    required this.fullName,
    required this.bio,
    required this.serviceArea,
    this.averageRating,
    this.reviewCount = 0,
    this.yearsExperience,
    this.serviceRadiusKm,
    required this.serviceCategories,
  });

  final double? averageRating;
  final int reviewCount;
  String get ratingLabel => reviewCount == 0
      ? 'ยังไม่มีรีวิว'
      : '⭐ ${averageRating!.toStringAsFixed(1)} ($reviewCount รีวิว)';
  final String profileId;
  final String fullName;
  final String? bio;
  final String? serviceArea;
  final int? yearsExperience;
  final int? serviceRadiusKm;
  final Set<String> serviceCategories;
}

abstract interface class CustomerMarketplaceRepository {
  Future<List<RecommendedTechnician>> loadRecommendedTechnicians();
}

class SupabaseCustomerMarketplaceRepository
    implements CustomerMarketplaceRepository {
  SupabaseCustomerMarketplaceRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<RecommendedTechnician>> loadRecommendedTechnicians() async {
    final response = await _client.rpc('get_customer_approved_technicians_v3');

    final technicians = <RecommendedTechnician>[];

    for (final row in response) {
      if (row is! Map<String, dynamic>) continue;

      final profileId = row['technician_profile_id'];
      final fullName = row['full_name'];

      if (profileId is! String ||
          fullName is! String ||
          fullName.trim().isEmpty) {
        continue;
      }

      final categoryNames = row['category_names'];
      final categories = categoryNames is List
          ? categoryNames
                .whereType<String>()
                .map((name) => name.trim())
                .where((name) => name.isNotEmpty)
                .toSet()
          : <String>{};

      final summary = parseRatingSummary(row);
      technicians.add(
        RecommendedTechnician(
          profileId: profileId,
          averageRating: summary.average,
          reviewCount: summary.count,
          fullName: fullName.trim(),
          bio: row['bio'] as String?,
          serviceArea: row['service_area'] as String?,
          yearsExperience: row['years_experience'] as int?,
          serviceRadiusKm: row['service_radius_km'] as int?,
          serviceCategories: categories,
        ),
      );
    }

    return technicians;
  }
}
