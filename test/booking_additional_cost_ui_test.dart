import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fixmatch/features/quotation/domain/booking_additional_cost.dart';
import 'package:fixmatch/features/quotation/presentation/booking_additional_cost_card.dart';

void main() {
  testWidgets('read-only card renders every backend status without actions', (
    tester,
  ) async {
    final statuses = <String>['pending', 'approved', 'rejected', 'cancelled'];
    for (final status in statuses) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingAdditionalCostCard(
              additionalCost: _cost(status: status),
              isTechnicianViewer: true,
              messageId: 'message-$status',
              expanded: false,
              onToggleExpanded: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('bookingAdditionalCostStatus')),
        findsOneWidget,
      );
      expect(find.textContaining('฿300'), findsOneWidget);
      expect(find.textContaining('฿500'), findsOneWidget);
      expect(find.textContaining('฿800'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('long description card fits narrow viewport and expands', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var expanded = false;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SingleChildScrollView(
              child: BookingAdditionalCostCard(
                additionalCost: _cost(
                  description: List.filled(100, 'รายละเอียดงานยาว ').join(),
                ),
                isTechnicianViewer: false,
                messageId: 'long-message',
                expanded: expanded,
                onToggleExpanded: () => setState(() => expanded = !expanded),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(
      const ValueKey('quotationDescriptionToggle:additional-cost-long-message'),
    );
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      find.byKey(
        const ValueKey('quotationDescription:additional-cost-long-message'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'resolved cards use status-specific totals and cancellation reason',
    (tester) async {
      Future<void> pumpCost(
        BookingAdditionalCost cost, {
        BookingAdditionalCostStatus? status,
        BookingAdditionalCostCancelReason? cancelReason,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BookingAdditionalCostCard(
                additionalCost: cost,
                isTechnicianViewer: false,
                messageId: 'status-card',
                expanded: false,
                onToggleExpanded: () {},
                statusOverride: status,
                cancelReasonOverride: cancelReason,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpCost(
        _cost(status: 'pending'),
        status: BookingAdditionalCostStatus.pending,
      );
      expect(find.text('ยอดรวมหากอนุมัติ'), findsOneWidget);
      expect(find.text('อนุมัติค่าใช้จ่าย'), findsNothing);

      await pumpCost(
        _cost(status: 'pending'),
        status: BookingAdditionalCostStatus.approved,
      );
      expect(find.text('อนุมัติแล้ว'), findsOneWidget);
      expect(find.text('ยอดรวมหลังอนุมัติ'), findsOneWidget);

      await pumpCost(
        _cost(status: 'pending'),
        status: BookingAdditionalCostStatus.rejected,
      );
      expect(find.text('ลูกค้าปฏิเสธแล้ว'), findsOneWidget);
      expect(find.text('ยอดรวมที่เสนอไว้'), findsOneWidget);
      expect(find.text('ปฏิเสธ'), findsNothing);

      await pumpCost(
        _cost(status: 'pending'),
        status: BookingAdditionalCostStatus.cancelled,
        cancelReason: BookingAdditionalCostCancelReason.technicianWithdrawn,
      );
      expect(find.text('ช่างถอนรายการแล้ว'), findsOneWidget);
      expect(find.text('ยอดรวมที่เสนอไว้'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);

      await pumpCost(
        _cost(status: 'pending'),
        status: BookingAdditionalCostStatus.cancelled,
        cancelReason: BookingAdditionalCostCancelReason.bookingCancelled,
      );
      expect(find.text('ยกเลิกตามการจอง'), findsOneWidget);
      expect(find.text('ยอดรวมที่เสนอไว้'), findsOneWidget);
    },
  );
}

BookingAdditionalCost _cost({
  String status = 'pending',
  String description = 'Replace a damaged part',
  String? cancelReason,
}) => BookingAdditionalCost.fromMap({
  'additional_cost_id': 'cost-$status',
  'booking_id': 'booking-1',
  'message_id': 'message-$status',
  'sequence_number': 1,
  'description': description,
  'amount': 300,
  'total_before': 500,
  'total_after': 800,
  'status': status,
  'cancel_reason': cancelReason,
  'created_at': '2026-12-24T11:00:00Z',
  'responded_at': status == 'pending' ? null : '2026-12-24T11:05:00Z',
});
