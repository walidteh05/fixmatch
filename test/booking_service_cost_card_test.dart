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
    expect(find.text('ค่าบริการหลัก'), findsOneWidget);
    expect(find.byKey(const ValueKey('serviceCostTotal')), findsNothing);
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

  testWidgets('orders approved items and keeps pending outside agreed total', (
    tester,
  ) async {
    final items = [
      _cost(2, 200, 500),
      for (final status in [
        BookingAdditionalCostStatus.cancelled,
        BookingAdditionalCostStatus.rejected,
        BookingAdditionalCostStatus.unknown,
        BookingAdditionalCostStatus.pending,
      ])
        _cost(4, 99, 700, status: status),
      _cost(1, 300, 200),
    ];
    final summary = BookingAdditionalCostSummary(
      originalAmount: 200,
      approvedAdditionalAmount: 500,
      totalAgreedAmount: 700,
      approvedAdditionalCosts: items,
      pendingAdditionalCost: _cost(
        3,
        150,
        700,
        status: BookingAdditionalCostStatus.pending,
      ),
    );
    for (final status in ['in_progress', 'completed', 'cancelled']) {
      await tester.pumpWidget(_app(status, _quotation(amount: 200), summary));
      expect(find.text('ค่าใช้จ่ายเพิ่มเติม (2 รายการ)'), findsOneWidget);
      expect(find.text('+฿300'), findsOneWidget);
      expect(find.text('+฿200'), findsOneWidget);
      expect(find.text('+฿99'), findsNothing);
      expect(
        find.text('อนุมัติเมื่อ 28 ธ.ค. 2569 • 10:12 น.'),
        findsNWidgets(2),
      );
      expect(
        tester.getTopLeft(find.text('รายการ 1')).dy,
        lessThan(tester.getTopLeft(find.text('รายการ 2')).dy),
      );
      expect(items.first.sequenceNumber, 2);
      expect(find.text('฿700'), findsOneWidget);
      expect(
        find.text(status == 'cancelled' ? 'ยอดรวมที่เคยตกลง' : 'ยอดรวมที่ตกลง'),
        findsOneWidget,
      );
      for (final label in [
        'รอลูกค้าอนุมัติ',
        'รายการ 3',
        '+฿150',
        'ยอดรวมหากอนุมัติ',
        '฿850',
        'ยังไม่รวมในยอดที่ตกลง',
      ]) {
        expect(
          find.text(label),
          status == 'in_progress' ? findsOneWidget : findsNothing,
        );
      }
    }
  });

  testWidgets('invalid or incomplete totals never replace the quotation', (
    tester,
  ) async {
    for (final summary in const [
      BookingAdditionalCostSummary(originalAmount: 200, totalAgreedAmount: 200),
      BookingAdditionalCostSummary(
        originalAmount: 201,
        approvedAdditionalAmount: 0,
        totalAgreedAmount: 201,
      ),
      BookingAdditionalCostSummary(
        originalAmount: 200,
        approvedAdditionalAmount: 300,
        totalAgreedAmount: 800,
      ),
      BookingAdditionalCostSummary(
        originalAmount: 200,
        approvedAdditionalAmount: -1,
        totalAgreedAmount: 199,
      ),
    ]) {
      await tester.pumpWidget(
        _app('accepted', _quotation(amount: 200), summary),
      );
      expect(find.text('฿200'), findsOneWidget);
      expect(find.byKey(const ValueKey('serviceCostTotal')), findsNothing);
    }
    await tester.pumpWidget(
      _app(
        'accepted',
        _quotation(amount: 200),
        BookingAdditionalCostSummary(
          originalAmount: 200,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 200,
          pendingAdditionalCost: _cost(
            1,
            150,
            700,
            status: BookingAdditionalCostStatus.pending,
          ),
        ),
      ),
    );
    expect(find.text('฿200'), findsNWidgets(2));
    expect(find.text('รอลูกค้าอนุมัติ'), findsNothing);
    expect(find.textContaining('ค่าใช้จ่ายเพิ่มเติม'), findsNothing);
  });

  testWidgets('partial or duplicate rows use the verified aggregate only', (
    tester,
  ) async {
    final item = _cost(1, 250, 200);
    for (final rows in [
      [item],
      [item, item],
    ]) {
      await tester.pumpWidget(
        _app(
          'completed',
          _quotation(amount: 200),
          BookingAdditionalCostSummary(
            originalAmount: 200,
            approvedAdditionalAmount: 500,
            totalAgreedAmount: 700,
            approvedAdditionalCosts: rows,
          ),
        ),
      );
      expect(find.text('฿200'), findsOneWidget);
      expect(find.text('+฿500'), findsOneWidget);
      expect(find.text('฿700'), findsOneWidget);
      expect(find.text(item.description), findsNothing);
      expect(find.text('+฿250'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('long approved description expands on narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _app(
        'accepted',
        _quotation(amount: 200),
        BookingAdditionalCostSummary(
          originalAmount: 200,
          approvedAdditionalAmount: 300,
          totalAgreedAmount: 500,
          approvedAdditionalCosts: [
            _cost(1, 300, 200, description: 'อะไหล่' * 100),
          ],
          pendingAdditionalCost: _cost(
            2,
            150,
            500,
            status: BookingAdditionalCostStatus.pending,
          ),
        ),
      ),
    );
    for (final label in ['อ่านเพิ่มเติม', 'แสดงน้อยลง']) {
      final toggle = find.text(label);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('อ่านเพิ่มเติม'), findsOneWidget);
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

BookingAdditionalCost _cost(
  int sequence,
  int amount,
  int before, {
  BookingAdditionalCostStatus status = BookingAdditionalCostStatus.approved,
  String? description,
}) => BookingAdditionalCost(
  additionalCostId: 'id-$sequence',
  sequenceNumber: sequence,
  description: description ?? 'รายการ $sequence',
  amount: amount,
  totalBefore: before,
  totalAfter: before + amount,
  status: status,
  respondedAt: status == BookingAdditionalCostStatus.approved
      ? DateTime(2026, 12, 28, 10, 12)
      : null,
);

Widget _app(
  String status,
  BookingQuotation? quotation, [
  BookingAdditionalCostSummary summary = BookingAdditionalCostSummary.empty,
]) => MaterialApp(
  home: Scaffold(
    body: ListView(
      children: [
        BookingServiceCostCard(
          bookingStatus: status,
          quotation: quotation,
          additionalCostSummary: summary,
        ),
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
