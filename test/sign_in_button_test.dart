import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  testWidgets('sign-in follows the Google Light button with the official G', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        child: MaterialApp(theme: paperTheme(), home: const SignInScreen()),
      ),
    );
    await tester.pump();
    final button = find.byKey(const ValueKey('sign-in-google'));
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    final style = tester.widget<OutlinedButton>(button).style!;
    expect(style.backgroundColor!.resolve({}), Colors.white);
    expect(style.foregroundColor!.resolve({}), kGoogleLabel);
    expect(style.side!.resolve({})!.color, kGoogleStroke);
    expect(style.side!.resolve({})!.width, 1);
    expect(style.side!.resolve({WidgetState.focused})!.width, 2);
    expect(style.overlayColor!.resolve({WidgetState.hovered}), isNotNull);
    expect(style.overlayColor!.resolve({WidgetState.pressed}), isNotNull);
    expect(style.shape!.resolve({}), isA<RoundedRectangleBorder>());

    // Official G: 20px, left of the label, 12px in, 10px gap.
    final g = find.byKey(const ValueKey('google-g'));
    final image = tester.widget<Image>(g);
    expect((image.image as AssetImage).assetName, 'assets/brand/google_g.png');
    expect(image.color, isNull);
    expect(tester.getSize(g), const Size(20, 20));
    final label = find.descendant(of: button, matching: find.text(Copy.signIn));
    expect(tester.getTopLeft(g).dx, lessThan(tester.getTopLeft(label).dx));
    expect(
      tester.getTopLeft(label).dx - tester.getTopRight(g).dx,
      closeTo(10, 0.01),
    );

    // Screen readers hear the label, not an image.
    expect(Copy.signIn, contains('Google'));
    expect(find.bySemanticsLabel(Copy.signIn), findsOneWidget);
    handle.dispose();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  });

  testWidgets('sign-in screen settles: no animation keeps redrawing', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        child: MaterialApp(theme: paperTheme(), home: const SignInScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
