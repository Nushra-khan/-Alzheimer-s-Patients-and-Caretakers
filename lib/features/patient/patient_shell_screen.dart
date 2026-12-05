import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_chrome.dart';
import '../../app/theme.dart';
import '../../core/providers/app_state.dart';
import '../auth/auth_service.dart';

class PatientShellScreen extends ConsumerWidget {
  const PatientShellScreen({super.key, required this.child});

  final Widget child;

  static const _paths = ['/patient/today', '/patient/sos', '/patient/settings'];

  int _selectedIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/patient/sos')) return 1;
    if (location.startsWith('/patient/settings')) return 2;
    return 0;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patient = ref.watch(patientProvider);
    final careData = ref.watch(careBootstrapProvider);
    ref.watch(careRealtimeProvider);
    // Keeps location sharing running while the patient is signed in.
    ref.watch(locationTrackerProvider);
    // Loads the patient's choice now, so it is ready if they press SOS.
    ref.watch(sosLocationFinderProvider);
    // Keeps medicine and routine reminders scheduled on this phone.
    ref.watch(reminderSyncProvider);
    final selectedIndex = _selectedIndex(context);
    final onSosTab = selectedIndex == 1;
    // Keeps trying to send an SOS, whichever tab is open.
    final sosPending = ref.watch(
      sosOutboxProvider.select((delivery) => delivery.pending != null),
    );
    ref.listen(sosOutboxProvider, (previous, next) {
      if (onSosTab ||
          next.lastSent == null ||
          next.lastSent == previous?.lastSent) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your SOS has been sent.'),
          duration: Duration(seconds: 8),
        ),
      );
    });
    final page = careData.when(
      data: (_) => child,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) =>
          SafeArea(top: false, child: _LoadErrorView(error: error)),
    );

    // Android Back: return to Today from other tabs; exit only from Today.
    return PopScope(
      canPop: selectedIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/patient/today');
      },
      child: Scaffold(
        extendBody: true,
        // The patient's own name and photo help them recognise their app.
        appBar: TabHeader(
          title: patient.name.isEmpty ? 'Memora' : patient.name,
          subtitle: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: patient.isDeviceOnline
                      ? AppTheme.successGreen
                      : AppTheme.textSecondary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  patient.lastSyncTime == null
                      ? 'Never synced'
                      : 'Synced ${_formatTimeAgo(patient.lastSyncTime!)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tabHeaderSubtitleStyle,
                ),
              ),
            ],
          ),
          trailing: HeaderProfileButton(
            name: patient.name,
            photoUrl: patient.photoUrl,
            onTap: () => context.push('/patient/profile-details'),
          ),
        ),
        body: Column(
          children: [
            if (sosPending && !onSosTab) const _UnsentSosBanner(),
            Expanded(
              key: const ValueKey('page'),
              // SOS must work offline. Replacing it with a loading or error
              // page would also stop its countdown, and nothing would be sent.
              child: onSosTab ? child : page,
            ),
          ],
        ),
        bottomNavigationBar: GlassTabBar(
          tabs: const [
            GlassTab(
              icon: CupertinoIcons.sun_max,
              selectedIcon: CupertinoIcons.sun_max_fill,
              label: 'Today',
            ),
            GlassTab(
              icon: Icons.sos_rounded,
              selectedIcon: Icons.sos_rounded,
              label: 'SOS',
              isEmergency: true,
            ),
            GlassTab(
              icon: CupertinoIcons.gear_alt,
              selectedIcon: CupertinoIcons.gear_alt_fill,
              label: 'Settings',
            ),
          ],
          selectedIndex: selectedIndex,
          onSelected: (index) => context.go(_paths[index]),
        ),
      ),
    );
  }

  String _formatTimeAgo(DateTime time) {
    final difference = DateTime.now().difference(time);
    if (difference.inMinutes < 1) return 'just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    return '${difference.inDays}d ago';
  }
}

/// Shown on the other tabs while an SOS has not been sent.
class _UnsentSosBanner extends StatelessWidget {
  const _UnsentSosBanner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Material(
        color: AppTheme.alertRed,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => context.go('/patient/sos'),
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.sos_rounded, color: Colors.white, size: 28),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'SOS not sent yet. Tap for help.',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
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
      child: SingleChildScrollView(
        padding: tabContentPadding(context, horizontal: 24),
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
