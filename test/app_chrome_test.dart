import 'package:alzheimers_care/app/app_chrome.dart';
import 'package:alzheimers_care/app/router.dart';
import 'package:alzheimers_care/app/theme.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<GoRouter> _open(
  WidgetTester tester,
  UserRole role,
  String path, {
  double bottomInset = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 780);
  tester.view.padding = FakeViewPadding(bottom: bottomInset);
  tester.view.viewPadding = FakeViewPadding(bottom: bottomInset);
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(sessionProvider.notifier).establishAuthenticatedSession(role);
  final router = container.read(appRouterProvider)..go(path);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.lightTheme,
        routerConfig: router,
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  return router;
}

String _path(GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.path;

Finder _tab(String label) =>
    find.descendant(of: find.byType(GlassTabBar), matching: find.text(label));

void main() {
  testWidgets('caregiver tabs open their pages and update the title', (
    tester,
  ) async {
    final router = await _open(
      tester,
      UserRole.caregiver,
      '/caregiver/dashboard',
    );
    for (final (label, path) in [
      ('Location', '/caregiver/location'),
      ('Alerts', '/caregiver/alerts'),
      ('Schedule', '/caregiver/schedules'),
      ('Profile', '/caregiver/profile'),
      ('Home', '/caregiver/dashboard'),
    ]) {
      await tester.tap(_tab(label));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(_path(router), path);
      expect(
        find.descendant(of: find.byType(TabHeader), matching: find.text(label)),
        findsOneWidget,
      );
    }
  });

  testWidgets('the Alerts tab says how many alerts are active', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, UserRole.caregiver, '/caregiver/dashboard');
    expect(find.bySemanticsLabel('Alerts, 1 active'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(GlassTabBar), matching: find.text('1')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('SOS is red even when it is not selected, and opens SOS', (
    tester,
  ) async {
    final router = await _open(tester, UserRole.patient, '/patient/today');
    expect(tester.widget<Text>(_tab('SOS')).style?.color, AppTheme.alertRed);
    expect(
      tester
          .getSize(
            find.ancestor(of: _tab('SOS'), matching: find.byType(InkWell)),
          )
          .height,
      greaterThanOrEqualTo(48),
    );

    await tester.tap(_tab('SOS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_path(router), '/patient/sos');
  });

  for (final (role, path) in [
    (UserRole.patient, '/patient/today'),
    (UserRole.patient, '/patient/sos'),
    (UserRole.patient, '/patient/settings'),
    (UserRole.caregiver, '/caregiver/dashboard'),
    (UserRole.caregiver, '/caregiver/alerts'),
    (UserRole.caregiver, '/caregiver/schedules'),
    (UserRole.caregiver, '/caregiver/profile'),
  ]) {
    testWidgets('$path can scroll its last item above the tab bar', (
      tester,
    ) async {
      // 48 is the height of Android's three-button navigation.
      await _open(tester, role, path, bottomInset: 48);
      final scrollable = find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      for (var i = 0; i < 3; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pump(const Duration(milliseconds: 300));
      }

      final barTop = tester
          .getTopLeft(
            find.descendant(
              of: find.byType(GlassTabBar),
              matching: find.byType(ClipRRect),
            ),
          )
          .dy;
      final texts = find.descendant(
        of: scrollable,
        matching: find.byType(RichText),
      );
      final lowest = texts
          .evaluate()
          .map((element) => tester.getBottomLeft(find.byWidget(element.widget)))
          .map((offset) => offset.dy)
          .reduce((a, b) => a > b ? a : b);
      expect(lowest, lessThan(barTop));
      // The page itself still continues behind the bar.
      expect(tester.getBottomLeft(scrollable).dy, greaterThan(barTop));
    });
  }

  for (final textScale in [1.0, 2.0]) {
    testWidgets('the patient is visible on the map at ${textScale}x text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await _open(
        tester,
        UserRole.caregiver,
        '/caregiver/location',
        bottomInset: 48,
      );
      final marker = find.byIcon(Icons.person_rounded);
      final card = find.ancestor(
        of: find.text('© OpenStreetMap contributors'),
        matching: find.byType(Card),
      );
      expect(
        tester.getBottomLeft(marker).dy,
        lessThan(tester.getTopLeft(card).dy),
      );
    });
  }

  testWidgets('the safe-zone card stays above the tab bar', (tester) async {
    await _open(
      tester,
      UserRole.caregiver,
      '/caregiver/location',
      bottomInset: 48,
    );
    final credit = find.text('© OpenStreetMap contributors');
    expect(credit.hitTestable(), findsOneWidget);
    expect(
      tester
          .getBottomLeft(find.ancestor(of: credit, matching: find.byType(Card)))
          .dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(GlassTabBar)).dy),
    );
  });

  testWidgets('high contrast makes the bar solid', (tester) async {
    Future<void> show({required bool highContrast}) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(highContrast: highContrast),
          child: Scaffold(
            bottomNavigationBar: GlassTabBar(
              tabs: const [
                GlassTab(
                  icon: Icons.home,
                  selectedIcon: Icons.home,
                  label: 'Home',
                ),
                GlassTab(
                  icon: Icons.person,
                  selectedIcon: Icons.person,
                  label: 'Profile',
                ),
              ],
              selectedIndex: 0,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );

    await show(highContrast: false);
    expect(find.byType(BackdropFilter), findsOneWidget);
    await show(highContrast: true);
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
