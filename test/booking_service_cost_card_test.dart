import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fixmatch/features/quotation/domain/booking_quotation.dart';
import 'package:fixmatch/features/quotation/domain/booking_additional_cost.dart';
import 'package:fixmatch/features/quotation/presentation/booking_service_cost_card.dart';

void main() {
  testWidgets('shows only a valid accepted quotation in supported statuses', (
    tester,
  ) async {
    for (final status in ['accepted', 'in_progress', 'completed']) {
      await tester.pumpWidget(_app(status, _quotation()));
      expect(
        find.byKey(const ValueKey('bookingServiceCostCard')),
        findsOneWidget,
      );
      expect(find.text('฿1,300'), findsOneWidget);
    }
    await tester.pumpWidget(_app('cancelled', _quotation()));
    expect(
      find.byKey(const ValueKey('bookingServiceCostCard')),
      findsOneWidget,
    );
    expect(find.text('ยกเลิกแล้ว'), findsOneWidget);
    expect(find.text('ราคาที่เคยตกลง'), findsOneWidget);
    expect(find.text('ชำระแล้ว'), findsNothing);
  });

  testWidgets('hides missing invalid and disallowed quotations', (
    tester,
  ) async {
    final invalidStatus = _quotation(status: QuotationStatus.revisionRequested);
    for (final (bookingStatus, quotation) in <(String, BookingQuotation?)>[
      ('pending', _quotation()),
      ('awaiting_quote', _quotation()),
      ('quote_sent', _quotation()),
      ('rejected', _quotation()),
      ('unknown', _quotation()),
      ('accepted', null),
      ('accepted', invalidStatus),
      ('accepted', _quotation(amount: 0)),
      ('accepted', _quotation(amount: 1000000)),
      ('accepted', _quotation(description: '   ')),
    ]) {
      await tester.pumpWidget(_app(bookingStatus, quotation));
      expect(
        find.byKey(const ValueKey('bookingServiceCostCard')),
        findsNothing,
        reason: '$bookingStatus ${quotation?.status}',
      );
      expect(find.text('฿0'), findsNothing);
    }
  });

  testWidgets('formats baht and accepted date in Thai Buddhist year', (
    tester,
  ) async {
    for (final (amount, expected) in [
      (200, '฿200'),
      (1300, '฿1,300'),
      (999999, '฿999,999'),
    ]) {
      await tester.pumpWidget(_app('accepted', _quotation(amount: amount)));
      expect(find.text(expected), findsOneWidget);
    }
    expect(
      find.text('ยืนยันราคาเมื่อ 28 ธ.ค. 2569 • 10:12 น.'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _app('accepted', _quotation(includeAcceptedAt: false)),
    );
    expect(
      find.byKey(const ValueKey('bookingServiceCostAcceptedAt')),
      findsNothing,
    );
  });

  testWidgets('expands and collapses a long quotation description', (
    tester,
  ) async {
    final longDescription = List.filled(1000, 'ก').join();
    await tester.pumpWidget(
      _app('accepted', _quotation(description: longDescription)),
    );
    expect(find.text('อ่านเพิ่มเติม'), findsOneWidget);
    final description = find.byKey(
      const ValueKey('quotationDescription:booking-service-cost-quote-1'),
    );
    expect(tester.widget<Text>(description).maxLines, 4);
    await tester.tap(find.text('อ่านเพิ่มเติม'));
    await tester.pumpAndSettle();
    expect(find.text('แสดงน้อยลง'), findsOneWidget);
    expect(tester.widget<Text>(description).maxLines, isNull);
    await tester.tap(find.text('แสดงน้อยลง'));
    await tester.pumpAndSettle();
    expect(find.text('อ่านเพิ่มเติม'), findsOneWidget);
    expect(tester.widget<Text>(description).maxLines, 4);
  });

  testWidgets('fits narrow viewport and large text scaling', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.8),
          ),
          child: Scaffold(
            body: ListView(
              children: [
                BookingServiceCostCard(
                  bookingStatus: 'accepted',
                  quotation: _quotation(
                    amount: 999999,
                    description: List.filled(1000, 'ก').join(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('฿999,999'), findsOneWidget);
    expect(find.text('ยืนยันราคาแล้ว'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('additional cost action requires eligible details and summary', (
    tester,
  ) async {
    const summary = BookingAdditionalCostSummary(
      originalAmount: 500,
      approvedAdditionalAmount: 0,
      totalAgreedAmount: 500,
    );
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              BookingServiceCostCard(
                bookingStatus: 'accepted',
                quotation: _quotation(amount: 500),
                additionalCostSummary: summary,
                onOfferAdditionalCost: () => taps++,
              ),
            ],
          ),
        ),
      ),
    );
    final action = find.byKey(
      const ValueKey('bookingServiceCostOfferAdditional'),
    );
    expect(action, findsOneWidget);
    await tester.tap(action);
    expect(taps, 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              BookingServiceCostCard(
                bookingStatus: 'completed',
                quotation: _quotation(amount: 500),
                additionalCostSummary: summary,
                onOfferAdditionalCost: () => taps++,
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('bookingServiceCostOfferAdditional')),
      findsNothing,
    );
  });
}

Widget _app(String status, BookingQuotation? quotation) => MaterialApp(
  home: Scaffold(
    body: ListView(
      children: [
        BookingServiceCostCard(bookingStatus: status, quotation: quotation),
      ],
    ),
  ),
);

BookingQuotation _quotation({
  QuotationStatus status = QuotationStatus.accepted,
  int amount = 1300,
  String description = 'ล้างแอร์และล้างท่อน้ำทิ้ง',
  DateTime? acceptedAt,
  bool includeAcceptedAt = true,
}) => BookingQuotation(
  quotationId: 'quote-1',
  revisionNumber: 2,
  description: description,
  totalAmount: amount,
  status: status,
  acceptedAt: includeAcceptedAt
      ? acceptedAt ?? DateTime(2026, 12, 28, 10, 12)
      : null,
);
