import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/glass/glass_surface.dart';
import 'package:soplay/core/widgets/app_tab_bar.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_tab_strip.dart';

void main() {
  late ScrollController scroll;
  late ValueNotifier<bool> pinned;
  var opened = 0;

  final backdrop = BackdropKey();

  Future<void> pump(WidgetTester tester) async {
    scroll = ScrollController();
    pinned = ValueNotifier(false);
    final tabs = TabController(length: 2, vsync: tester);
    opened = 0;
    addTearDown(() {
      scroll.dispose();
      pinned.dispose();
      tabs.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              CustomScrollView(
                controller: scroll,
                slivers: [
                  const SliverAppBar(
                    pinned: true,
                    backgroundColor: Colors.transparent,
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 300)),
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: DetailTabStrip(
                      stripKey: GlobalKey(),
                      pinned: pinned,
                      backdrop: backdrop,
                      tabBar: AppTabBar(
                        labels: const ['About', 'Similar'],
                        controller: tabs,
                        showDivider: false,
                        capsule: true,
                        background: Colors.transparent,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => opened++,
                      child: const SizedBox(height: 2000),
                    ),
                  ),
                ],
              ),
              DetailBarGlass(
                height: kToolbarHeight,
                visibility: 1,
                stripPinned: pinned,
                backdrop: backdrop,
              ),
            ],
          ),
        ),
      ),
    );
  }

  GlassEdge glassIn(WidgetTester tester, Type owner) =>
      tester.widget<GlassEdge>(
        find.descendant(
          of: find.byType(owner),
          matching: find.byType(GlassEdge),
        ),
      );

  testWidgets('the strip\'s glass carries on from the bar\'s while pinned', (
    tester,
  ) async {
    await pump(tester);
    expect(glassIn(tester, DetailBarGlass).visibility, 1);
    expect(glassIn(tester, DetailBarGlass).rim, isTrue);
    expect(glassIn(tester, CustomScrollView).visibility, 0);

    scroll.jumpTo(500);
    await tester.pumpAndSettle();
    final bar = glassIn(tester, DetailBarGlass);
    final strip = glassIn(tester, CustomScrollView);
    expect(bar.visibility, 1);
    expect(strip.visibility, 1);
    expect(bar.rim, isFalse, reason: 'the line is at the strip\'s foot');
    expect(strip.rim, isTrue);
    expect(strip.backdrop, same(bar.backdrop), reason: 'no seam between them');
    expect(
      tester.getRect(find.byWidget(strip)).top,
      tester.getRect(find.byWidget(bar)).bottom,
    );

    scroll.jumpTo(100);
    await tester.pumpAndSettle();
    expect(glassIn(tester, DetailBarGlass).rim, isTrue);
    expect(glassIn(tester, CustomScrollView).visibility, 0);
  });

  testWidgets('a tab reached with a key shows it', (tester) async {
    await pump(tester);
    final overlay = tester.widget<TabBar>(find.byType(TabBar)).overlayColor!;
    expect(overlay.resolve({WidgetState.focused})!.a, greaterThan(0.2));
    expect(overlay.resolve({WidgetState.pressed})!.a, 0);
    expect(overlay.resolve({WidgetState.hovered})!.a, 0);
  });

  testWidgets('a tap beside the tabs does not reach the page under them', (
    tester,
  ) async {
    await pump(tester);
    scroll.jumpTo(500);
    await tester.pumpAndSettle();
    final strip = tester.getRect(find.byType(AppTabBar));
    await tester.tapAt(Offset(strip.right - 10, strip.center.dy));
    expect(opened, 0);
    await tester.tapAt(Offset(strip.right - 10, strip.bottom + 40));
    expect(opened, 1);
  });
}
