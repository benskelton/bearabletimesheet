import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/main.dart' as app;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 45),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

Future<void> signOutViaMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip(Copy.profileHint));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text(Copy.signOut));
}

Future<void> googleSignIn(WidgetTester tester, String email) async {
  await pumpUntil(tester, find.byKey(const ValueKey('google-email')));
  await tester.enterText(find.byKey(const ValueKey('google-email')), email);
  await tester.tap(find.byKey(const ValueKey('sign-in-google')));
  await tester.pump(const Duration(seconds: 2));
}

Future<void> fillEntry(
  WidgetTester tester, {
  required String project,
  required String category,
  required String description,
  required String duration,
}) async {
  await pumpUntil(tester, find.byKey(const ValueKey('project')));
  await pumpUntil(tester, find.text(project));
  await tester.tap(find.byKey(const ValueKey('project')));
  await tester.enterText(find.byKey(const ValueKey('project')), project);
  await tester.testTextInput.receiveAction(TextInputAction.next);
  await tester.pump(const Duration(seconds: 1));
  await tester.enterText(find.byKey(const ValueKey('category')), category);
  await tester.testTextInput.receiveAction(TextInputAction.next);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.enterText(
    find.byKey(const ValueKey('description')),
    description,
  );
  await tester.enterText(find.byKey(const ValueKey('duration')), duration);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.byKey(const ValueKey('save-entry')));
  await pumpUntil(tester, find.byKey(ValueKey('entry-$description')));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  app.enableAppSemantics = false;

  testWidgets('Google sign-in, workspace, invite, assign, log, reload', (
    tester,
  ) async {
    unawaited(app.main());
    await tester.pump(const Duration(seconds: 2));

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final ownerEmail = 'owner.e2e.$stamp@example.com';
    final workerEmail = 'worker.e2e.$stamp@example.com';
    const description = 'Shipped the bakery ledger';

    debugPrint('step: google sign-in owner');
    await googleSignIn(tester, ownerEmail);
    await pumpUntil(tester, find.byKey(const ValueKey('workspace-name')));
    expect(find.text(Copy.createWorkspace), findsOneWidget);

    debugPrint('step: create workspace');
    await tester.enterText(
      find.byKey(const ValueKey('workspace-name')),
      'Paper Bakery',
    );
    await tester.tap(find.byKey(const ValueKey('workspace-currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(currencyLabel(currencyFor('USD')!)).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-workspace')));
    await pumpUntil(tester, find.text(Copy.adminTab));
    await pumpUntil(tester, find.byKey(const ValueKey('save-entry')));
    expect(find.text(Copy.usualDay), findsOneWidget);
    expect(find.text(Copy.copyLastDay), findsOneWidget);

    debugPrint('step: add project and category');
    await tester.tap(find.text(Copy.adminTab));
    await pumpUntil(tester, find.text('Projects'));
    await tester.tap(find.text('Projects'));
    await pumpUntil(tester, find.byKey(const ValueKey('project-name')));
    await tester.enterText(find.byKey(const ValueKey('project-name')), 'Core');
    await tester.tap(find.text('Add project'));
    await pumpUntil(tester, find.byKey(const ValueKey('project-row-Core')));
    await tester.enterText(
      find.byKey(const ValueKey('category-name')),
      'Build',
    );
    await tester.tap(find.byTooltip(Copy.addCategory));
    await tester.pump(const Duration(seconds: 1));

    debugPrint('step: invite worker');
    await tester.tap(find.text('People'));
    await pumpUntil(tester, find.byKey(const ValueKey('invite-email')));
    await pumpUntil(tester, find.byKey(const ValueKey('invite-project-Core')));
    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      workerEmail,
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await pumpUntil(
      tester,
      find.byKey(const ValueKey('affiliate-courtesy-continue')),
    );
    await tester.tap(find.byKey(const ValueKey('affiliate-courtesy-continue')));
    await tester.pump(const Duration(seconds: 2));

    debugPrint('step: owner logs 1:30');
    await tester.tap(find.text(Copy.timesheetTab));
    await pumpUntil(tester, find.byKey(const ValueKey('description')));
    await fillEntry(
      tester,
      project: 'Core',
      category: 'Build',
      description: description,
      duration: '1:30',
    );
    expect(find.textContaining('1:30'), findsWidgets);

    debugPrint('step: owner reload');
    await signOutViaMenu(tester);
    await pumpUntil(tester, find.byKey(const ValueKey('google-email')));
    await googleSignIn(tester, ownerEmail);
    await pumpUntil(tester, find.byKey(const ValueKey('entry-$description')));

    debugPrint('step: worker isolation');
    await signOutViaMenu(tester);
    await pumpUntil(tester, find.byKey(const ValueKey('google-email')));
    await googleSignIn(tester, workerEmail);
    await pumpUntil(tester, find.byKey(const ValueKey('description')));
    expect(find.text(Copy.timesheetTab), findsNothing);
    expect(find.byKey(const ValueKey('entry-$description')), findsNothing);
    expect(find.text(Copy.adminTab), findsNothing);

    debugPrint('step: worker logs 1.5');
    const workerDesc = 'Iced the morning buns';
    await pumpUntil(tester, find.byKey(const ValueKey('description')));
    await fillEntry(
      tester,
      project: 'Core',
      category: 'Build',
      description: workerDesc,
      duration: '1.5',
    );

    debugPrint('step: worker reload');
    await signOutViaMenu(tester);
    await pumpUntil(tester, find.byKey(const ValueKey('google-email')));
    await googleSignIn(tester, workerEmail);
    await pumpUntil(tester, find.byKey(const ValueKey('entry-$workerDesc')));
    expect(find.byKey(const ValueKey('entry-$description')), findsNothing);

    await FirebaseAuth.instance.signOut();
    await tester.pump(const Duration(seconds: 1));
  });
}
