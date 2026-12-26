import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/booking_quotation_repository.dart';

final bookingQuotationRepositoryProvider = Provider<BookingQuotationRepository>(
  (_) => SupabaseBookingQuotationRepository(Supabase.instance.client),
);
