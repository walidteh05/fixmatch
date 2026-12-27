import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixmatch/features/quotation/domain/booking_quotation.dart';
import 'package:fixmatch/features/quotation/presentation/booking_quotation_card.dart';

void main() {
  testWidgets('shows quote details and formatted integer total', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [_card(_quotation(), messageId: 'one')]),
        ),
      ),
    );

    expect(find.text('ใบเสนอราคา'), findsOneWidget);
    expect(find.text('ล้างแอร์และล้างท่อน้ำทิ้ง'), findsOneWidget);
    expect(find.text('฿1,300'), findsOneWidget);
    expect(find.text('รอการยืนยันราคา'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders all quotation statuses with role-aware sent label', (
    tester,
  ) async {
    final cases = <(QuotationStatus, String, bool)>{
      (QuotationStatus.sent, 'รอลูกค้ายืนยันราคา', true),
      (QuotationStatus.sent, 'รอการยืนยันราคา', false),
      (QuotationStatus.accepted, 'ยืนยันราคาแล้ว', false),
      (QuotationStatus.revisionRequested, 'ขอปรับราคาแล้ว', false),
      (QuotationStatus.cancelled, 'ใบเสนอราคาถูกยกเลิก', false),
      (QuotationStatus.unknown, 'สถานะใบเสนอราคาไม่พร้อมใช้งาน', false),
    };
    for (final (status, label, technician) in cases) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingQuotationCard(
              quotation: _quotation(status: status),
              isTechnicianViewer: technician,
              messageId: 'status-$status-$technician',
              expanded: false,
              onToggleExpanded: () {},
            ),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget, reason: '$status');
      expect(tester.takeException(), isNull, reason: '$status');
    }
  });

  testWidgets('missing quotation does not display a false zero total', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [_card(null, messageId: 'missing')]),
        ),
      ),
    );

    expect(find.text('ไม่สามารถโหลดรายละเอียดใบเสนอราคาได้'), findsOneWidget);
    expect(find.textContaining('฿0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('1000 character description expands inside Chat timeline', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const description = 'ก';
    final longDescription = List.filled(1000, description).join();
    var expanded = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              children: [
                _card(
                  _quotation(description: longDescription, amount: 999999),
                  messageId: 'long',
                  expanded: expanded,
                  onToggle: () => setState(() => expanded = !expanded),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('อ่านเพิ่มเติม'), findsOneWidget);
    expect(find.text('฿999,999'), findsOneWidget);
    final descriptionFinder = find.byKey(
      const ValueKey('quotationDescription:long'),
    );
    expect(tester.widget<Text>(descriptionFinder).maxLines, 4);
    await tester.tap(
      find.byKey(const ValueKey('quotationDescriptionToggle:long')),
    );
    await tester.pumpAndSettle();
    final showLess = find.byKey(
      const ValueKey('quotationDescriptionToggle:long'),
    );
    await tester.ensureVisible(showLess);
    await tester.pumpAndSettle();
    expect(find.text('แสดงน้อยลง'), findsOneWidget);
    expect(tester.widget<Text>(descriptionFinder).maxLines, isNull);
    expect(find.text(longDescription), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(showLess);
    await tester.pumpAndSettle();
    await tester.ensureVisible(showLess);
    await tester.pumpAndSettle();
    expect(find.text('อ่านเพิ่มเติม'), findsOneWidget);
    expect(tester.widget<Text>(descriptionFinder).maxLines, 4);

    final unbrokenEnglish = List.filled(1000, 'A').join();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              _card(
                _quotation(description: unbrokenEnglish),
                messageId: 'unbroken-english',
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('quotationDescriptionToggle:unbroken-english')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('short description does not show expansion control', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [_card(_quotation(), messageId: 'short')]),
        ),
      ),
    );

    expect(find.text('อ่านเพิ่มเติม'), findsNothing);
    expect(find.text('แสดงน้อยลง'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow card supports large text scaling without overflow', (
    tester,
  ) async {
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
                _card(
                  _quotation(amount: 999999),
                  messageId: 'scaled',
                  statusOverride: QuotationStatus.sent,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('฿999,999'), findsOneWidget);
    expect(find.text('รอการยืนยันราคา'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('multiple cards keep expansion state by message id', (
    tester,
  ) async {
    final longDescription = List.filled(30, 'details').join(' ');
    final expanded = <String>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return ListView(
                children: [
                  for (final id in ['first', 'second'])
                    _card(
                      _quotation(description: longDescription),
                      messageId: id,
                      expanded: expanded.contains(id),
                      onToggle: () => setState(() {
                        if (!expanded.add(id)) expanded.remove(id);
                      }),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey('quotationDescriptionToggle:first')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('quotationDescription:first')),
          )
          .maxLines,
      isNull,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('quotationDescription:second')),
          )
          .maxLines,
      4,
    );
  });
}

BookingQuotation _quotation({
  QuotationStatus status = QuotationStatus.sent,
  String description = 'ล้างแอร์และล้างท่อน้ำทิ้ง',
  int amount = 1300,
}) => BookingQuotation(
  quotationId: 'quotation-1',
  revisionNumber: 1,
  description: description,
  totalAmount: amount,
  status: status,
);

BookingQuotationCard _card(
  BookingQuotation? quotation, {
  required String messageId,
  bool expanded = false,
  VoidCallback? onToggle,
  QuotationStatus? statusOverride,
}) => BookingQuotationCard(
  quotation: quotation,
  isTechnicianViewer: false,
  messageId: messageId,
  expanded: expanded,
  onToggleExpanded: onToggle ?? () {},
  statusOverride: statusOverride,
);
