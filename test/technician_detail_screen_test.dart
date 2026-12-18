import 'package:fixmatch/app/theme/app_theme.dart';
import 'package:fixmatch/features/customer/data/customer_marketplace_repository.dart';
import 'package:fixmatch/features/customer/presentation/screens/technician_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('profile displays technician and empty portfolio/review states', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const TechnicianDetailScreen(technician: _technician),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Niran Service', skipOffstage: false), findsOneWidget);
    final profileList = find.byType(ListView).first;
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: profileList, matching: find.byType(Scrollable)).first,
    );
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text(_portfolioEmpty), findsOneWidget);
    expect(find.text(_reviewsEmpty), findsOneWidget);
    expect(find.text(_bookButton), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('profile layout fits small, standard and wide screens', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const TechnicianDetailScreen(technician: _technician),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
      expect(find.text(_bookButton), findsOneWidget);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('fixed booking action preserves its callback', (tester) async {
    var didBook = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: TechnicianDetailScreen(
          technician: _technician,
          onBookPressed: () => didBook = true,
        ),
      ),
    );

    await tester.tap(find.text(_bookButton));
    expect(didBook, isTrue);
  });
}

const _portfolioEmpty =
    '\u0e22\u0e31\u0e07\u0e44\u0e21\u0e48\u0e21\u0e35\u0e1c\u0e25\u0e07\u0e32\u0e19\u0e17\u0e35\u0e48\u0e41\u0e2a\u0e14\u0e07\u0e43\u0e19\u0e42\u0e1b\u0e23\u0e44\u0e1f\u0e25\u0e4c\u0e19\u0e35\u0e49';
const _reviewsEmpty =
    '\u0e22\u0e31\u0e07\u0e44\u0e21\u0e48\u0e21\u0e35\u0e23\u0e35\u0e27\u0e34\u0e27\u0e2a\u0e33\u0e2b\u0e23\u0e31\u0e1a\u0e0a\u0e48\u0e32\u0e07\u0e23\u0e32\u0e22\u0e19\u0e35\u0e49';
const _bookButton = '\u0e08\u0e2d\u0e07\u0e0a\u0e48\u0e32\u0e07';

const _technician = RecommendedTechnician(
  profileId: 'technician-1',
  fullName: 'Niran Service',
  bio: 'Technician introduction',
  serviceArea: 'Bang Na',
  yearsExperience: 6,
  serviceRadiusKm: 15,
  serviceCategories: {'Air conditioning', 'Electrical'},
);
