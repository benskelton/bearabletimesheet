import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/widgets/deferred_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a deferred-load miss reloads the page once', (tester) async {
    var tried = false;
    var reloads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DeferredScreen(
          splitCode: true,
          load: () async => throw StateError('stale chunk'),
          builder: () => const Text('admin-ok'),
          alreadyTried: () => tried,
          markTried: () => tried = true,
          clearTried: () => tried = false,
          reloadPage: () => reloads++,
        ),
      ),
    );
    await tester.pump();
    expect(reloads, 1);
    expect(tried, isTrue);
    expect(find.text(Copy.deferredFailed), findsNothing);
    expect(find.text('admin-ok'), findsNothing);
  });

  testWidgets('a second deferred-load miss shows the retry button', (
    tester,
  ) async {
    var reloads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DeferredScreen(
          splitCode: true,
          load: () async => throw StateError('still stale'),
          builder: () => const Text('admin-ok'),
          alreadyTried: () => true,
          markTried: () {},
          clearTried: () {},
          reloadPage: () => reloads++,
        ),
      ),
    );
    await tester.pump();
    expect(reloads, 0);
    expect(find.text(Copy.deferredFailed), findsOneWidget);
    expect(find.text('admin-ok'), findsNothing);
  });

  testWidgets('a successful load clears the reload guard', (tester) async {
    var tried = true;
    await tester.pumpWidget(
      MaterialApp(
        home: DeferredScreen(
          splitCode: true,
          load: () async {},
          builder: () => const Text('admin-ok'),
          alreadyTried: () => tried,
          markTried: () => tried = true,
          clearTried: () => tried = false,
          reloadPage: () {},
        ),
      ),
    );
    await tester.pump();
    expect(tried, isFalse);
    expect(find.text('admin-ok'), findsOneWidget);
  });
}
