import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/customer/application/customer_address_providers.dart';
import 'package:fixmatch/features/customer/booking/application/customer_booking_providers.dart';
import 'package:fixmatch/features/customer/booking/data/customer_booking_repository.dart';
import 'package:fixmatch/features/customer/booking/domain/booking_models.dart';
import 'package:fixmatch/features/customer/booking/presentation/screens/booking_confirmation_screen.dart';
import 'package:fixmatch/features/customer/booking/presentation/screens/customer_booking_screen.dart';
import 'package:fixmatch/features/customer/booking/presentation/screens/customer_booking_review_screen.dart';
import 'package:fixmatch/features/customer/booking/presentation/widgets/booking_progress_stepper.dart';
import 'package:fixmatch/features/customer/booking/presentation/widgets/customer_booking_image_picker.dart';
import 'package:fixmatch/features/customer/data/customer_address_repository.dart';

const _customerId = '11111111-1111-4111-8111-111111111111';
const _technicianId = '22222222-2222-4222-8222-222222222222';
const _categoryId = '33333333-3333-4333-8333-333333333333';
const _addressId = '44444444-4444-4444-8444-444444444444';

final _user = User.fromJson({
  'id': _customerId,
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
  'aud': 'authenticated',
  'created_at': '2026-01-01T00:00:00.000Z',
});

const _category = BookingServiceCategory(
  id: _categoryId,
  name: 'Electrical repair',
  slug: 'electrical-repair',
);

const _address = CustomerAddress(
  id: _addressId,
  userId: _customerId,
  label: 'Home',
  recipientName: 'Test Customer',
  phone: '0800000000',
  addressLine: '1 Test Road',
  subdistrict: 'Test Subdistrict',
  district: 'Test District',
  province: 'Test Province',
  postalCode: '10110',
  isDefault: true,
);

