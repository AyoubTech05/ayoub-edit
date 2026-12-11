import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/widgets.dart';

/// A screen shaped like the editor: a pump that renders, and a state that can
/// go away while a render is in flight.
class PumpHost extends StatefulWidget {
  final Duration work;
  const PumpHost({super.key, this.work = const Duration(milliseconds: 40)});
  @override
  State<PumpHost> createState() => PumpHostState();
}

class PumpHostState extends State<PumpHost> {
  int frames = 0;
  int passes = 0;
  late final PreviewPump pump = PreviewPump(_paint);

  Future<void> _paint() async {
    passes++;
    await Future<void>.delayed(widget.work);
    if (!mounted) return;
    setState(() => frames++);
  }

  void kick() => pump.kick();

  @override
  void dispose() {
    pump.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('six swipes at 700 ms, then the screen goes away mid-render',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: PumpHost()));
    final PumpHostState s = tester.state<PumpHostState>(find.byType(PumpHost));
    for (int i = 0; i < 6; i++) {
      s.kick();
      await tester.pump(const Duration(milliseconds: 700));
    }
    s.kick();
    await tester.pump(const Duration(milliseconds: 5));
    // the editor is popped while a pass is still running
    final int passesAtDispose = s.passes;
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.idle();
    expect(tester.takeException(), isNull,
        reason: 'a pass must never setState after dispose');
    expect(s.passes, passesAtDispose,
        reason: 'no pass may start after dispose');
  });

  testWidgets('a 20 swipe burst then dispose', (WidgetTester tester) async {
    await tester.pumpWidget(
        const MaterialApp(home: PumpHost(work: Duration(milliseconds: 8))));
    final PumpHostState s = tester.state<PumpHostState>(find.byType(PumpHost));
    for (int i = 0; i < 20; i++) {
      s.kick();
      await tester.pump(const Duration(milliseconds: 3));
    }
    final int passesAtDispose = s.passes;
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.idle();
    expect(tester.takeException(), isNull,
        reason: 'a burst must not leave work running after dispose');
    expect(s.passes, passesAtDispose,
        reason: 'a burst must not leave work running after dispose');
  });
}
