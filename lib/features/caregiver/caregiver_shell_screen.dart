import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../app/app_chrome.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/providers/app_state.dart';
import '../../core/push/push_service.dart';
import '../auth/auth_service.dart';

class CaregiverShellScreen extends ConsumerWidget {
  const CaregiverShellScreen({super.key, required this.child});

  final Widget child;

  static const _paths = [
    '/caregiver/dashboard',
    '/caregiver/location',
    '/caregiver/alerts',
    '/caregiver/schedules',
    '/caregiver/profile',
  ];

  int _selectedIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/caregiver/location')) return 1;
    if (location.startsWith('/caregiver/alerts')) return 2;
    if (location.startsWith('/caregiver/schedules')) return 3;
    if (location.startsWith('/caregiver/profile')) return 4;
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final careData = ref.watch(careBootstrapProvider);
    final caregiver = ref.watch(currentCaregiverProvider);
    ref.watch(careRealtimeProvider);
    final activeAlertCount = ref
        .watch(alertsProvider)
        .where((alert) => alert.status == AlertStatus.active)
        .length;
    final selectedIndex = _selectedIndex(context);
    final tabs = [
      const GlassTab(
        icon: CupertinoIcons.house,
        selectedIcon: CupertinoIcons.house_fill,
        label: 'Home',
      ),
      const GlassTab(
        icon: CupertinoIcons.location,
        selectedIcon: CupertinoIcons.location_fill,
        label: 'Location',
      ),
      GlassTab(
        icon: CupertinoIcons.bell,
        selectedIcon: CupertinoIcons.bell_fill,
        label: 'Alerts',
        badgeCount: activeAlertCount,
      ),
      const GlassTab(
        icon: CupertinoIcons.calendar,
        selectedIcon: CupertinoIcons.calendar,
        label: 'Schedule',
      ),
      const GlassTab(
        icon: CupertinoIcons.person,
        selectedIcon: CupertinoIcons.person_fill,
        label: 'Profile',
      ),
    ];

    // Android Back: return to Home from other tabs; exit only from Home.
    return _OpenAlertsOnNotificationTap(
      child: PopScope(
        canPop: selectedIndex == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) context.go('/caregiver/dashboard');
        },
        child: Scaffold(
          extendBody: true,
          appBar: TabHeader(
            title: tabs[selectedIndex].label,
            subtitle: _PatientSwitcher(showDate: selectedIndex == 0),
            trailing: HeaderProfileButton(
              name: caregiver.name,
              photoUrl: caregiver.photoUrl,
              onTap: () => context.go('/caregiver/profile'),
            ),
          ),
          body: careData.when(
            // Every tab except Profile shows the patient's data, so they show
            // the connect screen until a patient is linked.
            data: (status) =>
                status == CareBootstrapStatus.needsPatient && selectedIndex != 4
                ? const SafeArea(top: false, child: _ConnectPatientView())
                : child,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                SafeArea(top: false, child: _LoadErrorView(error: error)),
          ),
          bottomNavigationBar: GlassTabBar(
            tabs: tabs,
            selectedIndex: selectedIndex,
            onSelected: (index) => context.go(_paths[index]),
          ),
        ),
      ),
    );
  }
}

/// Opens the Alerts tab when the caregiver taps an alert notification.
class _OpenAlertsOnNotificationTap extends StatefulWidget {
  const _OpenAlertsOnNotificationTap({required this.child});

  final Widget child;

  @override
  State<_OpenAlertsOnNotificationTap> createState() =>
      _OpenAlertsOnNotificationTapState();
}