void main() {
  test('request maps to the create_booking RPC contract', () {
    final scheduledAt = DateTime.utc(2027, 1, 2, 3, 4);
    final request = CreateBookingRequest(
      technicianProfileId: _technicianId,
      serviceCategoryId: _categoryId,
      addressId: _addressId,
      scheduledAt: scheduledAt,
      problemDescription: '  leaking tap  ',
    );

    expect(request.toRpcParameters(), {
      'p_technician_profile_id': _technicianId,
      'p_service_category_id': _categoryId,
      'p_address_id': _addressId,
      'p_scheduled_at': '2027-01-02T03:04:00.000Z',
      'p_problem_description': 'leaking tap',
    });
  });

  testWidgets('shows validation errors and does not submit incomplete input', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository();
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(repository, router));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('reviewBookingButton')));
    await tester.pumpAndSettle();

    expect(find.text('Choose a service category.'), findsOneWidget);
    expect(find.text('Describe the problem to continue.'), findsOneWidget);
    expect(find.text('Choose an address.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('chooseBookingDateButton')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Choose a date and time.'), findsOneWidget);
    expect(repository.createCalls, 0);
  });

  testWidgets('booking redesign fits narrow, standard and wide viewports', (
    tester,
  ) async {
    final router = _router();
    addTearDown(router.dispose);
    final repository = _FakeBookingRepository();

    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(_app(repository, router));
      await tester.pumpAndSettle();

      expect(find.byType(BookingProgressStepper), findsOneWidget);
      expect(
        find.byKey(const ValueKey('bookingServiceCategoryGrid')),
        findsOneWidget,
      );
      final categoryGrid = tester.widget<GridView>(
        find.byKey(const ValueKey('bookingServiceCategoryGrid')),
      );
      expect(
        (categoryGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        width == 320 ? 2 : 3,
      );
      expect(find.byKey(const ValueKey('bookingProblemField')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chooseBookingDateButton')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('chooseBookingTimeButton')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('reviewBookingButton')), findsOneWidget);
      expect(find.text('รูปภาพประกอบ (0/5)'), findsOneWidget);
      if (width == 390) {
        await tester.tap(
          find.byKey(const ValueKey('bookingCategory-$_categoryId')),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('bookingProblemField')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('0 / 4,000'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('bookingProblemField')),
          'abc',
        );
        await tester.pumpAndSettle();
        expect(find.text('3 / 4,000'), findsOneWidget);
      }
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('image attachment is capped at five and can be removed', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final images = _testImages(6);
    final picker = _FakeCustomerBookingImagePicker(images);
    final router = _router(imagePicker: picker);
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(_FakeBookingRepository(), router));
    await tester.pumpAndSettle();
    await _scrollToBookingAttachment(tester);

    expect(find.text('รูปภาพประกอบ (0/5)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('addBookingImageButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pickBookingGalleryButton')));
    await tester.pumpAndSettle();

    expect(find.text('รูปภาพประกอบ (5/5)'), findsOneWidget);
    expect(find.byKey(const ValueKey('addBookingImageButton')), findsNothing);
    expect(
      find.byKey(const ValueKey('bookingImageThumbnail-0')),
      findsOneWidget,
    );
    expect(find.textContaining('แนบรูปได้สูงสุด 5 รูป'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bookingImageThumbnail-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bookingImagePreview-0')), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('closeBookingImagePreviewButton')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('removeBookingImageButton-0')));
    await tester.pumpAndSettle();
    expect(find.text('รูปภาพประกอบ (4/5)'), findsOneWidget);
    await _scrollToAddImageButton(tester);
    expect(find.byKey(const ValueKey('addBookingImageButton')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('addBookingImageButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pickBookingGalleryButton')));
    await tester.pumpAndSettle();
    expect(find.text('รูปภาพประกอบ (5/5)'), findsOneWidget);
  });

  testWidgets('canceling the native picker preserves attachment state', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final router = _router(imagePicker: _FakeCustomerBookingImagePicker([]));
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(_FakeBookingRepository(), router));
    await tester.pumpAndSettle();
    await _scrollToBookingAttachment(tester);

    await tester.tap(find.byKey(const ValueKey('addBookingImageButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pickBookingGalleryButton')));
    await tester.pumpAndSettle();

    expect(find.text('รูปภาพประกอบ (0/5)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected images appear in review and remain after back', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final images = _testImages(1);
    final router = _router(
      imagePicker: _FakeCustomerBookingImagePicker(images),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(_FakeBookingRepository(), router));
    await tester.pumpAndSettle();
    await _scrollToBookingAttachment(tester);
    await tester.tap(find.byKey(const ValueKey('addBookingImageButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pickBookingGalleryButton')));
    await tester.pumpAndSettle();

    await _fillAndOpenReview(tester);
    expect(find.text('รูปภาพประกอบ (1 รูป)'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bookingImageTemporaryNotice')),
      findsOneWidget,
    );
    expect(find.textContaining('รูปภาพยังไม่ถูกส่งให้ช่าง'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reviewBookingBackButton')));
    await tester.pumpAndSettle();
    await _scrollToBookingAttachment(tester);
    expect(find.text('รูปภาพประกอบ (1/5)'), findsOneWidget);
  });

  testWidgets('reviews and submits once, then shows booking confirmation', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository();
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(repository, router));
    await tester.pumpAndSettle();
    await _fillAndOpenReview(tester);
    expect(find.byType(CustomerBookingReviewScreen), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bookingReviewSummaryBanner')),
      findsOneWidget,
    );
    expect(find.text('Electrical repair'), findsOneWidget);
    expect(find.text('The kitchen light is not working.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();

    expect(find.text('Booking request sent'), findsOneWidget);
    expect(find.byType(BookingProgressStepper), findsOneWidget);
    expect(find.text('booking-result-1'), findsOneWidget);
    expect(repository.createCalls, 1);
    expect(repository.lastRequest?.technicianProfileId, _technicianId);
    expect(repository.lastRequest?.serviceCategoryId, _categoryId);
    expect(repository.lastRequest?.addressId, _addressId);
    expect(
      repository.lastRequest?.problemDescription,
      'The kitchen light is not working.',
    );
  });

  testWidgets('back from review keeps the entered form values', (tester) async {
    _useStandardViewport(tester);
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(_FakeBookingRepository(), router));
    await tester.pumpAndSettle();
    await _fillAndOpenReview(tester);

    await tester.tap(find.byKey(const ValueKey('reviewBookingBackButton')));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerBookingScreen), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('bookingProblemField')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('bookingProblemField')))
          .controller
          ?.text,
      'The kitchen light is not working.',
    );
  });

  testWidgets('review layout fits 320, 390 and 800 pixel widths', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerBookingReviewScreen(
            review: CustomerBookingReviewArguments(
              technicianName: 'Test Technician',
              category: _category,
              address: _address,
              scheduledAt: DateTime.now().add(const Duration(days: 1)),
              problemDescription:
                  'A long problem description for layout testing.',
              onConfirm: () async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('confirmBookingButton')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bookingReviewSummaryBanner')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('confirm CTA disables while booking submission is pending', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository()..hold = Completer<void>();
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(repository, router));
    await tester.pumpAndSettle();
    await _fillAndOpenReview(tester);

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pump();
    expect(repository.createCalls, 1);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('confirmBookingButton')),
          )
          .onPressed,
      isNull,
    );

    repository.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Booking request sent'), findsOneWidget);
    expect(repository.createCalls, 1);
  });

  testWidgets('shows unavailable RPC error and permits a later retry', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository()
      ..createError = const PostgrestException(
        message: 'Function not found',
        code: 'PGRST202',
      );
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(repository, router));
    await tester.pumpAndSettle();

    await _fillAndOpenReview(tester);
    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Booking creation is not available yet. Please try again later.',
      ),
      findsOneWidget,
    );
    expect(repository.createCalls, 1);
    expect(find.text('Booking request sent'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();

    expect(repository.createCalls, 2);
    expect(find.text('Booking request sent'), findsOneWidget);
    expect(find.text('booking-result-1'), findsOneWidget);
  });

  testWidgets('does not claim success when confirmation data is missing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: BookingConfirmationScreen()),
    );
    expect(find.text('Confirmation unavailable'), findsOneWidget);
    expect(find.text('Booking request sent'), findsNothing);
  });
}

