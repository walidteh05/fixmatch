import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fixmatch/features/reviews/application/review_providers.dart';
import 'package:fixmatch/features/reviews/domain/booking_review.dart';

import 'review_data_layer_test.dart' show row, image, next;
import 'customer_review_screen_test.dart' show Repo;

import 'package:fixmatch/app/theme/app_theme.dart';
import 'package:fixmatch/features/customer/data/customer_marketplace_repository.dart';
import 'package:fixmatch/features/customer/presentation/screens/technician_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app({
  required ThemeData theme,
  required Widget home,
  Future<ReviewPage> Function(ReviewQuery)? load,
  Repo? repo,
}) => ProviderScope(
  overrides: [
    if (repo != null) reviewRepositoryProvider.overrideWithValue(repo),
    technicianReviewsProvider.overrideWith(
      (ref, q) async => load != null
          ? load(q)
          : ReviewPage.parse({
              'review_count': 0,
              'average_rating': null,
              'reviews': [],
            }),
    ),
  ],
  child: MaterialApp(theme: theme, home: home),
);

void main() {
  testWidgets('profile retries, pages masked reviews and retries signing', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final calls = <int>[];
    final repo = Repo();
    await t.pumpWidget(
      app(
        theme: AppTheme.lightTheme,
        home: const TechnicianDetailScreen(technician: _technician),
        repo: repo,
        load: (q) async {
          calls.add(q.offset);
          if (calls.length == 1) throw StateError('offline');
          return ReviewPage.parse({
            'review_count': 6,
            'average_rating': 4,
            'reviews': [
              if (q.offset == 0) ...[
                row(viewer: true, images: [image()])
                  ..['rating'] = 4
                  ..['comment'] = 'บริการดีมาก ' * 50,
                for (var i = 1; i < 5; i++)
                  row(viewer: true)
                    ..['review_id'] = '44444444-4444-4444-8444-44444444444$i'
                    ..['rating'] = 4,
              ] else
                row(viewer: true)
                  ..['review_id'] = next
                  ..['rating'] = 4
                  ..['comment'] = 'รีวิวสุดท้าย',
            ],
          });
        },
      ),
    );
    await t.pumpAndSettle();
    Future<void> scroll(Finder target) async {
      await t.scrollUntilVisible(
        target,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
    }

    final retry = find.text('โหลดรีวิวไม่สำเร็จ ลองอีกครั้ง');
    await scroll(retry);
    expect(find.text(_bookButton), findsOneWidget);
    await t.tap(retry);
    await t.pumpAndSettle();
    await scroll(find.text('Ra***').first);
    expect(
      find.descendant(
        of: find.widgetWithText(Card, 'Ra***').first,
        matching: find.byIcon(Icons.star_rounded),
      ),
      findsNWidgets(4),
    );
    final reload = find.byTooltip('โหลดรูปใหม่');
    await scroll(reload);
    await t.tap(reload);
    await t.pumpAndSettle();
    expect(repo.signs, 2);
    final more = find.text('ดูรีวิวเพิ่มเติม');
    await scroll(more);
    await t.tap(more);
    await t.pumpAndSettle();
    await scroll(find.text('รีวิวสุดท้าย'));
    expect(more, findsNothing);
    expect(calls, [0, 0, 5]);
    expect(t.takeException(), isNull);
  });
  testWidgets('profile displays technician and empty portfolio/review states', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      app(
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
        app(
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
      app(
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
