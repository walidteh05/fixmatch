import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/customer_address_repository.dart';

final customerAddressRepositoryProvider = Provider<CustomerAddressRepository>(
  (_) => SupabaseCustomerAddressRepository(Supabase.instance.client),
);

final customerAddressesProvider = FutureProvider.autoDispose
    .family<List<CustomerAddress>, String>((ref, userId) {
      return ref
          .watch(customerAddressRepositoryProvider)
          .loadAddresses(userId: userId);
    });
