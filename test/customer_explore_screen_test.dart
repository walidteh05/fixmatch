import 'package:fixmatch/features/reviews/application/review_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixmatch/features/customer/application/customer_marketplace_providers.dart';
import 'package:fixmatch/features/customer/data/customer_marketplace_repository.dart';
import 'package:fixmatch/features/customer/presentation/screens/customer_explore_screen.dart';

const _technicians = [
  RecommendedTechnician(
    profileId: 'technician-1',
    fullName: 'Mali Technician',
    bio: 'Air conditioner maintenance',
    serviceArea: 'Bangkok',
    yearsExperience: 8,
    serviceRadiusKm: 10,
    serviceCategories: {'Air conditioning'},
  ),
];

void main() {
  var reads = 0;
  Future<void> pumpExplore(
    WidgetTester tester, {
    List<RecommendedTechnician> technicians = _technicians,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technicianReviewsProvider.overrideWith((ref, q) async {
            reads++;
            throw StateError('unexpected');
          }),
          recommendedTechniciansProvider.overrideWith(
            (ref) async => technicians,
          ),
        ],
        child: const MaterialApp(home: CustomerExploreScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('ratings use listing only on narrow screens', (t) async {
    await pumpExplore(
      t,
      size: const Size(320, 800),
      technicians: const [
        ..._technicians,
        RecommendedTechnician(
          profileId: 'two',
          fullName: 'Rafs',
          bio: null,
          serviceArea: null,
          serviceCategories: {},
          averageRating: 4.8,
          reviewCount: 24,
        ),
      ],
    );
    expect(find.text('ยังไม่มีรีวิว'), findsOneWidget);
    expect(find.text('⭐ 4.8 (24 รีวิว)'), findsOneWidget);
    expect(reads, 0);
    expect(t.takeException(), isNull);
  });
  testWidgets('shows marketplace data without fabricating ratings', (
    tester,
  ) async {
    await pumpExplore(tester);
    expect(find.text('Mali Technician'), findsOneWidget);
    expect(find.text('Air conditioning'), findsOneWidget);
    expect(find.text('4.9'), findsNothing);
  });

  testWidgets('search filters the currently loaded technician list', (
    tester,
  ) async {
    await pumpExplore(tester);
    await tester.enterText(
      find.byKey(const ValueKey('customerExploreSearchField')),
      'plumbing',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matches found'), findsOneWidget);
    expect(find.text('Mali Technician'), findsNothing);
  });

  testWidgets(
    'shows an explicit empty state when no technicians are returned',
    (tester) async {
      await pumpExplore(tester, technicians: const []);
      expect(find.text('No technicians available yet'), findsOneWidget);
    },
  );

  testWidgets('shows a retry action after a load failure', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recommendedTechniciansProvider.overrideWith((ref) async {
            calls++;
            if (calls == 1) throw StateError('offline');
            return _technicians;
          }),
        ],
        child: const MaterialApp(home: CustomerExploreScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Technicians could not be loaded'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Mali Technician'), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets('adapts result layout on compact phone and tablet widths', (
    tester,
  ) async {
    await pumpExplore(tester, size: const Size(320, 740));
    expect(tester.takeException(), isNull);
    await pumpExplore(tester, size: const Size(900, 900));
    expect(tester.takeException(), isNull);
  });
}
