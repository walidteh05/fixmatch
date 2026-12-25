import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fixmatch/features/phone/application/booking_phone_providers.dart';
import 'package:fixmatch/features/phone/data/booking_counterpart_phone_repository.dart';
import 'package:fixmatch/features/phone/data/native_phone_dialer.dart';
import 'package:fixmatch/features/phone/presentation/widgets/booking_phone_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('Booking phone status visibility', () {
    for (final status in <String?>[
      'awaiting_quote',
      'quote_sent',
      'accepted',
      'in_progress',
    ]) {
      testWidgets('shows phone button for $status', (tester) async {
        expect(isBookingPhoneCallableStatus(status), isTrue);
        await _pump(tester, status);
        if (find.byType(IconButton).evaluate().isEmpty) debugDumpApp();
        expect(find.byType(BookingPhoneButton), findsOneWidget);
        expect(find.byType(IconButton), findsOneWidget);
        expect(find.byTooltip('โทรหาคู่สนทนา'), findsOneWidget);
        expect(find.byKey(const ValueKey('phoneTestButton')), findsOneWidget);
      });
    }

    for (final status in [
      'pending',
      'completed',
      'rejected',
      'cancelled',
      'unknown',
      'awaitingQuote',
      'quoteSent',
      'inProgress',
      null,
    ]) {
      testWidgets('hides phone button for $status', (tester) async {
        expect(isBookingPhoneCallableStatus(status), isFalse);
        await _pump(tester, status);
        expect(find.byType(BookingPhoneButton), findsOneWidget);
        expect(find.byType(IconButton), findsNothing);
        expect(find.byKey(const ValueKey('phoneTestButton')), findsNothing);
      });
    }
  });

  test('validates Thai and +66 phone formats without accepting commands', () {
    expect(normalizeThaiPhoneNumber('081 234-5678'), '0812345678');
    expect(normalizeThaiPhoneNumber('+66 81-234-5678'), '+66812345678');
    expect(normalizeThaiPhoneNumber('02 123-4567'), '021234567');
    expect(normalizeThaiPhoneNumber('+66 2-123-4567'), '+6621234567');
    expect(normalizeThaiPhoneNumber(''), isNull);
    expect(normalizeThaiPhoneNumber('081234567'), isNull);
    expect(normalizeThaiPhoneNumber('0212345678'), isNull);
    expect(normalizeThaiPhoneNumber('08123456789'), isNull);
    expect(normalizeThaiPhoneNumber('0812345678;*123'), isNull);
    expect(normalizeThaiPhoneNumber('+1 555 000 0000'), isNull);
  });

  test('repository sends only the booking UUID to the phone RPC', () async {
    Uri? requestUri;
    String? requestBody;
    final httpClient = MockClient((request) async {
      requestUri = request.url;
      requestBody = request.body;
      return http.Response(
        jsonEncode('+66812345678'),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    });
    final client = SupabaseClient(
      'http://localhost',
      'test-anon-key',
      httpClient: httpClient,
    );
    final repository = SupabaseBookingCounterpartPhoneRepository(client);

    final phone = await repository.loadCounterpartPhone(bookingId: _bookingId);

    expect(phone, '+66812345678');
    expect(requestUri?.path, '/rest/v1/rpc/get_booking_counterpart_phone');
    expect(jsonDecode(requestBody!), {'p_booking_id': _bookingId});
  });

  test('repository preserves a nullable RPC result', () async {
    final httpClient = MockClient(
      (request) async => http.Response(
        'null',
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      ),
    );
    final repository = SupabaseBookingCounterpartPhoneRepository(
      SupabaseClient(
        'http://localhost',
        'test-anon-key',
        httpClient: httpClient,
      ),
    );

    expect(
      await repository.loadCounterpartPhone(bookingId: _bookingId),
      isNull,
    );
  });

  testWidgets('does not call RPC until tapped and opens dialer after success', (
    tester,
  ) async {
    final repository = _FakePhoneRepository(phone: '0812345678');
    final dialer = _FakeDialer();
    await _pump(tester, 'accepted', repository: repository, dialer: dialer);
    expect(repository.calls, 0);
    expect(dialer.phones, isEmpty);

    await tester.tap(find.byKey(const ValueKey('phoneTestButton')));
    await tester.pumpAndSettle();
    expect(repository.calls, 1);
    expect(repository.lastBookingId, _bookingId);
    expect(dialer.phones, ['0812345678']);
  });

  testWidgets('shows safe message for null or invalid phone', (tester) async {
    for (final phone in <String?>[null, 'call-me-now']) {
      final repository = _FakePhoneRepository(phone: phone);
      final dialer = _FakeDialer();
      await _pump(tester, 'accepted', repository: repository, dialer: dialer);
      await tester.tap(find.byKey(const ValueKey('phoneTestButton')));
      await tester.pumpAndSettle();
      expect(find.text('ยังไม่มีเบอร์โทรศัพท์สำหรับติดต่อ'), findsOneWidget);
      expect(dialer.phones, isEmpty);
    }
  });

  testWidgets('maps permission, network and dialer errors to Thai text', (
    tester,
  ) async {
    final permissionRepository = _FakePhoneRepository(
      error: const PostgrestException(message: 'denied', code: '42501'),
    );
    await _pump(tester, 'accepted', repository: permissionRepository);
    await tester.tap(find.byKey(const ValueKey('phoneTestButton')));
    await tester.pumpAndSettle();
    expect(
      find.text('ไม่สามารถโทรติดต่อได้ในสถานะงานปัจจุบัน'),
      findsOneWidget,
    );

    await _pump(
      tester,
      'accepted',
      repository: _FakePhoneRepository(error: const SocketException('offline')),
    );
    await tester.tap(find.byKey(const ValueKey('phoneTestButton')));
    await tester.pumpAndSettle();
    expect(find.text('ไม่สามารถเชื่อมต่อได้ กรุณาลองอีกครั้ง'), findsOneWidget);

    await _pump(
      tester,
      'accepted',
      repository: _FakePhoneRepository(phone: '0812345678'),
      dialer: _FakeDialer(result: false),
    );
    await tester.tap(find.byKey(const ValueKey('phoneTestButton')));
    await tester.pumpAndSettle();
    expect(find.text('ไม่สามารถเปิดแอปโทรศัพท์ได้'), findsOneWidget);
  });

  testWidgets('prevents a second tap while RPC is pending', (tester) async {
    final gate = Completer<void>();
    final repository = _FakePhoneRepository(phone: '0812345678', gate: gate);
    final dialer = _FakeDialer();
    await _pump(tester, 'in_progress', repository: repository, dialer: dialer);
    await tester.tap(find.byKey(const ValueKey('phoneTestButton')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('phoneTestButton')));
    expect(repository.calls, 1);
    gate.complete();
    await tester.pumpAndSettle();
    expect(dialer.phones, ['0812345678']);
  });
}

