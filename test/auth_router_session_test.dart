import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fixmatch/app/router/app_router.dart';

void main() {
  group('technician destination from trusted status', () {
    test('maps every persisted technician status', () {
      expect(technicianDestinationForStatus('pending'), '/pending-approval');
      expect(technicianDestinationForStatus('approved'), '/technician-home');
      expect(
        technicianDestinationForStatus(
          'rejected',
          rejectedReason: 'Needs review',
        ),
        '/technician-rejected?reason=Needs+review',
      );
      expect(
        technicianDestinationForStatus('suspended'),
        '/technician-suspended',
      );
      expect(technicianDestinationForStatus('unknown'), isNull);
    });
  });

  group('auth route policy', () {
    test(
      'received reviews are technician-only despite customer profile wildcard',
      () {
        for (final destination in [
          '/technician-home',
          '/customer-home',
          '/technician-suspended',
          '/pending-approval',
        ]) {
          expect(
            authRedirectForPath(
              path: '/technician/reviews',
              hasSession: true,
              destination: destination,
            ),
            destination == '/technician-home' ? null : destination,
          );
        }
      },
    );
    test('unauthenticated startup and protected routes go to public auth', () {
      expect(
        authRedirectForPath(path: '/', hasSession: false, destination: null),
        '/welcome',
      );
      expect(
        authRedirectForPath(
          path: '/customer-home',
          hasSession: false,
          destination: null,
        ),
        '/login-email',
      );
      expect(
        authRedirectForPath(
          path: '/customer-messages',
          hasSession: false,
          destination: null,
        ),
        '/login-email',
      );
      expect(
        authRedirectForPath(
          path: '/technician-messages',
          hasSession: false,
          destination: null,
        ),
        '/login-email',
      );
      expect(
        authRedirectForPath(
          path: '/technician/chat/booking-1',
          hasSession: false,
          destination: null,
        ),
        '/login-email',
      );
      expect(
        authRedirectForPath(
          path: '/login-email',
          hasSession: false,
          destination: null,
        ),
        isNull,
      );
    });

    test(
      'authenticated startup routes by role and blocks cross-role pages',
      () {
        expect(
          authRedirectForPath(path: '/', hasSession: true, destination: null),
          isNull,
        );
        expect(
          authRedirectForPath(
            path: '/login-email',
            hasSession: true,
            destination: null,
          ),
          '/',
        );
        expect(
          authRedirectForPath(
            path: '/',
            hasSession: true,
            destination: '/customer-home',
          ),
          '/customer-home',
        );
        expect(
          authRedirectForPath(
            path: '/welcome',
            hasSession: true,
            destination: '/customer-home',
          ),
          '/customer-home',
        );
        expect(
          authRedirectForPath(
            path: '/technician-jobs',
            hasSession: true,
            destination: '/customer-home',
          ),
          '/customer-home',
        );
        expect(
          authRedirectForPath(
            path: '/customer-bookings',
            hasSession: true,
            destination: '/customer-home',
          ),
          isNull,
        );
      },
    );

    test('technician status routes are enforced while pending onboarding stays reachable', () {
      expect(
        authRedirectForPath(
          path: '/technician-home',
          hasSession: true,
          destination: '/pending-approval',
        ),
        '/pending-approval',
      );
      expect(
        authRedirectForPath(
          path: '/technician-application',
          hasSession: true,
          destination: '/pending-approval',
        ),
        isNull,
      );
      expect(
        authRedirectForPath(
          path: '/technician-messages',
          hasSession: true,
          destination: '/technician-home',
        ),
        isNull,
      );
      expect(
        authRedirectForPath(
          path: '/technician/chat/booking-1',
          hasSession: true,
          destination: '/technician-home',
        ),
        isNull,
      );
      expect(
        authRedirectForPath(
          path: '/pending-approval',
          hasSession: true,
          destination: '/technician-home',
        ),
        '/technician-home',
      );
      expect(
        authRedirectForPath(
          path: '/technician-suspended',
          hasSession: true,
          destination: '/technician-suspended',
        ),
        isNull,
      );
    });
  });

  testWidgets('auth state changes redirect without retaining protected route', (
    tester,
  ) async {
    final events = StreamController<AuthState>.broadcast();
    addTearDown(events.close);
    User? user;
    final router = createAppRouter(
      initialLocation: '/welcome',
      currentUserReader: () => user,
      authenticatedRouteReader: (_) async => '/technician-suspended',
      authStateChanges: events.stream,
      loginEmailWidget: const Scaffold(body: Text('Login destination')),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/welcome');

    user = User.fromJson({
      'id': '11111111-1111-4111-8111-111111111111',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00.000Z',
    });
    events.add(const AuthState(AuthChangeEvent.signedIn, null));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      '/technician-suspended',
    );

    user = null;
    events.add(
      const AuthState(
        AuthChangeEvent.signedOut,
        null,
        signOutReason: SignOutReason.sessionExpired,
      ),
    );
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/login-email');
    expect(find.text('Login destination'), findsOneWidget);
    expect(router.canPop(), isFalse);
  });
}
