import 'package:alzheimers_care/app/app_chrome.dart';
import 'package:alzheimers_care/app/router.dart';
import 'package:alzheimers_care/app/theme.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Many people who use Memora make their phone's text larger. These tests open
// the main screens with sample data and check that nothing is cut off, no word
// or time is split across lines, and text has enough contrast.

const _screens = <(String, UserRole)>[
  ('/patient/today', UserRole.patient),
  ('/patient/sos', UserRole.patient),
  ('/patient/settings', UserRole.patient),
  ('/caregiver/dashboard', UserRole.caregiver),
  ('/caregiver/location', UserRole.caregiver),
  ('/caregiver/alerts', UserRole.caregiver),
  ('/caregiver/schedules', UserRole.caregiver),
  ('/caregiver/profile', UserRole.caregiver),
];

/// Tests use a very wide placeholder font unless the app's font is loaded.
Future<void> _loadInter() async {
  final loader = FontLoader('Inter');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    loader.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
  }
  await loader.load();
}

Future<void> _open(
  WidgetTester tester,
  String path,
  UserRole role, {
  required double width,
  required double textScale,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 780);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);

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
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(router.routerDelegate.currentConfiguration.uri.path, path);
}

/// Runs [check] on the first view and after each scroll to the bottom.
Future<void> _throughScreen(
  WidgetTester tester,
  Future<void> Function() check,
) async {
  await check();
  final scrollables = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  if (scrollables.evaluate().isEmpty) return;
  final position = tester.state<ScrollableState>(scrollables.first).position;
  for (var i = 0; i < 30; i++) {
    if (position.pixels >= position.maxScrollExtent) return;
    position.jumpTo(
      (position.pixels + 400).clamp(0, position.maxScrollExtent).toDouble(),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await check();
  }
}

final _label = RegExp('label: "(.*?)"', dotAll: true);

/// Low-contrast text, except page text that is passing behind the frosted
/// tab bar. That text is checked when it has scrolled clear of the bar. The
/// bar's own labels are always checked.
Future<List<String>> _lowContrastText(WidgetTester tester) async {
  final result = await textContrastGuideline.evaluate(tester);
  if (result.passed) return const [];
  final bar = find.byType(GlassTabBar);
  final barTop = tester.getTopLeft(bar).dy;

  bool isBehindBar(String problem) {
    final label = _label.firstMatch(problem)?.group(1);
    if (label == null) return false;
    // Positions in the message leave out the header, so find the real one.
    final text = find.text(label);
    final count = text.evaluate().length;
    if (count == 0) return false;
    if (find.descendant(of: bar, matching: text).evaluate().isNotEmpty) {
      return false;
    }
    return [
      for (var i = 0; i < count; i++) tester.getBottomLeft(text.at(i)).dy,
    ].every((bottom) => bottom > barTop);
  }

  final problems = (result.reason ?? '').split('SemanticsNode#').skip(1);
  // Never pass a failure just because its message could not be read.
  if (problems.isEmpty) return [result.reason ?? 'Low contrast'];
  return problems.where((problem) => !isBehindBar(problem)).toList();
}

final _word = RegExp(r'[A-Za-z0-9:]+');

/// Words and times that continue on the next line, like "8:0" / "0".
Set<String> _splitWords(WidgetTester tester) {
  final found = <String>{};
  for (final paragraph
      in tester.allRenderObjects.whereType<RenderParagraph>()) {
    if (!paragraph.hasSize) continue;
    final text = paragraph.text.toPlainText();
    for (final match in _word.allMatches(text)) {
      final lines = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: match.start, extentOffset: match.end),
          )
          .map((box) => box.top.round())
          .toSet();
      if (lines.length > 1) found.add('"${match[0]}" in "$text"');
    }
  }
  return found;
}

void main() {
  setUpAll(_loadInter);

  for (final (path, role) in _screens) {
    for (final width in [360.0, 412.0]) {
      for (final textScale in [1.0, 1.3, 1.5, 2.0]) {
        testWidgets('$path fits at ${width.toInt()} px, ${textScale}x text', (
          tester,
        ) async {
          await _open(tester, path, role, width: width, textScale: textScale);
          final split = <String>{};
          // Anything running off the screen fails the test by itself.
          await _throughScreen(tester, () async {
            split.addAll(_splitWords(tester));
          });
          expect(split, isEmpty, reason: 'Words split across lines');
        });
      }
    }

    testWidgets('$path uses Inter for all of its text', (tester) async {
      await _open(tester, path, role, width: 360, textScale: 1);
      final otherFonts = <String>{};
      await _throughScreen(tester, () async {
        for (final paragraph
            in tester.allRenderObjects.whereType<RenderParagraph>()) {
          paragraph.text.visitChildren((span) {
            final family = span.style?.fontFamily;
            final isIcon = family?.contains('Icons') ?? false;
            if (span is TextSpan &&
                (span.text ?? '').trim().isNotEmpty &&
                !isIcon &&
                family != 'Inter') {
              otherFonts.add('"${span.text}" uses $family');
            }
            return true;
          });
        }
      });
      expect(otherFonts, isEmpty);
    });

    testWidgets('$path text has enough contrast', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, path, role, width: 360, textScale: 1);
      final problems = <String>{};
      await _throughScreen(tester, () async {
        problems.addAll(await _lowContrastText(tester));
      });
      semantics.dispose();
      expect(problems, isEmpty);
    });
  }

  testWidgets('Today shows the whole name of the next medicine', (
    tester,
  ) async {
    await _open(
      tester,
      '/patient/today',
      UserRole.patient,
      width: 360,
      textScale: 2,
    );
    final headline = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.textContaining(RegExp('^(Next: |All done)')),
        matching: find.byType(RichText),
      ),
    );
    expect(headline.didExceedMaxLines, isFalse);
    expect(headline.overflow, isNot(TextOverflow.ellipsis));
  });

  testWidgets('the safe-zone card leaves the map visible with large text', (
    tester,
  ) async {
    await _open(
      tester,
      '/caregiver/location',
      UserRole.caregiver,
      width: 360,
      textScale: 2,
    );
    final credit = find.text('© OpenStreetMap contributors');
    final card = find.ancestor(of: credit, matching: find.byType(Card));
    final mapArea = find.ancestor(of: card, matching: find.byType(Stack)).first;
    void expectHalfTheMapVisible() => expect(
      tester.getSize(card).height,
      lessThanOrEqualTo(tester.getSize(mapArea).height / 2),
    );

    // Closed at first, with the required map credit still showing.
    expect(find.textContaining('Radius: '), findsNothing);
    expect(credit.hitTestable(), findsOneWidget);
    expectHalfTheMapVisible();

    await tester.tap(find.byTooltip('Show safe zone details'));
    await tester.pump();
    expect(find.textContaining('Radius: '), findsOneWidget);
    expect(credit.hitTestable(), findsOneWidget);
    expectHalfTheMapVisible();

    await tester.tap(find.byTooltip('Hide safe zone details'));
    await tester.pump();
    expect(find.textContaining('Radius: '), findsNothing);
  });

  testWidgets('caregiver Home does not show the patient ID', (tester) async {
    await _open(
      tester,
      '/caregiver/dashboard',
      UserRole.caregiver,
      width: 360,
      textScale: 1,
    );
    expect(find.textContaining('ID:'), findsNothing);
    expect(find.text('Inside the safe zone'), findsOneWidget);
  });
}
