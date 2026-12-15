import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  test('small layout when either side is under 520', () {
    expect(smallLayout(const Size(375, 812)), isTrue);
    expect(smallLayout(const Size(812, 375)), isTrue);
    expect(smallLayout(const Size(1400, 400)), isTrue);
    expect(smallLayout(const Size(1100, 800)), isFalse);
    expect(smallLayout(const Size(768, 1024)), isFalse);
    expect(smallLayout(const Size(520, 900)), isFalse);
    expect(smallLayout(const Size(519, 900)), isTrue);
  });

  test('phone theme caps reading text at 12 and leaves the desktop scale', () {
    final phone = phoneTheme(paperTheme());
    expect(phone.textTheme.headlineMedium?.fontSize, kPhoneFontMax);
    expect(phone.textTheme.displayLarge?.fontSize, kPhoneFontMax);
    expect(phone.textTheme.titleLarge?.fontSize, kPhoneFontMax);
    expect(phone.textTheme.bodyLarge?.fontSize, kPhoneFontMax);
    expect(phone.textTheme.bodySmall?.fontSize, kPhoneFontMax);
    expect(phone.appBarTheme.titleTextStyle?.fontSize, kPhoneFontMax);
    expect(paperTheme().textTheme.headlineMedium?.fontSize, 28);
    expect(paperTheme().textTheme.displayLarge?.fontSize, 56);
  });

  testWidgets('sign-in title is 12pt on an iPhone X and 28pt on a desktop', (
    tester,
  ) async {
    Future<void> pump(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          child: MaterialApp(
            theme: paperTheme(),
            builder: bearableBuilder,
            home: const SignInScreen(),
          ),
        ),
      );
      await tester.pump();
    }

    await pump(const Size(375, 812));
    expect(
      tester.widget<Text>(find.text(Copy.login)).style?.fontSize,
      kPhoneFontMax,
    );

    await pump(const Size(812, 375));
    expect(
      tester.widget<Text>(find.text(Copy.login)).style?.fontSize,
      kPhoneFontMax,
    );

    await pump(const Size(1100, 800));
    expect(tester.widget<Text>(find.text(Copy.login)).style?.fontSize, 28);
    addTearDown(tester.view.resetPhysicalSize);
  });

  testWidgets('a larger text scaler still enlarges the capped title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        child: MaterialApp(
          theme: paperTheme(),
          builder: bearableBuilder,
          home: const SignInScreen(),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<Text>(find.text(Copy.login)).style?.fontSize,
      kPhoneFontMax,
    );
    final scale = MediaQuery.textScalerOf(tester.element(find.text(Copy.login)))
        .scale(kPhoneFontMax);
    expect(scale, closeTo(kPhoneFontMax * 1.6, 0.01));
    expect(tester.takeException(), isNull);
  });

  test(
    'page side padding is 16 on a narrow phone and 24 on tablet or desktop',
    () {
      expect(pageSidePadding(const Size(375, 812)), 16);
      expect(pageSidePadding(const Size(519, 900)), 16);
      expect(pageSidePadding(const Size(520, 900)), 24);
      expect(pageSidePadding(const Size(768, 1024)), 24);
      expect(pageSidePadding(const Size(1280, 800)), 24);
    },
  );

  test('a wide but short desktop window keeps 24px side padding', () {
    // smallLayout is true here (height under 520) — that is for chrome,
    // not for page insets. The 1280 desktop QA case saw 16 by mistake.
    expect(smallLayout(const Size(1280, 400)), isTrue);
    expect(pageSidePadding(const Size(1280, 400)), 24);
    expect(pageSidePadding(const Size(1400, 400)), 24);
  });

  testWidgets('timesheet body uses 24px sides at 1280px even when short', (
    tester,
  ) async {
    late double side;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1280, 400)),
        child: Builder(
          builder: (context) {
            side = pageSidePadding(MediaQuery.sizeOf(context));
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(smallLayout(const Size(1280, 400)), isTrue);
    expect(side, 24);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(375, 812)),
        child: Builder(
          builder: (context) {
            side = pageSidePadding(MediaQuery.sizeOf(context));
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(side, 16);
  });
}
