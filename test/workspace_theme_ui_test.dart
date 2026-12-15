import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:bearabletimesheet/screens/superadmin_screen.dart';
import 'package:bearabletimesheet/widgets/workspace_theme_editor.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

Future<void> _pumpShort(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(Motion.page);
  await tester.pump(Motion.short);
}

void main() {
  testWidgets('admin shell exposes Theme tab', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    ensureWideSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth),
        child: const MaterialApp(home: Scaffold(body: AdminScreen())),
      ),
    );
    await _pumpShort(tester);
    expect(find.text(Copy.peopleTab), findsOneWidget);
    expect(find.text(Copy.themeTab), findsOneWidget);
  });

  testWidgets('platform shell exposes Themes tab', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    ensureWideSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth),
        child: const MaterialApp(home: Scaffold(body: SuperadminScreen())),
      ),
    );
    await _pumpShort(tester);
    expect(find.text(Copy.workspacesTab), findsOneWidget);
    expect(find.text(Copy.themesTab), findsOneWidget);
  });

  testWidgets('theme editor shows ten spectrum swatches and saves preset', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final repo = TenantRepo('t1', db: db);
    ensureWideSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          repo: repo,
        ),
        child: MaterialApp(
          home: Scaffold(
            body: WorkspaceThemeEditor(
              tenantId: 't1',
              repo: repo,
              initial: const WorkspaceBranding(
                themePresetId: WorkspaceThemes.defaultId,
              ),
            ),
          ),
        ),
      ),
    );
    await _pumpShort(tester);
    expect(find.text(Copy.themePresets), findsOneWidget);
    expect(find.text(Copy.themeIcon), findsOneWidget);
    for (final preset in WorkspaceThemes.presets) {
      expect(find.bySemanticsLabel(preset.label), findsOneWidget);
    }
    await tester.tap(find.bySemanticsLabel('Amber'));
    await _pumpShort(tester);
    final snap = await db.collection('tenants').doc('t1').get();
    expect(snap.data()?['themePresetId'], 'amber');
    expect(find.text(Copy.themeSaved), findsOneWidget);
  });
}
