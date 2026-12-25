import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/booking_counterpart_phone_repository.dart';
import '../data/native_phone_dialer.dart';

final bookingCounterpartPhoneRepositoryProvider =
    Provider<BookingCounterpartPhoneRepository>(
      (_) =>
          SupabaseBookingCounterpartPhoneRepository(Supabase.instance.client),
    );

final nativePhoneDialerProvider = Provider<NativePhoneDialer>(
  (_) => UrlLauncherPhoneDialer(),
);
