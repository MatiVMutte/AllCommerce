import 'package:all_commerce/core/widgets/page_center.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _page({int items = 60}) => MaterialApp(
  home: Scaffold(
    body: PageCenter(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: ListView(
          children: <Widget>[
            for (int i = 0; i < items; i++)
              SizedBox(height: 50, child: Text('item $i')),
          ],
        ),
      ),
    ),
  ),
);

void main() {
  final Finder thumb = find.byKey(PageCenter.thumbKey);

  testWidgets(
    'desktop: scrollbar sits on the page edge, not next to the content',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_page());
      await tester.pumpAndSettle();

      expect(find.byType(Scrollbar), findsNothing);
      expect(thumb, findsOneWidget);
      expect(tester.getRect(thumb).right, greaterThan(1190));
      // Content stays centered and constrained.
      expect(tester.getSize(find.byType(ListView)).width, 400);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'desktop: thumb follows the scroll and the wheel works on the gutters',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_page());
      await tester.pumpAndSettle();
      final double topBefore = tester.getRect(thumb).top;

      // Pointer far left of the 400px column.
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(const Offset(40, 300));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
      await tester.pumpAndSettle();

      expect(find.text('item 0'), findsNothing);
      expect(tester.getRect(thumb).top, greaterThan(topBefore));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('desktop: no thumb when the content fits', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_page(items: 3));
    await tester.pumpAndSettle();

    expect(thumb, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('mobile: no custom scrollbar', (WidgetTester tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    expect(thumb, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
