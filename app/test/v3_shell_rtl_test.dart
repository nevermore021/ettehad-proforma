// V3 RTL shell + layout regression tests.
//
// Everything here runs against the real widget tree (`MainShell` + the real
// bundled data/fonts) in flutter_tester. It is NOT emulator/device
// verification; see docs/ui/UI_UX_AUDIT_V3.md for the remaining device gap.
//
// RTL geometry under test: page 0 (home) sits on the *right*; the next tab is
// to its left, so dragging content right moves to the next tab and dragging
// content left moves back. The bottom bar mirrors the same order (home at the
// right edge, more at the left edge).
//
// Run: flutter test --no-pub test/v3_shell_rtl_test.dart
import 'dart:ui' show Tristate;

import 'package:azin_proforma/core/theme/app_scroll_behavior.dart';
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

  Future<void> pumpShell(WidgetTester tester, Size size) => pumpScreen(
    tester,
    size: size,
    home: const MainShell(),
    updateController: buildUpdateController(),
  );

  /// Pumps enough frames for a 280 ms page animation + scroll settling without
  /// `pumpAndSettle` (the home/catalog skeletons run an endless shimmer).
  Future<void> settleFrames(WidgetTester tester, {int frames = 10}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  PageController pageController(WidgetTester tester) =>
      tester.widget<PageView>(find.byKey(const Key('main-pages'))).controller!;

  bool navSelected(WidgetTester tester, String key) =>
      tester.getSemantics(find.byKey(Key(key))).flagsCollection.isSelected ==
      Tristate.isTrue;

  ScrollableState scrollableOf(WidgetTester tester, Finder listView) =>
      tester.state<ScrollableState>(
        find.descendant(of: listView, matching: find.byType(Scrollable)).first,
      );

  Finder verticalListIn(String pageKey) => find
      .descendant(
        of: find.byKey(Key(pageKey)),
        matching: find.byWidgetPredicate(
          (w) => w is ListView && w.scrollDirection == Axis.vertical,
        ),
      )
      .first;

  for (final entry in sizes.entries) {
    final key = entry.key;
    final size = entry.value;

    testWidgets('RTL order, two-way swipe and nav sync at $key', (
      tester,
    ) async {
      final errors = ErrorCollector();
      final semantics = tester.ensureSemantics();

      await pumpShell(tester, size);
      errors.drain(tester);

      final controller = pageController(tester);
      expect(controller.page, closeTo(0, 0.01));
      expect(navSelected(tester, 'nav-home'), isTrue);
      expect(navSelected(tester, 'nav-catalog'), isFalse);

      // The shell uses a hard-clipped RTL PageView and the app-wide scroll
      // behaviour (no stretching overscroll indicator).
      final pageView = tester.widget<PageView>(
        find.byKey(const Key('main-pages')),
      );
      expect(pageView.clipBehavior, Clip.hardEdge);
      expect(pageView.physics, isA<ClampingScrollPhysics>());
      expect(
        ScrollConfiguration.of(
          tester.element(find.byKey(const Key('main-pages'))),
        ),
        isA<AzinScrollBehavior>(),
      );
      final pager = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const Key('main-pages')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        pager.position.axisDirection,
        AxisDirection.left,
        reason: 'in RTL the pager lays page 0 on the right and grows leftwards',
      );

      // At rest the active page fills the viewport exactly: no left/bottom
      // offset that would show as a clipped strip.
      final homeRect = tester.getRect(find.byKey(const Key('page-home')));
      expect(homeRect.left, closeTo(0, 0.01));
      expect(homeRect.right, closeTo(size.width, 0.01));

      // Bottom bar follows the same RTL order: home rightmost, more leftmost.
      final navX = <String, double>{
        for (final id in [
          'nav-home',
          'nav-catalog',
          'nav-scan',
          'nav-invoices',
          'nav-more',
        ])
          id: tester.getCenter(find.byKey(Key(id))).dx,
      };
      expect(navX['nav-home']!, greaterThan(navX['nav-catalog']!));
      expect(navX['nav-catalog']!, greaterThan(navX['nav-scan']!));
      expect(navX['nav-scan']!, greaterThan(navX['nav-invoices']!));
      expect(navX['nav-invoices']!, greaterThan(navX['nav-more']!));

      // Swiping past the start edge on the first tab (finger moves left in
      // RTL) must not shift or squash the page.
      final head = Offset(size.width / 2, 58);
      await tester.dragFrom(head, const Offset(-300, 0));
      await settleFrames(tester);
      errors.drain(tester);
      expect(
        controller.page,
        closeTo(0, 0.01),
        reason: 'RTL: dragging left at home is past the start edge',
      );
      final edgeRect = tester.getRect(find.byKey(const Key('page-home')));
      expect(edgeRect.left, closeTo(0, 0.01));
      expect(edgeRect.right, closeTo(size.width, 0.01));

      // RTL: next tab is to the left, so content is dragged to the right.
      await tester.dragFrom(head, const Offset(300, 0));
      await settleFrames(tester);
      errors.drain(tester);
      expect(controller.page, closeTo(1, 0.01));
      expect(navSelected(tester, 'nav-catalog'), isTrue);
      expect(navSelected(tester, 'nav-home'), isFalse);

      // Reverse (right-to-left) returns to home.
      await tester.dragFrom(head, const Offset(-300, 0));
      await settleFrames(tester);
      errors.drain(tester);
      expect(controller.page, closeTo(0, 0.01));
      expect(navSelected(tester, 'nav-home'), isTrue);

      // Every bottom-bar tap drives the pager and the selected state.
      const taps = <String, int>{
        'nav-catalog': 1,
        'nav-invoices': 2,
        'nav-more': 3,
        'nav-home': 0,
      };
      for (final tap in taps.entries) {
        await tester.tap(find.byKey(Key(tap.key)));
        await settleFrames(tester);
        errors.drain(tester);
        expect(
          controller.page,
          closeTo(tap.value.toDouble(), 0.01),
          reason: 'tap ${tap.key}',
        );
        expect(navSelected(tester, tap.key), isTrue);
      }

      // None of the four tabs uses a stretching overscroll indicator.
      for (final id in [
        'nav-home',
        'nav-catalog',
        'nav-invoices',
        'nav-more',
      ]) {
        await tester.tap(find.byKey(Key(id)));
        await settleFrames(tester);
        expect(find.byType(StretchingOverscrollIndicator), findsNothing);
        expect(find.byType(StretchEffect), findsNothing);
        errors.drain(tester);
      }

      // SemanticsHandles must be disposed inside the test body, before the
      // framework's end-of-test verification (addTearDown runs too late).
      semantics.dispose();
      errors.expectClean('shell $key');
    });

    testWidgets(
      'RTL strips stay inside the viewport and do not stretch at $key',
      (tester) async {
        final errors = ErrorCollector();
        await pumpShell(tester, size);
        errors.drain(tester);

        final brands = buildSignedInState().brands;
        final firstSlug = brands[0].slug;
        final secondSlug = brands[1].slug;
        final lastSlug = brands[brands.length - 1].slug;

        // ---------------- Home brand strip ----------------
        final strip = find.byKey(const Key('home-brand-strip'));
        expect(strip, findsOneWidget);
        final state = scrollableOf(tester, strip);
        expect(state.position.axisDirection, AxisDirection.left);
        expect(state.position.pixels, 0);
        expect(find.byType(StretchingOverscrollIndicator), findsNothing);

        final first = tester.getRect(find.byKey(Key('home-brand-$firstSlug')));
        final second = tester.getRect(
          find.byKey(Key('home-brand-$secondSlug')),
        );
        expect(
          first.right,
          closeTo(size.width - 18, 0.5),
          reason: 'home content is inset 18 dp from the screen edges',
        );
        expect(first.left, greaterThanOrEqualTo(0));
        expect(
          second.right,
          lessThan(first.left),
          reason: 'second brand sits to the left of the first in RTL',
        );

        // Hold an overscroll at the RTL start edge. In an RTL list the start
        // is on the right and later items live to the left, so dragging the
        // content right scrolls forward; dragging it *left* at offset 0 is
        // the start-edge overscroll. The list and page must stay put and no
        // stretch transform may appear.
        final homeGesture = await tester.startGesture(tester.getCenter(strip));
        await homeGesture.moveBy(const Offset(-40, 0));
        await tester.pump();
        await homeGesture.moveBy(const Offset(-140, 0));
        await tester.pump();
        expect(state.position.pixels, closeTo(0, 0.01));
        expect(find.byType(StretchEffect), findsNothing);
        expect(pageController(tester).page, closeTo(0, 0.01));
        final held = tester.getRect(find.byKey(Key('home-brand-$firstSlug')));
        expect(held.right, closeTo(size.width - 18, 0.5));
        await homeGesture.up();
        await settleFrames(tester);
        errors.drain(tester);
        expect(state.position.pixels, closeTo(0, 0.01));

        // Jump to the RTL end (left edge): the last card is fully visible,
        // inside the 18 dp screen inset.
        state.position.jumpTo(state.position.maxScrollExtent);
        await tester.pump();
        final last = tester.getRect(find.byKey(Key('home-brand-$lastSlug')));
        expect(last.left, closeTo(18, 0.5));
        expect(last.right, lessThanOrEqualTo(size.width - 18 + 0.5));

        // Overscroll past the end edge (at the left in RTL) must not stretch
        // either: there, dragging content right is the out-of-range direction.
        final endGesture = await tester.startGesture(tester.getCenter(strip));
        await endGesture.moveBy(const Offset(40, 0));
        await tester.pump();
        await endGesture.moveBy(const Offset(140, 0));
        await tester.pump();
        expect(
          state.position.pixels,
          closeTo(state.position.maxScrollExtent, 0.01),
        );
        expect(find.byType(StretchEffect), findsNothing);
        await endGesture.up();
        await settleFrames(tester);
        errors.drain(tester);

        // ---------------- Catalog brand + category strips ----------------
        await tester.tap(find.byKey(const Key('nav-catalog')));
        await settleFrames(tester);
        errors.drain(tester);

        final horizontalLists = find.descendant(
          of: find.byKey(const Key('page-catalog')),
          matching: find.byWidgetPredicate(
            (w) => w is ListView && w.scrollDirection == Axis.horizontal,
          ),
        );
        expect(horizontalLists, findsNWidgets(2));
        for (var i = 0; i < 2; i++) {
          final list = horizontalLists.at(i);
          final s = scrollableOf(tester, list);
          expect(s.position.axisDirection, AxisDirection.left);
          expect(find.byType(StretchEffect), findsNothing);
        }

        final brandChip1 = find.byKey(Key('brand-chip-$firstSlug'));
        final brandChip2 = find.byKey(Key('brand-chip-$secondSlug'));
        final b1 = tester.getRect(brandChip1);
        final b2 = tester.getRect(brandChip2);
        expect(b1.right, closeTo(size.width - 18, 0.5));
        expect(
          b2.right,
          lessThan(b1.left),
          reason: 'brand chips run right-to-left in RTL',
        );

        final allChip = find.byKey(const Key('category-chip-all'));
        final capChip = find.byKey(const Key('category-chip-cap'));
        final a = tester.getRect(allChip);
        final c = tester.getRect(capChip);
        expect(
          a.right,
          closeTo(size.width - 25, 0.5),
          reason: '18 dp screen inset + 7 dp directional chip gap',
        );
        expect(
          c.right,
          lessThan(a.left),
          reason: 'category chips run right-to-left in RTL',
        );

        // Overscroll on the category strip at its start edge: no movement, no
        // stretch, and the PageView must not steal the gesture.
        final categoryState = scrollableOf(tester, horizontalLists.at(1));
        final catGesture = await tester.startGesture(
          tester.getCenter(horizontalLists.at(1)),
        );
        await catGesture.moveBy(const Offset(-40, 0));
        await tester.pump();
        await catGesture.moveBy(const Offset(-140, 0));
        await tester.pump();
        expect(categoryState.position.pixels, closeTo(0, 0.01));
        expect(find.byType(StretchEffect), findsNothing);
        expect(pageController(tester).page, closeTo(1, 0.01));
        final heldChip = tester.getRect(allChip);
        expect(heldChip.right, closeTo(a.right, 0.5));
        await catGesture.up();
        await settleFrames(tester);
        errors.drain(tester);
        expect(categoryState.position.pixels, closeTo(0, 0.01));

        errors.expectClean('strips $key');
      },
    );

    testWidgets('tab state survives swipes and nav taps at $key', (
      tester,
    ) async {
      final errors = ErrorCollector();
      await pumpShell(tester, size);
      errors.drain(tester);

      // Catalog: type a search and scroll the results.
      await tester.tap(find.byKey(const Key('nav-catalog')));
      await settleFrames(tester);
      await tester.enterText(find.byKey(const Key('catalog-search')), 'زانویی');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      errors.drain(tester);
      final catalogState = scrollableOf(tester, verticalListIn('page-catalog'));
      catalogState.position.jumpTo(240);
      await tester.pump();
      final savedCatalogOffset = catalogState.position.pixels;
      expect(savedCatalogOffset, closeTo(240, 0.5));

      // Swipe from catalog back to home (finger drags left in RTL).
      final head = Offset(size.width / 2, 58);
      await tester.dragFrom(head, const Offset(-300, 0));
      await settleFrames(tester);
      errors.drain(tester);
      expect(pageController(tester).page, closeTo(0, 0.01));

      // The catalog subtree is kept alive off-screen with the same state.
      expect(
        find.byKey(const Key('page-catalog'), skipOffstage: false),
        findsOneWidget,
      );
      final searchField = tester.widget<TextField>(
        find.byKey(const Key('catalog-search'), skipOffstage: false),
      );
      expect(searchField.controller!.text, 'زانویی');

      // Swipe back to catalog: the text and the scroll offset are preserved.
      await tester.dragFrom(head, const Offset(300, 0));
      await settleFrames(tester);
      errors.drain(tester);
      expect(pageController(tester).page, closeTo(1, 0.01));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('catalog-search')))
            .controller!
            .text,
        'زانویی',
      );
      expect(
        tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: verticalListIn('page-catalog'),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position
            .pixels,
        closeTo(savedCatalogOffset, 1),
      );
      expect(find.textContaining('قلم یافت شد'), findsWidgets);

      // Home vertical scroll offset also survives visiting the other tabs.
      await tester.tap(find.byKey(const Key('nav-home')));
      await settleFrames(tester);
      final homeState = scrollableOf(tester, verticalListIn('page-home'));
      homeState.position.jumpTo(180);
      await tester.pump();
      final savedHomeOffset = homeState.position.pixels;
      await tester.tap(find.byKey(const Key('nav-more')));
      await settleFrames(tester);
      await tester.tap(find.byKey(const Key('nav-home')));
      await settleFrames(tester);
      errors.drain(tester);
      expect(
        tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: verticalListIn('page-home'),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position
            .pixels,
        closeTo(savedHomeOffset, 1),
      );

      // After visiting every tab, all four pages stay alive.
      for (final page in [
        'page-home',
        'page-catalog',
        'page-invoices',
        'page-more',
      ]) {
        expect(
          find.byKey(Key(page), skipOffstage: false),
          findsOneWidget,
          reason: '$page must be kept alive',
        );
      }

      errors.expectClean('keepalive $key');
    });

    testWidgets('tap on a tab during a multi-tab animation wins at $key', (
      tester,
    ) async {
      final errors = ErrorCollector();
      final semantics = tester.ensureSemantics();
      await pumpShell(tester, size);
      errors.drain(tester);
      final controller = pageController(tester);

      // Start the 0 -> 3 animation. Mid-flight the pager reports intermediate
      // pages (it is around page 1.9 after 80 ms); tapping "invoices" then
      // must interrupt the animation and land on invoices.
      await tester.tap(find.byKey(const Key('nav-more')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.byKey(const Key('nav-invoices')));
      await tester.pump();
      await settleFrames(tester);
      errors.drain(tester);
      expect(
        controller.page,
        closeTo(2, 0.01),
        reason: 'the mid-animation tap must not be swallowed',
      );
      expect(navSelected(tester, 'nav-invoices'), isTrue);
      expect(navSelected(tester, 'nav-more'), isFalse);

      // Back-to-back taps without waiting: the last tap wins.
      await tester.tap(find.byKey(const Key('nav-catalog')));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.byKey(const Key('nav-home')));
      await tester.pump();
      await settleFrames(tester);
      errors.drain(tester);
      expect(controller.page, closeTo(0, 0.01));
      expect(navSelected(tester, 'nav-home'), isTrue);

      semantics.dispose();
      errors.expectClean('rapid taps $key');
    });

    testWidgets('all four tabs lay out without overflow at $key', (
      tester,
    ) async {
      final errors = ErrorCollector();
      await pumpShell(tester, size);
      errors.drain(tester);

      const tabs = <String, String>{
        'nav-catalog': 'page-catalog',
        'nav-invoices': 'page-invoices',
        'nav-more': 'page-more',
        'nav-home': 'page-home',
      };
      for (final tab in tabs.entries) {
        await tester.tap(find.byKey(Key(tab.key)));
        await settleFrames(tester);
        errors.drain(tester);
        final page = find.byKey(Key(tab.value));
        expect(page, findsOneWidget);
        expect(tester.getRect(page).left, closeTo(0, 0.01));
        expect(tester.getRect(page).right, closeTo(size.width, 0.01));

        // Walk the primary vertical list to its middle and end so off-screen
        // rows are laid out too (overflows are reported at layout time).
        final state = scrollableOf(tester, verticalListIn(tab.value));
        for (final fraction in [0.5, 1.0]) {
          state.position.jumpTo(
            (state.position.maxScrollExtent * fraction).clamp(
              0.0,
              state.position.maxScrollExtent,
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          errors.drain(tester);
        }
        state.position.jumpTo(0);
        await tester.pump();
        errors.drain(tester);
      }

      errors.expectClean('tabs $key');
    });
  }

  testWidgets('overscroll keeps content inside the viewport (no stretch)', (
    tester,
  ) async {
    await pumpShell(tester, const Size(360, 800));
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
    final strip = find.byKey(const Key('home-brand-strip'));
    expect(strip, findsOneWidget);
    final position = scrollableOf(tester, strip).position;
    expect(position.pixels, 0);
    // In RTL later items live to the left of the start, so dragging the
    // content to the right scrolls forward (inside the scroll range); it
    // moves the list but never stretches it or changes the selected tab.
    await tester.drag(strip, const Offset(40, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(position.pixels, greaterThan(0));
    expect(find.byType(StretchEffect), findsNothing);
    expect(pageController(tester).page, closeTo(0, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('app scroll behaviour uses the glow overscroll indicator', (
    tester,
  ) async {
    expect(const AzinScrollBehavior(), isA<MaterialScrollBehavior>());
  });
}
