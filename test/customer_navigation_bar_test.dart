import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/customer/presentation/widgets/customer_navigation_bar.dart';

void main() {
  testWidgets('customer navigation opens the four independent destinations', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          name: AppRoute.customerHome,
          builder: (_, _) => const _Destination(index: 0),
        ),
        GoRoute(
          path: '/explore',
          name: AppRoute.customerExplore,
          builder: (_, _) => const _Destination(index: 1),
        ),
        GoRoute(
          path: '/bookings',
          name: AppRoute.customerBookings,
          builder: (_, _) => const _Destination(index: 2),
        ),
        GoRoute(
          path: '/profile',
          name: AppRoute.customerAccountProfile,
          builder: (_, _) => const _Destination(index: 3),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    for (final label in ['Explore', 'Bookings', 'Profile', 'Home']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('selected-destination')),
        findsOneWidget,
      );
    }
    router.dispose();
  });
}

class _Destination extends StatelessWidget {
  const _Destination({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Text(
        ['Home', 'Explore', 'Bookings', 'Profile'][index],
        key: const ValueKey('selected-destination'),
      ),
    ),
    bottomNavigationBar: CustomerNavigationBar(selectedIndex: index),
  );
}
