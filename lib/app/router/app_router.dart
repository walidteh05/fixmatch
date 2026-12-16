import 'package:flutter/widgets.dart';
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
import '../../features/customer/data/customer_marketplace_repository.dart';
import '../../features/customer/booking/presentation/screens/customer_booking_screen.dart';
import '../../features/customer/booking/presentation/screens/booking_confirmation_screen.dart';
import '../../features/customer/booking/domain/booking_models.dart';
import '../../features/customer/booking_history/presentation/screens/customer_booking_detail_screen.dart';
import '../../features/customer/booking_history/presentation/screens/customer_booking_history_screen.dart';
import '../../features/technician/presentation/screens/pending_approval_screen.dart';
import '../../features/technician/presentation/screens/technician_application_screen.dart';
import '../../features/technician/presentation/screens/technician_home_screen.dart';
import '../../features/technician/presentation/screens/technician_jobs_screen.dart';
import '../../features/technician/presentation/screens/technician_job_detail_screen.dart';
import '../../features/technician/presentation/screens/technician_profile_screen.dart';
import '../../features/technician/presentation/screens/technician_services_screen.dart';
import '../../features/technician/presentation/screens/technician_rejected_screen.dart';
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

GoRouter createAppRouter({
  String initialLocation = '/welcome',
  User? Function()? currentUserReader,
  Future<String?> Function(String profileId)? technicianRoleReader,
  Widget? loginEmailWidget,
}) {
  Future<String?> technicianRedirect() => _technicianRouteRedirect(
    currentUserReader: currentUserReader,
    technicianRoleReader: technicianRoleReader,
  );

  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(path: '/', redirect: (context, state) => '/welcome'),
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
    ],
  );
}

final GoRouter appRouter = createAppRouter();
