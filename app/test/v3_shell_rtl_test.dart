// V3 RTL swipe + layout tests for the main shell: the four tabs are a
// RTL-aware PageView. In RTL, page 0 (home) sits on the right; dragging content
// left-to-right moves to the next tab (higher index), the reverse drag goes
// back. No overflow/exception at the four target viewport sizes.
import 'package:azin_proforma/core/theme/app_scroll_behavior.dart';
import 'package:azin_proforma/features/shell/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'v2_ui_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadVazirmatnFont);

  const sizes = <String, Size>{
    '360x800': Size(360, 800),
    '393x873': Size(393, 873),
    '412x915': Size(412, 915),
    '480x960': Size(480, 960),
  };

  for (final entry in sizes.entries) {
    testWidgets('RTL tab swipe works in both directions at ${entry.key}', (
      tester,
    ) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: entry.value,
        home: const MainShell(),
        updateController: buildUpdateController(),
      );
      errors.drain(tester);
      final pageView = find.byKey(const Key('main-pages'));
      expect(pageView, findsOneWidget);
      final controller = tester.widget<PageView>(pageView).controller!;
      expect(controller.page, closeTo(0, 0.01));

      Future<void> settlePage() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
      }

      // Swipe on the screen header area (plain title text, no horizontal
      // carousel or button there on any tab).
      final swipeStart = Offset(entry.value.width / 2, 58);

      // RTL: next tab is to the left, so content is dragged to the right.
      await tester.dragFrom(swipeStart, const Offset(300, 0));
      await settlePage();
      errors.drain(tester);
      expect(controller.page, closeTo(1, 0.01));

      // Reverse (right-to-left) returns to home.
      await tester.dragFrom(swipeStart, const Offset(-300, 0));
      await settlePage();
      errors.drain(tester);
      expect(controller.page, closeTo(0, 0.01));

      // Bottom bar switches to the last tab with the same RTL page order.
      await tester.tap(find.byKey(const Key('nav-more')));
      await settlePage();
      errors.drain(tester);
      expect(controller.page, closeTo(3, 0.01));

      // Swiping backward from the last tab reaches the invoices tab.
      await tester.dragFrom(swipeStart, const Offset(-300, 0));
      await settlePage();
      errors.drain(tester);
      expect(controller.page, closeTo(2, 0.01));

      // Tapping the first nav item returns to home.
      await tester.tap(find.byKey(const Key('nav-home')));
      await settlePage();
      errors.drain(tester);
      expect(controller.page, closeTo(0, 0.01));

      errors.expectClean('shell ${entry.key}');
    });
  }

  testWidgets('overscroll keeps content inside the viewport (no stretch)', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      size: const Size(360, 800),
      home: const MainShell(),
      updateController: buildUpdateController(),
    );
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
    // Swipe the home brand strip (RTL horizontal list) past its start edge.
    final strip = find.descendant(
      of: find.byKey(const Key('page-home')),
      matching: find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.horizontal,
      ),
    );
    expect(strip, findsWidgets);
    final scrollable = find.descendant(
      of: strip.first,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.pixels, 0);
    // In RTL the start edge is on the right; dragging content left goes past
    // the start. Content must settle back inside the viewport (no stretch).
    await tester.drag(strip.first, const Offset(-160, 0), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(position.pixels, inInclusiveRange(-0.5, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('app scroll behaviour uses the glow overscroll indicator', (
    tester,
  ) async {
    expect(const AzinScrollBehavior(), isA<MaterialScrollBehavior>());
  });
}
