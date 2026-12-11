import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/variants.dart';

/// Every full-screen edit goes through ToolScaffold, so one guard there covers
/// them all: a stray back asks first, and the back arrow still leaves.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<GlobalKey<NavigatorState>> open(WidgetTester tester, {required bool dirty}) async {
    final GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
    final VTheme t = themeFor(Variant.darkPro);
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: Scaffold(
        body: Builder(
          builder: (BuildContext c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
              builder: (_) => ToolScaffold(
                theme: t,
                title: 'Cutout',
                dirty: dirty,
                what: 'This cutout will be lost.',
                children: const <Widget>[SizedBox(height: 40, child: Text('body'))],
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    return nav;
  }

  testWidgets('a dirty tool screen asks before a back takes the edit', (WidgetTester tester) async {
    final GlobalKey<NavigatorState> nav = await open(tester, dirty: true);
    nav.currentState!.maybePop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Leave without saving?'), findsOneWidget);
    expect(find.text('This cutout will be lost.'), findsOneWidget,
        reason: 'the dialog must name what goes');

    await tester.tap(find.text('Keep editing'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ToolScaffold), findsOneWidget, reason: 'keeping the edit keeps the screen');

    // the top-left arrow goes through the same gate, and Discard really leaves
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Leave without saving?'), findsOneWidget,
        reason: 'the back arrow asks too');
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(ToolScaffold), findsNothing, reason: 'Discard closes the screen');
  });

  testWidgets('a clean tool screen leaves at once, with no dialog', (WidgetTester tester) async {
    final GlobalKey<NavigatorState> nav = await open(tester, dirty: false);
    nav.currentState!.maybePop();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Leave without saving?'), findsNothing);
    expect(find.byType(ToolScaffold), findsNothing, reason: 'nothing to lose, nothing to ask');
  });
}
