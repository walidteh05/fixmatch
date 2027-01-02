import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/domain/account_type.dart';
import '../../features/auth/presentation/screens/choose_account_type_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/login_email_screen.dart';
import '../../features/auth/presentation/screens/login_password_screen.dart';
import '../../features/auth/presentation/screens/register_email_screen.dart';
import '../../features/auth/presentation/screens/welcome_new_member_screen.dart';
import '../../features/auth/presentation/screens/welcome_screen.dart';
import '../../features/customer/presentation/screens/customer_home_screen.dart';
import '../../features/customer/presentation/screens/customer_explore_screen.dart';
import '../../features/customer/presentation/screens/customer_profile_screen.dart';
import '../../features/customer/presentation/screens/customer_account_profile_screen.dart';
import '../../features/customer/presentation/screens/technician_detail_screen.dart';
import '../../features/customer/presentation/widgets/customer_theme_scope.dart';
import '../../features/chat/presentation/screens/chat_inbox_screen.dart';
import '../../features/chat/presentation/screens/chat_room_screen.dart';
import '../../features/customer/data/customer_marketplace_repository.dart';
import '../../features/customer/booking/presentation/screens/customer_booking_screen.dart';
import '../../features/customer/booking/presentation/screens/booking_confirmation_screen.dart';
import '../../features/customer/booking/presentation/screens/customer_booking_review_screen.dart';
import '../../features/customer/booking/domain/booking_models.dart';
import '../../features/customer/booking_history/presentation/screens/customer_booking_detail_screen.dart';
import '../../features/reviews/presentation/customer_review_screen.dart';
import '../../features/customer/booking_history/presentation/screens/customer_booking_history_screen.dart';
import '../../features/technician/presentation/screens/pending_approval_screen.dart';
import '../../features/technician/presentation/screens/technician_application_screen.dart';
import '../../features/technician/presentation/screens/technician_home_screen.dart';
import '../../features/technician/presentation/screens/technician_reviews_screen.dart';
import '../../features/technician/presentation/screens/technician_jobs_screen.dart';
import '../../features/technician/presentation/screens/technician_job_detail_screen.dart';
import '../../features/technician/presentation/screens/technician_profile_screen.dart';
import '../../features/technician/presentation/screens/technician_services_screen.dart';
import '../../features/technician/presentation/screens/technician_rejected_screen.dart';
import '../../features/technician/presentation/screens/technician_suspended_screen.dart';
import 'app_routes.dart';

String? technicianRouteForRole(String? role) {
  switch (role?.trim().toLowerCase()) {
    case 'technician':
      return null;
    case 'customer':
      return '/customer-home';
    default:
      return '/login-email';
  }
}

Future<String?> _technicianRouteRedirect({
  User? Function()? currentUserReader,
  Future<String?> Function(String profileId)? technicianRoleReader,
}) async {
  final user = currentUserReader == null
      ? Supabase.instance.client.auth.currentUser
      : currentUserReader();
  if (user == null) return '/login-email';

  try {
    // UI navigation guard only. Database RLS must enforce server authorization.
    final String? role;
    if (technicianRoleReader != null) {
      role = await technicianRoleReader(user.id);
    } else {
      final profile = await Supabase.instance.client
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      role = profile?['role']?.toString();
    }
    return technicianRouteForRole(role);
  } catch (_) {
    return '/login-email';
  }
}

Future<String?> authenticatedRouteForUser(User user) async {
  try {
    final client = Supabase.instance.client;
    final profile = await client
        .from('profiles')
        .select('role')
        .eq('id', user.id)
        .maybeSingle();
    final role = profile?['role']?.toString().trim().toLowerCase();

    if (role == 'customer') return '/customer-home';
    if (role != 'technician') return null;

    final technician = await client
        .from('technician_profiles')
        .select('status, rejected_reason')
        .eq('profile_id', user.id)
        .maybeSingle();
    final status = technician?['status']?.toString().trim().toLowerCase();
    return technicianDestinationForStatus(
      status,
      rejectedReason: technician?['rejected_reason']?.toString(),
    );
  } catch (error, stackTrace) {
    debugPrint('Could not resolve authenticated route: $error');
    debugPrintStack(stackTrace: stackTrace);
    return null;
  }
}

String? technicianDestinationForStatus(
  String? status, {
  String? rejectedReason,
}) => switch (status?.trim().toLowerCase()) {
  'pending' => '/pending-approval',
  'approved' => '/technician-home',
  'rejected' => Uri(
    path: '/technician-rejected',
    queryParameters: {'reason': rejectedReason ?? ''},
  ).toString(),
  'suspended' => '/technician-suspended',
  _ => null,
};