Future<void> _pump(
  WidgetTester tester,
  String? status, {
  _FakePhoneRepository? repository,
  _FakeDialer? dialer,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        bookingCounterpartPhoneRepositoryProvider.overrideWithValue(
          repository ?? _FakePhoneRepository(phone: '0812345678'),
        ),
        nativePhoneDialerProvider.overrideWithValue(dialer ?? _FakeDialer()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: BookingPhoneButton(
            buttonKey: const ValueKey('phoneTestButton'),
            bookingId: _bookingId,
            bookingStatus: status,
            accessibilityLabel: 'โทรหาคู่สนทนา',
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

const _bookingId = '00000000-0000-4000-8000-000000000001';

class _FakePhoneRepository implements BookingCounterpartPhoneRepository {
  _FakePhoneRepository({this.phone, this.error, this.gate});

  final String? phone;
  final Object? error;
  final Completer<void>? gate;
  int calls = 0;
  String? lastBookingId;

  @override
  Future<String?> loadCounterpartPhone({required String bookingId}) async {
    calls++;
    lastBookingId = bookingId;
    if (gate != null) await gate!.future;
    if (error case final value?) throw value;
    return phone;
  }
}

class _FakeDialer implements NativePhoneDialer {
  _FakeDialer({this.result = true});

  final bool result;
  final phones = <String>[];

  @override
  Future<bool> openPhone(String phone) async {
    phones.add(phone);
    return result;
  }
}
