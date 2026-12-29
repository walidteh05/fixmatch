import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/booking_additional_cost_repository.dart';

final bookingAdditionalCostRepositoryProvider =
    Provider<BookingAdditionalCostRepository>(
      (_) => SupabaseBookingAdditionalCostRepository(Supabase.instance.client),
    );
