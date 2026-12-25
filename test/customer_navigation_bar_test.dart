import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/customer/presentation/widgets/customer_navigation_bar.dart';

void main() {
  testWidgets('customer navigation keeps selected indices aligned to routes', (
    tester,
  ) async {
    final router = _createRouter();
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    expect(_selectedIndex(tester), 0);

    for (var repeat = 0; repeat < 3; repeat++) {
      await tester.tap(
        find.text('\u0e04\u0e49\u0e19\u0e2b\u0e32\u0e0a\u0e48\u0e32\u0e07'),
      );
      await tester.pumpAndSettle();
      expect(_selectedIndex(tester), 1);

      await tester.tap(find.text('\u0e01\u0e32\u0e23\u0e08\u0e2d\u0e07'));
      await tester.pumpAndSettle();
      expect(_selectedIndex(tester), 2);
    }

    await tester.tap(find.text('\u0e1a\u0e31\u0e0d\u0e0a\u0e35'));
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 4);

    await tester.tap(find.byKey(const ValueKey('open-bookings')));
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 2);

    router.pop();
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 4);

    await tester.tap(
      find.text('\u0e2b\u0e19\u0e49\u0e32\u0e2b\u0e25\u0e31\u0e01'),
    );
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 0);

    await tester.tap(find.text('\u0e02\u0e49\u0e2d\u0e04\u0e27\u0e32\u0e21'));
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 3);
    router.pop();
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 0);

    final destinations = tester.widgetList<NavigationDestination>(
      find.byType(NavigationDestination),
    );
    expect(destinations, hasLength(5));
    expect(destinations.elementAt(3).enabled, isTrue);
    router.dispose();
  });
}

int _selectedIndex(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

GoRouter _createRouter() => GoRouter(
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
      path: '/messages',
      name: AppRoute.customerMessages,
      builder: (_, _) => const _Destination(index: 3),
    ),
    GoRoute(
      path: '/profile',
      name: AppRoute.customerAccountProfile,
      builder: (_, _) => const _Destination(index: 4),
    ),
  ],
);

class _Destination extends StatelessWidget {
  const _Destination({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: index == 4
          ? FilledButton(
              key: const ValueKey('open-bookings'),
              onPressed: () => context.pushNamed(AppRoute.customerBookings),
              child: const Text('Open bookings'),
            )
          : Text('Destination $index'),
    ),
    bottomNavigationBar: CustomerNavigationBar(selectedIndex: index),
  );
}
