import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/auth/data/auth_repository.dart';
import 'package:fixmatch/features/customer/application/customer_address_providers.dart';
import 'package:fixmatch/features/customer/application/customer_account_providers.dart';
import 'package:fixmatch/features/customer/data/customer_address_repository.dart';
import 'package:fixmatch/features/customer/data/customer_account_repository.dart';
import 'package:fixmatch/features/customer/presentation/screens/customer_account_profile_screen.dart';

void main() {
  late User user;
  late _FakeAuthRepository authRepository;
  late _FakeCustomerAccountRepository accountRepository;
  late _FakeCustomerAddressRepository addressRepository;

  setUpAll(() async {
    await Supabase.initialize(
      url: 'http://localhost:54321',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
        pkceAsyncStorage: _NoopPkceStorage(),
      ),
      debug: false,
    );
  });

  setUp(() {
    user = User.fromJson({
      'id': 'customer-profile-test',
      'app_metadata': <String, dynamic>{},
      'user_metadata': {'full_name': 'Test Customer'},
      'aud': 'authenticated',
      'email': 'customer@example.com',
      'created_at': '2026-01-01T00:00:00.000Z',
    })!;
    authRepository = _FakeAuthRepository(user);
    accountRepository = _FakeCustomerAccountRepository(
      const CustomerProfileRecord(
        fullName: 'Test Customer',
        phone: '0812345678',
      ),
    );
    addressRepository = _FakeCustomerAddressRepository();
  });

  testWidgets('loads profile data and saves changes to the existing profile', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authRepositoryProvider.overrideWithValue(authRepository),
          customerAccountRepositoryProvider.overrideWithValue(
            accountRepository,
          ),
          customerAddressRepositoryProvider.overrideWithValue(
            addressRepository,
          ),
        ],
        child: const MaterialApp(home: CustomerAccountProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test Customer'), findsWidgets);
    expect(find.text('customer@example.com'), findsWidgets);

    await tester.tap(
      find.byTooltip(
        '\u{0e41}\u{0e01}\u{0e49}\u{0e44}\u{0e02}\u{0e42}\u{0e1b}\u{0e23}\u{0e44}\u{0e1f}\u{0e25}\u{0e4c}',
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'Updated Customer',
    );
    final saveProfileButton = find.text(
      '\u{0e1a}\u{0e31}\u{0e19}\u{0e17}\u{0e36}\u{0e01}\u{0e02}\u{0e49}\u{0e2d}\u{0e21}\u{0e39}\u{0e25}',
    );
    await tester.ensureVisible(saveProfileButton);
    await tester.pumpAndSettle();
    await tester.tap(saveProfileButton);
    await tester.pumpAndSettle();

    expect(accountRepository.updatedFullName, 'Updated Customer');
    expect(find.text('Updated Customer'), findsWidgets);
  });

  testWidgets('invalid phone prevents customer profile save', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authRepositoryProvider.overrideWithValue(authRepository),
          customerAccountRepositoryProvider.overrideWithValue(
            accountRepository,
          ),
          customerAddressRepositoryProvider.overrideWithValue(
            addressRepository,
          ),
        ],
        child: const MaterialApp(home: CustomerAccountProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip(
        '\u{0e41}\u{0e01}\u{0e49}\u{0e44}\u{0e02}\u{0e42}\u{0e1b}\u{0e23}\u{0e44}\u{0e1f}\u{0e25}\u{0e4c}',
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), '08123456789');
    final saveButton = find.text(
      '\u{0e1a}\u{0e31}\u{0e19}\u{0e17}\u{0e36}\u{0e01}\u{0e02}\u{0e49}\u{0e2d}\u{0e21}\u{0e39}\u{0e25}',
    );
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(find.text('กรุณากรอกเบอร์โทรศัพท์ให้ถูกต้อง'), findsOneWidget);
    expect(accountRepository.updatedFullName, isNull);
    expect(accountRepository.updatedPhone, isNull);
  });

  testWidgets('empty optional customer profile phone remains valid', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authRepositoryProvider.overrideWithValue(authRepository),
          customerAccountRepositoryProvider.overrideWithValue(
            accountRepository,
          ),
          customerAddressRepositoryProvider.overrideWithValue(
            addressRepository,
          ),
        ],
        child: const MaterialApp(home: CustomerAccountProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip(
        '\u{0e41}\u{0e01}\u{0e49}\u{0e44}\u{0e02}\u{0e42}\u{0e1b}\u{0e23}\u{0e44}\u{0e1f}\u{0e25}\u{0e4c}',
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), '');
    final saveButton = find.text(
      '\u{0e1a}\u{0e31}\u{0e19}\u{0e17}\u{0e36}\u{0e01}\u{0e02}\u{0e49}\u{0e2d}\u{0e21}\u{0e39}\u{0e25}',
    );
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(accountRepository.updatedPhone, '');
    expect(find.text('กรุณากรอกเบอร์โทรศัพท์ให้ถูกต้อง'), findsNothing);
  });

  testWidgets('validates and creates an address, then refreshes the list', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authRepositoryProvider.overrideWithValue(authRepository),
          customerAccountRepositoryProvider.overrideWithValue(
            accountRepository,
          ),
          customerAddressRepositoryProvider.overrideWithValue(
            addressRepository,
          ),
        ],
        child: const MaterialApp(home: CustomerAccountProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final addButton = find.byKey(const ValueKey('addCustomerAddressButton'));
    await tester.scrollUntilVisible(
      addButton,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final saveButton = find.byKey(const ValueKey('saveCustomerAddressButton'));
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(addressRepository.createdAddress, isNull);

    const values = {
      'customerAddressLabelField': 'Home',
      'customerAddressRecipientField': 'Test Recipient',
      'customerAddressPhoneField': '0812345678',
      'customerAddressLineField': '99/1 Sukhumvit Road',
      'customerAddressSubdistrictField': 'Khlong Tan',
      'customerAddressDistrictField': 'Watthana',
      'customerAddressProvinceField': 'Bangkok',
      'customerAddressPostalCodeField': '10110',
      'customerAddressDetailsField': 'White gate',
    };
    for (final entry in values.entries) {
      await tester.enterText(find.byKey(ValueKey(entry.key)), entry.value);
    }
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(addressRepository.createdAddress?.label, 'Home');
    expect(addressRepository.createdAddress?.additionalDetails, 'White gate');
    expect(find.text('Home'), findsWidgets);
    expect(find.byKey(const ValueKey('defaultAddressBadge')), findsOneWidget);
  });

  testWidgets('retry reloads addresses after a temporary repository error', (
    tester,
  ) async {
    addressRepository.shouldFailLoad = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authRepositoryProvider.overrideWithValue(authRepository),
          customerAccountRepositoryProvider.overrideWithValue(
            accountRepository,
          ),
          customerAddressRepositoryProvider.overrideWithValue(
            addressRepository,
          ),
        ],
        child: const MaterialApp(home: CustomerAccountProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final retryButton = find.byKey(
      const ValueKey('retryCustomerAddressesButton'),
    );
    await tester.scrollUntilVisible(
      retryButton,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(retryButton, findsOneWidget);

    addressRepository.shouldFailLoad = false;
    await tester.tap(retryButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('emptyCustomerAddresses')),
      findsOneWidget,
    );
    expect(addressRepository.loadCount, greaterThanOrEqualTo(2));
  });

  testWidgets('sets a default address and deletes after confirmation', (
    tester,
  ) async {
    addressRepository.addresses = [
      _address(id: 'home', label: 'Home', isDefault: true),
      _address(id: 'work', label: 'Work', isDefault: false),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authRepositoryProvider.overrideWithValue(authRepository),
          customerAccountRepositoryProvider.overrideWithValue(
            accountRepository,
          ),
          customerAddressRepositoryProvider.overrideWithValue(
            addressRepository,
          ),
        ],
        child: const MaterialApp(home: CustomerAccountProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final setDefault = find.byKey(const ValueKey('setDefaultAddress-work'));
    await tester.scrollUntilVisible(
      setDefault,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(setDefault);
    await tester.pumpAndSettle();
    await tester.tap(setDefault);
    await tester.pumpAndSettle();
    expect(
      addressRepository.addresses.singleWhere((a) => a.id == 'work').isDefault,
      isTrue,
    );

    final deleteButton = find.byKey(
      const ValueKey('deleteCustomerAddress-work'),
    );
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmDeleteAddressButton')));
    await tester.pumpAndSettle();
    expect(addressRepository.addresses.map((a) => a.id), ['home']);
  });

  testWidgets('sign out clears the session and navigates to login', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        GoRoute(
          path: '/profile',
          name: 'profile',
          builder: (context, state) => const CustomerAccountProfileScreen(),
        ),
        GoRoute(
          path: '/login',
          name: AppRoute.loginEmail,
          builder: (context, state) =>
              const Scaffold(body: Text('Login route')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authRepositoryProvider.overrideWithValue(authRepository),
          customerAccountRepositoryProvider.overrideWithValue(
            accountRepository,
          ),
          customerAddressRepositoryProvider.overrideWithValue(
            addressRepository,
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final logoutIcon = find.byIcon(Icons.logout_rounded);
    await tester.scrollUntilVisible(
      logoutIcon,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(logoutIcon);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(authRepository.didSignOut, isTrue);
    expect(find.text('Login route'), findsOneWidget);
  });
}

CustomerAddress _address({
  required String id,
  required String label,
  required bool isDefault,
}) => CustomerAddress(
  id: id,
  userId: 'customer-profile-test',
  label: label,
  recipientName: 'Test Recipient',
  phone: '0812345678',
  addressLine: '99 Sukhumvit Road',
  subdistrict: 'Watthana',
  district: 'Watthana',
  province: 'Bangkok',
  postalCode: '10110',
  isDefault: isDefault,
);

class _FakeCustomerAddressRepository implements CustomerAddressRepository {
  List<CustomerAddress> addresses = [];
  CustomerAddressInput? createdAddress;
  int _nextId = 0;
  int loadCount = 0;
  bool shouldFailLoad = false;

  @override
  Future<List<CustomerAddress>> loadAddresses({required String userId}) async {
    loadCount++;
    if (shouldFailLoad) throw StateError('Temporary test failure');
    return List.unmodifiable(
      addresses.where((address) => address.userId == userId),
    );
  }

  @override
  Future<void> createAddress({required CustomerAddressInput address}) async {
    createdAddress = address;
    final isFirst = addresses.isEmpty;
    addresses = [
      ...addresses,
      CustomerAddress(
        id: 'new-${_nextId++}',
        userId: 'customer-profile-test',
        label: address.label,
        recipientName: address.recipientName,
        phone: address.phone,
        addressLine: address.addressLine,
        subdistrict: address.subdistrict,
        district: address.district,
        province: address.province,
        postalCode: address.postalCode,
        additionalDetails: address.additionalDetails,
        isDefault: isFirst,
      ),
    ];
  }

  @override
  Future<void> setDefaultAddress({required String addressId}) async {
    addresses = addresses
        .map(
          (address) => CustomerAddress(
            id: address.id,
            userId: address.userId,
            label: address.label,
            recipientName: address.recipientName,
            phone: address.phone,
            addressLine: address.addressLine,
            subdistrict: address.subdistrict,
            district: address.district,
            province: address.province,
            postalCode: address.postalCode,
            additionalDetails: address.additionalDetails,
            isDefault: address.id == addressId,
          ),
        )
        .toList();
  }

  @override
  Future<void> deleteAddress({required String addressId}) async {
    addresses = addresses.where((address) => address.id != addressId).toList();
  }
}

class _FakeCustomerAccountRepository implements CustomerAccountRepository {
  _FakeCustomerAccountRepository(this.profile);

  CustomerProfileRecord profile;
  String? updatedFullName;
  String? updatedPhone;

  @override
  Future<CustomerProfileRecord?> loadProfile({
    required String profileId,
  }) async => profile;

  @override
  Future<CustomerProfileRecord> updateProfile({
    required String profileId,
    required String fullName,
    required String phone,
  }) async {
    updatedFullName = fullName;
    updatedPhone = phone;
    profile = CustomerProfileRecord(fullName: fullName, phone: phone);
    return profile;
  }
}

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.user);

  final User user;
  bool didSignOut = false;

  @override
  User? get currentUser => user;

  @override
  Session? get currentSession => null;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required Map<String, dynamic> metadata,
  }) => throw UnimplementedError();

  @override
  Future<bool> emailExists(String email) => throw UnimplementedError();

  @override
  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> signOut() async {
    didSignOut = true;
  }
}

class _NoopPkceStorage extends GotrueAsyncStorage {
  const _NoopPkceStorage();

  @override
  Future<String?> getItem({required String key}) async => null;

  @override
  Future<void> setItem({required String key, required String value}) async {}

  @override
  Future<void> removeItem({required String key}) async {}
}