Future<void> _fillAndOpenReview(WidgetTester tester) async {
  await tester.ensureVisible(
    find.byKey(const ValueKey('bookingCategory-$_categoryId')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('bookingCategory-$_categoryId')));
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('bookingProblemField')),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const ValueKey('bookingProblemField')),
    'The kitchen light is not working.',
  );
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('bookingAddress-$_addressId')),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('bookingAddress-$_addressId')));
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('chooseBookingDateButton')),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('chooseBookingDateButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK').last);
  await tester.pumpAndSettle();

  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('chooseBookingTimeButton')),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('chooseBookingTimeButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK').last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('reviewBookingButton')));
  await tester.pumpAndSettle();
}

Future<void> _scrollToBookingAttachment(WidgetTester tester) async {
  await tester.ensureVisible(
    find.byKey(const ValueKey('addBookingImageButton')),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollToAddImageButton(WidgetTester tester) async {
  final horizontalList = tester.state<ScrollableState>(
    find.byType(Scrollable).last,
  );
  horizontalList.position.jumpTo(horizontalList.position.maxScrollExtent);
  await tester.pumpAndSettle();
}

void _useStandardViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app(_FakeBookingRepository repository, GoRouter router) =>
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(_user),
        customerBookingRepositoryProvider.overrideWithValue(repository),
        technicianBookingCategoriesProvider.overrideWith(
          (ref, technicianId) async =>
              technicianId == _technicianId ? const [_category] : const [],
        ),
        customerAddressesProvider.overrideWith(
          (ref, userId) async =>
              userId == _customerId ? const [_address] : const [],
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    );

GoRouter _router({CustomerBookingImagePicker? imagePicker}) => GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => CustomerBookingScreen(
        technicianProfileId: _technicianId,
        technicianName: 'Test Technician',
        imagePicker: imagePicker,
      ),
    ),
    GoRoute(
      path: '/confirmation',
      name: AppRoute.customerBookingConfirmation,
      builder: (context, state) => BookingConfirmationScreen(
        confirmation: state.extra as BookingConfirmation?,
      ),
    ),
    GoRoute(
      path: '/review',
      name: AppRoute.customerBookingReview,
      builder: (context, state) => CustomerBookingReviewScreen(
        review: state.extra as CustomerBookingReviewArguments?,
      ),
    ),
  ],
);

List<XFile> _testImages(int count) =>
    List.generate(count, (index) => XFile('C:\\test-images\\image-$index.png'));

class _FakeCustomerBookingImagePicker implements CustomerBookingImagePicker {
  _FakeCustomerBookingImagePicker(this.images);

  final List<XFile> images;
  int cameraCalls = 0;
  int galleryCalls = 0;

  @override
  Future<XFile?> takePhoto() async {
    cameraCalls++;
    return images.isEmpty ? null : images.first;
  }

  @override
  Future<List<XFile>> pickFromGallery() async {
    galleryCalls++;
    return images;
  }
}

class _FakeBookingRepository implements CustomerBookingRepository {
  int createCalls = 0;
  CreateBookingRequest? lastRequest;
  Object? createError;
  Completer<void>? hold;

  @override
  Future<List<BookingServiceCategory>> loadTechnicianCategories({
    required String technicianProfileId,
  }) async => const [_category];

  @override
  Future<String> createBooking(CreateBookingRequest request) async {
    createCalls++;
    lastRequest = request;
    await hold?.future;
    final error = createError;
    if (error != null) {
      createError = null;
      throw error;
    }
    return 'booking-result-1';
  }
}