class _OpenAlertsOnNotificationTapState
    extends State<_OpenAlertsOnNotificationTap> {
  final _requests = PushService.instance.openAlertsRequests;

  @override
  void initState() {
    super.initState();
    _requests.addListener(_open);
    // A tap that launched the app may have arrived before this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  void _open() {
    if (!mounted || !PushService.instance.takeOpenAlertsRequest()) return;
    context.go('/caregiver/alerts');
  }

  @override
  void dispose() {
    _requests.removeListener(_open);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _ConnectPatientView extends ConsumerStatefulWidget {
  const _ConnectPatientView();

  @override
  ConsumerState<_ConnectPatientView> createState() =>
      _ConnectPatientViewState();
}

class _ConnectPatientViewState extends ConsumerState<_ConnectPatientView> {
  final _codeController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  /// Codes are 16 letters and numbers; accept them with spaces or dashes.
  static String _normalizeCode(String value) =>
      value.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

  Future<void> _connect() async {
    final repository = ref.read(careRepositoryProvider);
    if (repository == null) return;
    final code = _normalizeCode(_codeController.text);
    if (!RegExp(r'^[0-9A-F]{16}$').hasMatch(code)) {
      setState(
        () => _error = code.isEmpty
            ? 'Enter the code from the patient\'s phone'
            : 'Codes have 16 letters and numbers. Check and try again.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final patientId = await repository.acceptCareInvitation(code);
      // Show the patient just connected, even if others are linked too.
      ref.read(selectedPatientIdProvider.notifier).state = patientId;
      ref.invalidate(careBootstrapProvider);
      // Start live updates for the newly connected patient.
      ref.invalidate(careRealtimeProvider);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message.contains('invalid or expired')
              ? 'Invalid or expired code. Ask the patient for a new one.'
              : error.message,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = readableAuthError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.link_rounded, size: 52),
              const SizedBox(height: 12),
              const Text(
                'Connect patient',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Link this account to the person you care for to see their '
                'medicines, routines, location and alerts.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              const Text(
                'On the patient\'s phone, open Memora and go to '
                'Settings → Caregiver code. Enter that code below '
                'within 15 minutes.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _codeController,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Invitation code',
                  errorText: _error,
                ),
                onSubmitted: (_) => _connect(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _loading ? null : _connect,
                child: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Connect'),
              ),
              TextButton(
                onPressed: _loading
                    ? null
                    : () async {
                        await ref.read(sessionProvider.notifier).signOut();
                        if (context.mounted) context.go('/login');
                      },
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown when care data cannot load. Offers a retry and a way out, so the
/// user is never stuck on this screen.
class _LoadErrorView extends ConsumerWidget {
  const _LoadErrorView({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: AppTheme.textSecondary,
            ),
            const SizedBox(height: 12),
            const Text(
              'Unable to load data',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              readableAuthError(error),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => ref.invalidate(careBootstrapProvider),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
            TextButton(
              onPressed: () => ref.read(sessionProvider.notifier).signOut(),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
    );
  }
}

/// App bar title: "Memora", or a patient picker when the caregiver looks
/// after more than one patient.
/// The line under the header title: who is being cared for. With several
/// patients it is also the menu for switching between them.
class _PatientSwitcher extends ConsumerWidget {
  const _PatientSwitcher({required this.showDate});

  /// Home already shows the patient's name, so it shows today's date here.
  final bool showDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patients =
        ref.watch(accessiblePatientsProvider).valueOrNull ?? const [];
    if (patients.length < 2) {
      final patient = ref.watch(patientProvider);
      final showName =
          !showDate && patient.id.isNotEmpty && patient.name.isNotEmpty;
      return Text(
        showName
            ? 'Caring for ${patient.name}'
            : DateFormat('EEEE, d MMMM').format(DateTime.now()),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: tabHeaderSubtitleStyle,
      );
    }
    final currentId = ref.watch(patientProvider).id;
    final current =
        patients.where((patient) => patient.id == currentId).firstOrNull ??
        patients.first;
    return PopupMenuButton<String>(
      tooltip: 'Switch patient',
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onSelected: (id) =>
          ref.read(selectedPatientIdProvider.notifier).state = id,
      itemBuilder: (context) => [
        for (final patient in patients)
          CheckedPopupMenuItem<String>(
            value: patient.id,
            checked: patient.id == current.id,
            child: Text(patient.name),
          ),
      ],
      child: ConstrainedBox(
        // Easy to tap, even though the text is small.
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                'Caring for ${current.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tabHeaderSubtitleStyle.copyWith(
                  color: AppTheme.primaryDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              CupertinoIcons.chevron_down,
              size: 14,
              color: AppTheme.primaryDark,
            ),
          ],
        ),
      ),
    );
  }
}