class _AuthRefreshNotifier extends ChangeNotifier {
  _AuthRefreshNotifier(Stream<AuthState> events, {VoidCallback? onChange}) {
    _subscription = events.listen(
      (_) {
        onChange?.call();
        notifyListeners();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Auth state stream error: $error');
        debugPrintStack(stackTrace: stackTrace);
      },
    );
  }

  late final StreamSubscription<AuthState> _subscription;

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

bool _isAuthEntryRoute(String path) => const {
  '/welcome',
  '/welcome-new-member',
  '/login-email',
  '/login-password',
  '/register-email',
  '/choose-account-type',
  '/forgot-password',
}.contains(path);

bool _isCustomerRoute(String path) =>
    path.startsWith('/customer') ||
    (path.startsWith('/technician/') &&
        path != '/technician/reviews' &&
        !path.startsWith('/technician/jobs/') &&
        !path.startsWith('/technician/chat/'));

bool _isTechnicianRoute(String path) =>
    path == '/technician-home' ||
    path == '/technician-profile' ||
    path == '/technician/reviews' ||
    path == '/technician-services' ||
    path == '/technician-jobs' ||
    path == '/technician-messages' ||
    path.startsWith('/technician/chat/') ||
    path.startsWith('/technician/jobs/') ||
    path == '/pending-approval' ||
    path == '/technician-rejected' ||
    path == '/technician-suspended';

bool _isProtectedRoute(String path) =>
    _isCustomerRoute(path) ||
    _isTechnicianRoute(path) ||
    path == '/technician-application';

String? authRedirectForPath({
  required String path,
  required bool hasSession,
  required String? destination,
}) {
  if (!hasSession) {
    if (_isProtectedRoute(path)) return '/login-email';
    if (path == '/') return '/welcome';
    return null;
  }

  if (destination == null) {
    if (path == '/' || _isAuthEntryRoute(path) || _isProtectedRoute(path)) {
      if (path == '/choose-account-type' ||
          path == '/welcome-new-member' ||
          path == '/customer-profile' ||
          path == '/technician-application') {
        return null;
      }
      if (path == '/') return null;
      return '/';
    }
    return null;
  }

  if (path == '/') return destination;
  if (_isAuthEntryRoute(path)) return destination;

  if (path == '/customer-profile' && destination == '/customer-home') {
    return null;
  }
  if (path == '/technician-application' &&
      (destination == '/pending-approval' ||
          destination == '/technician-home')) {
    return destination == '/pending-approval' ? null : destination;
  }

  if (_isCustomerRoute(path) && !destination.startsWith('/customer')) {
    return destination;
  }
  if (_isTechnicianRoute(path)) {
    if (destination == '/pending-approval' &&
        (path == '/pending-approval' || path == '/technician-application')) {
      return null;
    }
    if (destination == '/technician-home' &&
        (path == '/technician-home' ||
            path == '/technician-profile' ||
            path == '/technician/reviews' ||
            path == '/technician-services' ||
            path == '/technician-jobs' ||
            path == '/technician-messages' ||
            path.startsWith('/technician/chat/') ||
            path.startsWith('/technician/jobs/'))) {
      return null;
    }
    if (path == destination ||
        (destination.startsWith('/technician-rejected') &&
            path == '/technician-rejected')) {
      return null;
    }
    return destination;
  }
  return null;
}

GoRouter createAppRouter({
  String initialLocation = '/',
  User? Function()? currentUserReader,
  Future<String?> Function(String profileId)? technicianRoleReader,
  Widget? loginEmailWidget,
  Stream<AuthState>? authStateChanges,
  Future<String?> Function(User user)? authenticatedRouteReader,
}) {
  String? cachedUserId;
  Future<String?>? cachedDestination;
  final authRefresh = authStateChanges == null
      ? null
      : _AuthRefreshNotifier(
          authStateChanges,
          onChange: () {
            cachedUserId = null;
            cachedDestination = null;
          },
        );
  final resolveAuthenticatedRoute =
      authenticatedRouteReader ??
      (currentUserReader == null
          ? authenticatedRouteForUser
          : (User _) async => null);

  Future<String?> destinationFor(User user) {
    if (cachedUserId != user.id || cachedDestination == null) {
      cachedUserId = user.id;
      cachedDestination = resolveAuthenticatedRoute(user);
    }
    return cachedDestination!;
  }

  Future<String?> technicianRedirect() => _technicianRouteRedirect(
    currentUserReader: currentUserReader,
    technicianRoleReader: technicianRoleReader,
  );

  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: authRefresh,
    redirect: (context, state) async {
      final path = state.uri.path;
      final user = currentUserReader == null
          ? Supabase.instance.client.auth.currentUser
          : currentUserReader();
      if (user != null &&
          currentUserReader != null &&
          authenticatedRouteReader == null) {
        return null;
      }
      final destination = user == null ? null : await destinationFor(user);
      return authRedirectForPath(
        path: path,
        hasSession: user != null,
        destination: destination,
      );
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const _AuthStartupScreen(),
      ),
      GoRoute(
        path: '/welcome',
        name: AppRoute.welcome,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/welcome-new-member',
        name: AppRoute.welcomeNewMember,
        builder: (context, state) {
          final email = state.uri.queryParameters['email'] ?? '';
          return WelcomeNewMemberScreen(email: email);
        },
      ),
      GoRoute(
        path: '/login-email',
        name: AppRoute.loginEmail,
        builder: (context, state) =>
            loginEmailWidget ?? const LoginEmailScreen(),
      ),
      GoRoute(
        path: '/login-password',
        name: AppRoute.loginPassword,
        builder: (context, state) {
          final email = state.uri.queryParameters['email'] ?? '';
          final sessionExpired =
              state.uri.queryParameters['sessionExpired'] == 'true';
          return LoginPasswordScreen(
            email: email,
            sessionExpired: sessionExpired,
          );
        },
      ),
      GoRoute(
        path: '/register-email',
        name: AppRoute.registerEmail,
        builder: (context, state) => const RegisterEmailScreen(),
      ),
      GoRoute(
        path: '/choose-account-type',
        name: AppRoute.chooseAccountType,
        builder: (context, state) {
          final email = state.uri.queryParameters['email'] ?? '';
          return ChooseAccountTypeScreen(email: email);
        },
      ),
      GoRoute(
        path: '/customer-profile',
        name: AppRoute.customerProfile,
        builder: (context, state) {
          final email = state.uri.queryParameters['email'] ?? '';
          final accountType = AccountType.values.byName(
            state.uri.queryParameters['accountType'] ??
                AccountType.customer.name,
          );
          final screen = CustomerProfileScreen(
            email: email,
            accountType: accountType,
          );
          return accountType == AccountType.customer
              ? CustomerThemeScope(child: screen)
              : screen;
        },
      ),
      GoRoute(
        path: '/technician-application',
        name: AppRoute.technicianApplication,
        builder: (context, state) {
          final email = state.uri.queryParameters['email'] ?? '';
          final resume = state.uri.queryParameters['resume'] == 'true';
          final accountType = AccountType.values.byName(
            state.uri.queryParameters['accountType'] ??
                AccountType.technician.name,
          );
          return TechnicianApplicationScreen(
            email: email,
            accountType: accountType,
            resume: resume,
          );
        },
      ),
      GoRoute(
        path: '/pending-approval',
        name: AppRoute.pendingApproval,
        builder: (context, state) => const PendingApprovalScreen(),
      ),
      GoRoute(
        path: '/technician-rejected',
        name: AppRoute.technicianRejected,
        builder: (context, state) => TechnicianRejectedScreen(
          reason: state.uri.queryParameters['reason'] ?? '',
        ),
      ),
      GoRoute(
        path: '/technician-suspended',
        name: AppRoute.technicianSuspended,
        builder: (context, state) => const TechnicianSuspendedScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        name: AppRoute.forgotPassword,
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/customer-home',
        name: AppRoute.customerHome,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) =>
            const CustomerThemeScope(child: CustomerHomeScreen()),
      ),
      GoRoute(
        path: '/customer-profile/account',
        name: AppRoute.customerAccountProfile,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) =>
            const CustomerThemeScope(child: CustomerAccountProfileScreen()),
      ),
      GoRoute(
        path: '/customer-explore',
        name: AppRoute.customerExplore,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) =>
            const CustomerThemeScope(child: CustomerExploreScreen()),
      ),
      GoRoute(
        path: '/customer-bookings',
        name: AppRoute.customerBookings,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) =>
            const CustomerThemeScope(child: CustomerBookingHistoryScreen()),
      ),
      GoRoute(
        path: '/customer-messages',
        name: AppRoute.customerMessages,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) => CustomerThemeScope(
          child: ChatInboxScreen(
            role: ChatInboxRole.customer,
            onOpenChat: (bookingId) => context.pushNamed(
              AppRoute.customerChatRoom,
              pathParameters: {'bookingId': bookingId},
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/customer/chat/:bookingId',
        name: AppRoute.customerChatRoom,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) => CustomerThemeScope(
          child: ChatRoomScreen(
            bookingId: state.pathParameters['bookingId']!,
            role: ChatRoomRole.customer,
            onOpenBooking: (bookingId) => context.pushNamed(
              AppRoute.customerBookingDetail,
              pathParameters: {'bookingId': bookingId},
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/customer/bookings/:bookingId/review',
        name: AppRoute.customerServiceReview,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) => CustomerThemeScope(
          child: CustomerReviewScreen(
            bookingId: state.pathParameters['bookingId']!,
            initialRating: state.extra is int ? state.extra as int : null,
          ),
        ),
      ),
      GoRoute(
        path: '/customer/bookings/:bookingId',
        name: AppRoute.customerBookingDetail,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) => CustomerThemeScope(
          child: CustomerBookingDetailScreen(
            bookingId: state.pathParameters['bookingId']!,
          ),
        ),
      ),
      GoRoute(
        path: '/technician-home',
        name: AppRoute.technicianHome,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => const TechnicianHomeScreen(),
      ),
      GoRoute(
        path: '/technician/reviews',
        name: AppRoute.technicianReviews,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => const TechnicianReviewsScreen(),
      ),
      GoRoute(
        path: '/technician-profile',
        name: AppRoute.technicianProfile,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => const TechnicianProfileScreen(),
      ),
      GoRoute(
        path: '/technician-services',
        name: AppRoute.technicianServices,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => const TechnicianServicesScreen(),
      ),
      GoRoute(
        path: '/technician-jobs',
        name: AppRoute.technicianJobs,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => const TechnicianJobsScreen(),
      ),
      GoRoute(
        path: '/technician-messages',
        name: AppRoute.technicianMessages,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => ChatInboxScreen(
          role: ChatInboxRole.technician,
          onOpenChat: (bookingId) => context.pushNamed(
            AppRoute.technicianChatRoom,
            pathParameters: {'bookingId': bookingId},
          ),
          onNavigateHome: () => context.goNamed(AppRoute.technicianHome),
          onNavigateJobs: () => context.goNamed(AppRoute.technicianJobs),
          onNavigateProfile: () =>
              context.pushNamed(AppRoute.technicianProfile),
        ),
      ),
      GoRoute(
        path: '/technician/chat/:bookingId',
        name: AppRoute.technicianChatRoom,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => ChatRoomScreen(
          bookingId: state.pathParameters['bookingId']!,
          role: ChatRoomRole.technician,
          openQuotationOnLoad: state.extra == true,
          openAdditionalCostOnLoad:
              state.extra == ChatRoomEntryIntent.additionalCost,
          onOpenBooking: (bookingId) => context.pushNamed(
            AppRoute.technicianJobDetail,
            pathParameters: {'bookingId': bookingId},
          ),
        ),
      ),
      GoRoute(
        path: '/technician/jobs/:bookingId',
        name: AppRoute.technicianJobDetail,
        redirect: (context, state) => technicianRedirect(),
        builder: (context, state) => TechnicianJobDetailScreen(
          bookingId: state.pathParameters['bookingId']!,
        ),
      ),
      GoRoute(
        path: '/technician/:technicianId',
        name: AppRoute.technicianDetail,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) => CustomerThemeScope(
          child: TechnicianDetailScreen(
            technician: state.extra is RecommendedTechnician
                ? state.extra! as RecommendedTechnician
                : null,
          ),
        ),
      ),
      GoRoute(
        path: '/customer/technician/:technicianId/book',
        name: AppRoute.customerBooking,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) {
          final technician = state.extra is RecommendedTechnician
              ? state.extra! as RecommendedTechnician
              : null;
          return CustomerThemeScope(
            child: CustomerBookingScreen(
              technicianProfileId: state.pathParameters['technicianId']!,
              technicianName: technician?.fullName ?? 'Technician',
            ),
          );
        },
      ),
      GoRoute(
        path: '/customer/booking/confirmation',
        name: AppRoute.customerBookingConfirmation,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) => CustomerThemeScope(
          child: BookingConfirmationScreen(
            confirmation: state.extra is BookingConfirmation
                ? state.extra! as BookingConfirmation
                : null,
          ),
        ),
      ),
      GoRoute(
        path: '/customer/booking/review',
        name: AppRoute.customerBookingReview,
        redirect: (context, state) =>
            Supabase.instance.client.auth.currentSession == null
            ? '/login-email'
            : null,
        builder: (context, state) => CustomerThemeScope(
          child: CustomerBookingReviewScreen(
            review: state.extra is CustomerBookingReviewArguments
                ? state.extra! as CustomerBookingReviewArguments
                : null,
          ),
        ),
      ),
    ],
  );
}

final GoRouter appRouter = createAppRouter(
  authStateChanges: Supabase.instance.client.auth.onAuthStateChange,
);

class _AuthStartupScreen extends StatelessWidget {
  const _AuthStartupScreen();

  @override
  Widget build(BuildContext context) => const Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: Color(0xFFFAF9F6),
      child: Center(
        child: SizedBox.square(
          dimension: 28,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      ),
    ),
  );
}
