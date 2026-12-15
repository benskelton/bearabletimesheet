import 'dart:async';

import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Saver extends StatefulWidget {
  const _Saver({required this.action});
  final Future<void> Function() action;
  @override
  State<_Saver> createState() => _SaverState();
}

class _SaverState extends State<_Saver> {
  var busy = false;
  final busyKeys = <String>{};

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextButton(
        onPressed: () => runWhileBusy(
          context,
          busy: busy,
          setBusy: (v) => setState(() => busy = v),
          mounted: () => mounted,
          action: widget.action,
        ),
        child: const Text('one'),
      ),
      TextButton(
        onPressed: () => runWhileBusyKey(
          context,
          busy: busyKeys,
          key: 'k',
          setState: setState,
          mounted: () => mounted,
          action: widget.action,
        ),
        child: const Text('keyed'),
      ),
    ],
  );
}

void main() {
  for (final label in ['one', 'keyed']) {
    testWidgets('leaving mid-save does not touch a disposed screen ($label)', (
      tester,
    ) async {
      final gate = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: _Saver(action: () => gate.future)),
        ),
      );
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      gate.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
