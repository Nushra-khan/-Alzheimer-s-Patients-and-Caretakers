import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers/app_state.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/signup_screen.dart';
import '../features/auth/forgot_password_screen.dart';
import '../features/auth/reset_password_screen.dart';
import '../features/auth/choose_role_screen.dart';
import '../features/auth/loading_screen.dart';
import '../features/patient/patient_shell_screen.dart';
import '../features/patient/today/today_screen.dart';
import '../features/patient/sos/sos_screen.dart';
import '../features/patient/settings/patient_settings_screen.dart';

import '../features/caregiver/caregiver_shell_screen.dart';
import '../features/caregiver/dashboard/caregiver_dashboard_screen.dart';
import '../features/caregiver/location/location_screen.dart';
import '../features/caregiver/alerts/alerts_screen.dart';
import '../features/caregiver/schedules/schedules_screen.dart';
import '../features/caregiver/profile/caregiver_profile_screen.dart';
import '../features/legal/legal.dart';
import '../features/profile/medical_id_screen.dart';
import '../features/profile/patient_profile_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(sessionProvider);
  final isPasswordRecovery = ref.watch(passwordRecoveryProvider);

  return GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      final path = state.uri.path;
      const resetPath = '/reset-password';
      final isPublic =
          path == '/login' || path == '/signup' || path == '/forgot-password';
      if (isPasswordRecovery && path != resetPath) return resetPath;
      if (path == resetPath && !isPasswordRecovery) return '/login';
      // Anyone can read these, including before creating an account.
      if (LegalDocument.values.any((document) => document.path == path)) {
        return null;
      }
      const loadingPath = '/loading';
      if (session.isRestoring) {
        return path == loadingPath ? null : loadingPath;
      }
      const chooseRolePath = '/choose-role';
      if (session.needsRole) {
        return path == chooseRolePath ? null : chooseRolePath;
      }
      if (path == chooseRolePath) {
        if (!session.isAuthenticated) return '/login';
        return session.canAccessPatient
            ? '/patient/today'
            : '/caregiver/dashboard';
      }
      if (isPublic && session.isAuthenticated) {
        return session.canAccessPatient
            ? '/patient/today'
            : '/caregiver/dashboard';
      }
      if (isPublic) return null;
      final isKnownPath =
          path.startsWith('/patient/') || path.startsWith('/caregiver/');
      if (!isKnownPath) {
        if (!session.isAuthenticated) return '/login';
        return session.canAccessPatient
            ? '/patient/today'
            : '/caregiver/dashboard';
      }
      if (path.startsWith('/patient') && !session.canAccessPatient) {
        return '/login';
      }
      if (path.startsWith('/caregiver') && !session.canAccessCaregiver) {
        return '/login';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/signup',
        builder: (context, state) => const SignupScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (context, state) => const ResetPasswordScreen(),
      ),
      GoRoute(
        path: '/loading',
        builder: (context, state) => const LoadingScreen(),
      ),
      for (final document in LegalDocument.values)
        GoRoute(
          path: document.path,
          builder: (context, state) => LegalScreen(document: document),
        ),
      // Full-screen pages opened on top of the tabs, so Back returns there.
      GoRoute(
        path: '/patient/profile-details',
        builder: (context, state) => const PatientProfileScreen(),
      ),
      GoRoute(
        path: '/patient/medical-id',
        builder: (context, state) => const MedicalIdScreen(),
      ),
      GoRoute(
        path: '/caregiver/patient-profile',
        builder: (context, state) =>
            const PatientProfileScreen(caregiverView: true),
      ),
      GoRoute(
        path: '/choose-role',
        builder: (context, state) => const ChooseRoleScreen(),
      ),
      // Patient Navigation Shell
      ShellRoute(
        builder: (context, state, child) {
          return PatientShellScreen(child: child);
        },
        routes: [
          GoRoute(
            path: '/patient/today',
            builder: (context, state) => const TodayScreen(),
          ),
          GoRoute(
            path: '/patient/sos',
            builder: (context, state) => const SosScreen(),
          ),
          GoRoute(
            path: '/patient/settings',
            builder: (context, state) => const PatientSettingsScreen(),
          ),
        ],
      ),
      // Caregiver Navigation Shell
      ShellRoute(
        builder: (context, state, child) {
          return CaregiverShellScreen(child: child);
        },
        routes: [
          GoRoute(
            path: '/caregiver/dashboard',
            builder: (context, state) => const CaregiverDashboardScreen(),
          ),
          GoRoute(
            path: '/caregiver/location',
            builder: (context, state) => const LocationScreen(),
          ),
          GoRoute(
            path: '/caregiver/alerts',
            builder: (context, state) => const AlertsScreen(),
          ),
          GoRoute(
            path: '/caregiver/schedules',
            builder: (context, state) => const SchedulesScreen(),
          ),
          GoRoute(
            path: '/caregiver/profile',
            builder: (context, state) => const CaregiverProfileScreen(),
          ),
        ],
      ),
    ],
  );
});
