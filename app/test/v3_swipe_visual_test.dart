// V3 visual evidence for the two reported swipe paths, rendered by the real
// widget tree at the four required sizes:
//
//  - v3_swipe_mid_<size>.png        home -> catalog drag held mid-flight
//  - v3_tab_catalog_<size>.png      catalog settled after the swipe
//  - v3_strip_overscroll_<size>.png home brand strip held in RTL start overscroll
//  - v3_strip_end_<size>.png        home brand strip scrolled to its RTL end
//
// These are flutter_tester renders (not emulator/device screenshots). They
// complement the device evidence produced separately by the release pipeline.
// Run: flutter test --no-pub test/v3_swipe_visual_test.dart
import 'package:azin_proforma/features/shell/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

  Future<void> settleFrames(WidgetTester tester, {int frames = 10}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  for (final entry in sizes.entries) {
    final key = entry.key;
    final width = entry.value.width;

    testWidgets('mid-swipe and overscroll visuals at $key', (tester) async {
      final errors = ErrorCollector();
      await pumpScreen(
        tester,
        size: entry.value,
        home: const MainShell(),
        updateController: buildUpdateController(),
      );
      errors.drain(tester);

      // ---- Tab swipe: hold the drag mid-flight and capture the transition.
      final head = Offset(width / 2, 58);
      final swipe = await tester.startGesture(head);
      await swipe.moveBy(const Offset(40, 0));
      await tester.pump();
      await swipe.moveBy(const Offset(100, 0));
      await tester.pump();
      // Both pages are on screen: home sliding out to the right, catalog
      // entering from the left, each hard-clipped at the viewport edge.
      final midHome = tester.getRect(
        find.byKey(const Key('page-home'), skipOffstage: false),
      );
      final midCatalog = tester.getRect(
        find.byKey(const Key('page-catalog'), skipOffstage: false),
      );
      expect(midHome.left, greaterThan(0));
      expect(midHome.left, lessThan(width));
      expect(midCatalog.right, lessThan(width + 0.01));
      expect(midCatalog.right, greaterThan(0));
      expect(midCatalog.left, lessThan(0));
      await capturePng(tester, 'v3_swipe_mid_$key');

      await swipe.moveBy(const Offset(160, 0));
      await tester.pump();
      await swipe.up();
      await settleFrames(tester);
      errors.drain(tester);
      expect(
        tester
            .widget<PageView>(find.byKey(const Key('main-pages')))
            .controller!
            .page,
        closeTo(1, 0.01),
      );
      final catalogRect = tester.getRect(find.byKey(const Key('page-catalog')));
      expect(catalogRect.left, closeTo(0, 0.01));
      expect(catalogRect.right, closeTo(width, 0.01));
      await capturePng(tester, 'v3_tab_catalog_$key');

      // ---- Home brand strip: held in overscroll at the RTL start (right)
      // edge; the strip must not move or stretch. In RTL, later items are to
      // the left, so dragging content *left* at offset 0 is the out-of-range
      // start-edge pull (dragging right scrolls forward normally).
      await tester.tap(find.byKey(const Key('nav-home')));
      await settleFrames(tester);
      errors.drain(tester);
      final strip = find.byKey(const Key('home-brand-strip'));
      final stripRect = tester.getRect(strip);
      final overscroll = await tester.startGesture(tester.getCenter(strip));
      await overscroll.moveBy(const Offset(-40, 0));
      await tester.pump();
      await overscroll.moveBy(const Offset(-140, 0));
      await tester.pump();
      expect(find.byType(StretchEffect), findsNothing);
      final heldRect = tester.getRect(strip);
      expect(heldRect.left, closeTo(stripRect.left, 0.01));
      expect(heldRect.right, closeTo(stripRect.right, 0.01));
      await capturePng(tester, 'v3_strip_overscroll_$key');
      await overscroll.up();
      await settleFrames(tester, frames: 6);
      errors.drain(tester);

      // ---- End of the strip (left edge in RTL): the last card is whole and
      // inside the 18 dp screen inset.
      final stripState = tester.state<ScrollableState>(
        find.descendant(of: strip, matching: find.byType(Scrollable)).first,
      );
      stripState.position.jumpTo(stripState.position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final lastSlug = buildSignedInState().brands.last.slug;
      final lastCard = tester.getRect(find.byKey(Key('home-brand-$lastSlug')));
      expect(lastCard.left, closeTo(18, 0.5));
      await capturePng(tester, 'v3_strip_end_$key');
      errors.drain(tester);

      errors.expectClean('swipe visuals $key');
    });
  }
}
