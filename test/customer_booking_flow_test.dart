import 'dart:async';

import 'dart:typed_data';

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
import 'package:fixmatch/features/customer/booking/data/customer_booking_image_repository.dart';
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

  test(
    'uploads JPEG, PNG and WebP with the required object extensions',
    () async {
      final dataSource = _FakeBookingImageDataSource();
      final images = await CustomerBookingImageRepository(dataSource)
          .prepareImages([
            _testImage(
              'tap.jpg',
              mimeType: 'image/jpeg',
              bytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0x00]),
            ),
            _testImage('pipe.png'),
            _testImage(
              'valve.webp',
              mimeType: 'image/webp',
              bytes: Uint8List.fromList([
                0x52,
                0x49,
                0x46,
                0x46,
                0x00,
                0x00,
                0x00,
                0x00,
                0x57,
                0x45,
                0x42,
                0x50,
              ]),
            ),
          ]);

      await CustomerBookingImageRepository(dataSource)
          .uploadImages(bookingId: 'booking-id', images: images);

      final paths = dataSource.reservations.values
          .map((row) => row['object_path'] as String)
          .toList();
      expect(paths, hasLength(3));
      expect(
        paths,
        everyElement(
          matches(RegExp(r'^booking-id/[0-9a-f-]+\.(jpg|png|webp)$')),
        ),
      );
      expect(paths.any((path) => path.endsWith('.jpg')), isTrue);
      expect(paths.any((path) => path.endsWith('.png')), isTrue);
      expect(paths.any((path) => path.endsWith('.webp')), isTrue);
      expect(dataSource.reservations.values, hasLength(3));
    },
  );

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
      findsNothing,
    );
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

  testWidgets('uploads one and five images after creating one booking', (
    tester,
  ) async {
    for (final imageCount in [1, 5]) {
      _useStandardViewport(tester);
      final repository = _FakeBookingRepository();
      final imageDataSource = _FakeBookingImageDataSource();
      final router = _router(
        imagePicker: _FakeCustomerBookingImagePicker(_testImages(imageCount)),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _app(repository, router, imageDataSource: imageDataSource),
      );
      await tester.pumpAndSettle();

      await _attachPickedImages(tester);
      await _fillAndOpenReview(tester);
      await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
      await tester.pumpAndSettle();

      expect(find.text('Booking request sent'), findsOneWidget);
      expect(repository.createCalls, 1, reason: '$imageCount images');
      expect(imageDataSource.reservations, hasLength(imageCount));
      expect(imageDataSource.objects, hasLength(imageCount));
      for (final row in imageDataSource.reservations.values) {
        expect(row['booking_id'], 'booking-result-1');
        expect(row['upload_status'], 'uploaded');
        expect(
          row['object_path'],
          matches(RegExp(r'^booking-result-1/[0-9a-f-]+\.png$')),
        );
      }
    }
  });

  testWidgets('rejects oversized and unsupported images before booking', (
    tester,
  ) async {
    final invalidFiles = [
      _testImage('too-large.png', bytes: _largePngBytes()),
      _testImage(
        'unsupported.gif',
        mimeType: 'image/gif',
        bytes: Uint8List.fromList('GIF89a'.codeUnits),
      ),
    ];

    for (var index = 0; index < invalidFiles.length; index++) {
      _useStandardViewport(tester);
      final repository = _FakeBookingRepository();
      final router = _router(
        imagePicker: _FakeCustomerBookingImagePicker([invalidFiles[index]]),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(_app(repository, router));
      await tester.pumpAndSettle();
      await _attachPickedImages(tester);
      await _fillAndOpenReview(tester);

      await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
      await tester.pumpAndSettle();

      expect(repository.createCalls, 0, reason: 'invalid image $index');
      expect(
        find.textContaining(index == 0 ? 'เกิน 5 MB' : 'ไม่รองรับ'),
        findsOneWidget,
      );
      expect(find.byType(CustomerBookingReviewScreen), findsOneWidget);
    }
  });

  testWidgets('reservation failure retries without creating another booking', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository();
    final imageDataSource = _FakeBookingImageDataSource()
      ..failReserveOrders.add(1);
    final router = _router(
      imagePicker: _FakeCustomerBookingImagePicker(_testImages(2)),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      _app(repository, router, imageDataSource: imageDataSource),
    );
    await tester.pumpAndSettle();
    await _attachPickedImages(tester);
    await _fillAndOpenReview(tester);

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();
    expect(repository.createCalls, 1);
    expect(find.textContaining('สร้างการจองสำเร็จแล้ว'), findsOneWidget);
    expect(find.text('ส่งรูปที่เหลืออีกครั้ง'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();

    expect(repository.createCalls, 1);
    expect(find.text('Booking request sent'), findsOneWidget);
    expect(imageDataSource.reservations, hasLength(2));
    expect(imageDataSource.objects, hasLength(2));
  });

  testWidgets('partial upload retries only unfinished image paths', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository();
    final imageDataSource = _FakeBookingImageDataSource()
      ..failUploadOrders.add(3);
    final router = _router(
      imagePicker: _FakeCustomerBookingImagePicker(_testImages(5)),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      _app(repository, router, imageDataSource: imageDataSource),
    );
    await tester.pumpAndSettle();
    await _attachPickedImages(tester);
    await _fillAndOpenReview(tester);

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();
    expect(repository.createCalls, 1);
    expect(find.textContaining('รูปที่ 3 ไม่สำเร็จ'), findsOneWidget);
    final initialReservations = Map<String, Map<String, dynamic>>.from(
      imageDataSource.reservations,
    );
    final initialUploads = List<String>.from(imageDataSource.uploadPaths);
    expect(initialReservations, hasLength(3));
    expect(initialUploads, hasLength(3));

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();

    expect(repository.createCalls, 1);
    expect(find.text('Booking request sent'), findsOneWidget);
    expect(imageDataSource.reservations, hasLength(5));
    expect(imageDataSource.uploadPaths, hasLength(6));
    for (final entry in initialReservations.entries) {
      expect(
        imageDataSource.reservations[entry.key]!['object_path'],
        entry.value['object_path'],
      );
    }
    expect(imageDataSource.objects, hasLength(5));
  });

  testWidgets(
    'retries after upload response FormatException using existing object',
    (tester) async {
      _useStandardViewport(tester);
      final repository = _FakeBookingRepository();
      final imageDataSource = _FakeBookingImageDataSource()
        ..failUploadAfterWriteOrders.add(1);
      final router = _router(
        imagePicker: _FakeCustomerBookingImagePicker(_testImages(2)),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _app(repository, router, imageDataSource: imageDataSource),
      );
      await tester.pumpAndSettle();
      await _attachPickedImages(tester);
      await _fillAndOpenReview(tester);

      await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
      await tester.pumpAndSettle();
      expect(repository.createCalls, 1);
      expect(imageDataSource.reservations, hasLength(1));
      expect(imageDataSource.objects, hasLength(1));
      expect(imageDataSource.uploadPaths, hasLength(1));
      expect(
        imageDataSource.reservations.values.single['upload_status'],
        'pending',
      );

      await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
      await tester.pumpAndSettle();

      expect(repository.createCalls, 1);
      expect(find.text('Booking request sent'), findsOneWidget);
      expect(imageDataSource.reservations, hasLength(2));
      expect(imageDataSource.objects, hasLength(2));
      expect(imageDataSource.uploadPaths, hasLength(2));
      expect(
        imageDataSource.reservations.values.every(
          (row) => row['upload_status'] == 'uploaded',
        ),
        isTrue,
      );
    },
  );

  testWidgets('metadata update retry reuses existing uploaded object', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository();
    final imageDataSource = _FakeBookingImageDataSource()
      ..failMarkOrders.add(1);
    final router = _router(
      imagePicker: _FakeCustomerBookingImagePicker(_testImages(1)),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      _app(repository, router, imageDataSource: imageDataSource),
    );
    await tester.pumpAndSettle();
    await _attachPickedImages(tester);
    await _fillAndOpenReview(tester);

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();
    expect(repository.createCalls, 1);
    expect(find.textContaining('ส่งรูปที่ 1 ไม่สำเร็จ'), findsOneWidget);
    expect(imageDataSource.uploadPaths, hasLength(1));
    expect(
      imageDataSource.reservations.values.single['upload_status'],
      'pending',
    );

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pumpAndSettle();

    expect(repository.createCalls, 1);
    expect(find.text('Booking request sent'), findsOneWidget);
    expect(imageDataSource.uploadPaths, hasLength(1));
    expect(
      imageDataSource.reservations.values.single['upload_status'],
      'uploaded',
    );
  });

  testWidgets('shows upload progress and blocks duplicate submission', (
    tester,
  ) async {
    _useStandardViewport(tester);
    final repository = _FakeBookingRepository();
    final imageDataSource = _FakeBookingImageDataSource()
      ..uploadGate = Completer<void>();
    final router = _router(
      imagePicker: _FakeCustomerBookingImagePicker(_testImages(1)),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      _app(repository, router, imageDataSource: imageDataSource),
    );
    await tester.pumpAndSettle();
    await _attachPickedImages(tester);
    await _fillAndOpenReview(tester);

    await tester.tap(find.byKey(const ValueKey('confirmBookingButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(repository.createCalls, 1);
    expect(find.text('กำลังอัปโหลดรูปภาพ 0/1'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('confirmBookingButton')),
          )
          .onPressed,
      isNull,
    );

    imageDataSource.uploadGate!.complete();
    await tester.pumpAndSettle();
    expect(repository.createCalls, 1);
    expect(find.text('Booking request sent'), findsOneWidget);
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

Widget _app(
  _FakeBookingRepository repository,
  GoRouter router, {
  BookingImageDataSource? imageDataSource,
}) => ProviderScope(
  overrides: [
    currentUserProvider.overrideWithValue(_user),
    customerBookingRepositoryProvider.overrideWithValue(repository),
    customerBookingImageRepositoryProvider.overrideWithValue(
      CustomerBookingImageRepository(
        imageDataSource ?? _FakeBookingImageDataSource(),
      ),
    ),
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
    List.generate(count, (index) => _testImage('image-$index.png'));

XFile _testImage(
  String name, {
  String mimeType = 'image/png',
  Uint8List? bytes,
}) => XFile.fromData(
  bytes ?? _pngBytes(),
  path: 'C:\\test-images\\$name',
  name: name,
  mimeType: mimeType,
);

Uint8List _pngBytes({int size = 16}) {
  final bytes = Uint8List(size);
  bytes.setRange(0, 8, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  return bytes;
}

Uint8List _largePngBytes() => _pngBytes(size: 5 * 1024 * 1024 + 1);

Future<void> _attachPickedImages(WidgetTester tester) async {
  await _scrollToBookingAttachment(tester);
  await tester.tap(find.byKey(const ValueKey('addBookingImageButton')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('pickBookingGalleryButton')));
  await tester.pumpAndSettle();
}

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

class _FakeBookingImageDataSource implements BookingImageDataSource {
  final reservations = <String, Map<String, dynamic>>{};
  final objects = <String, Uint8List>{};
  final uploadPaths = <String>[];
  final failReserveOrders = <int>{};
  final failUploadOrders = <int>{};
  final failUploadAfterWriteOrders = <int>{};
  final failMarkOrders = <int>{};
  Completer<void>? uploadGate;

  @override
  Future<Map<String, dynamic>?> loadReservation(String imageId) async {
    final row = reservations[imageId];
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  @override
  Future<void> reserve(Map<String, dynamic> values) async {
    final imageOrder = values['image_order'] as int;
    if (failReserveOrders.remove(imageOrder)) {
      throw StateError('fake reservation failure');
    }
    reservations[values['id'] as String] = Map<String, dynamic>.from(values);
  }

  @override
  Future<bool> objectExists(String path) async => objects.containsKey(path);

  @override
  Future<void> uploadObject(
    String path,
    Uint8List bytes,
    String contentType,
  ) async {
    uploadPaths.add(path);
    final reservation = reservations.values.firstWhere(
      (row) => row['object_path'] == path,
    );
    final imageOrder = reservation['image_order'] as int;
    if (failUploadOrders.remove(imageOrder)) {
      throw StateError('fake upload failure');
    }
    await uploadGate?.future;
    objects[path] = Uint8List.fromList(bytes);
    if (failUploadAfterWriteOrders.remove(imageOrder)) {
      throw const FormatException('fake response parse failure', 1);
    }
  }

  @override
  Future<Map<String, dynamic>?> markUploaded({
    required String imageId,
    required String bookingId,
  }) async {
    final row = reservations[imageId];
    if (row == null || row['booking_id'] != bookingId) return null;
    final imageOrder = row['image_order'] as int;
    if (failMarkOrders.remove(imageOrder)) {
      throw const PostgrestException(
        message: 'fake metadata confirmation failure',
        code: '42501',
      );
    }
    row['upload_status'] = 'uploaded';
    return Map<String, dynamic>.from(row);
  }
}
