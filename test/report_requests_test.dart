import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/report_csv.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:bearabletimesheet/screens/superadmin_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  tzdata.initializeTimeZones();

  group('report csv', () {
    test('formula leads and invisible masks are neutralised', () {
      expect(csvCell('=SUM(A1)'), "'=SUM(A1)");
      expect(csvCell('+44 1234'), "'+44 1234");
      expect(csvCell('-1'), "'-1");
      expect(csvCell('@cmd'), "'@cmd");
      expect(csvCell('\t=1'), "'\t=1");
      expect(csvCell('\u200b=1'), "'\u200b=1");
      expect(csvCell('\uff1d1'), "'\uff1d1");
      expect(csvCell('\u3164=1'), "'\u3164=1");
      expect(csvCell('\ufe6b1'), "'\ufe6b1");
      expect(csvCell('\ufe68SUM'), "'\ufe68SUM");
      expect(csvCell('\u208c1'), "'\u208c1");
      expect(csvCell('\u207b1'), "'\u207b1");
    });

    test('plain cells stay plain; commas and quotes are quoted', () {
      expect(csvCell('Core'), 'Core');
      expect(csvCell('(Internal)'), '(Internal)');
      expect(csvCell('#123'), '#123');
      expect(csvCell('2026-10-09'), '2026-10-09');
      expect(csvCell('Émile'), 'Émile');
      expect(csvCell(''), '');
      expect(csvCell(null), '');
      expect(csvCell('Smith, Jones'), '"Smith, Jones"');
      expect(csvCell('the "big" one'), '"the ""big"" one"');
      expect(csvCell('=a,b'), '"\'=a,b"');
    });

    test('hours report writes a header and decimal hours', () {
      expect(
        hoursReportCsv('project', {'Core': 90, 'Ops, misc': 30}),
        'project,hours\nCore,1.50\n"Ops, misc",0.50\n',
      );
      expect(hoursReportCsv('worker', {}), 'worker,hours\n');
    });

    test('short days list active people under their expected hours', () {
      final rows = shortDayRows(
        entries: [
          testEntry(uid: 'u1', workDate: '2026-10-05', minutes: 240),
          testEntry(id: 'e2', uid: 'u2', workDate: '2026-10-05', minutes: 480),
        ],
        members: [
          testMember(uid: 'u1', email: 'ada@paper.test'),
          testMember(uid: 'u2', email: 'bev@paper.test'),
          testMember(uid: 'u3', email: 'gone@paper.test', status: 'inactive'),
        ],
        // Monday and Sunday: Sunday expects nothing by default.
        start: '2026-10-04',
        end: '2026-10-05',
      );
      expect(rows, hasLength(1));
      expect(rows.single.email, 'ada@paper.test');
      expect(rows.single.ymd, '2026-10-05');
      expect(
        shortDaysCsv(rows),
        'worker,date,logged_hours,expected_hours\n'
        'ada@paper.test,2026-10-05,4.00,8.00\n',
      );
    });

    test('report filename names the report and keeps _to_', () {
      expect(
        reportCsvFilename('hours_by_project', '2026-10-01', '2026-10-07'),
        'hours_by_project_2026-10-01_to_2026-10-07.csv',
      );
    });

    test('report request maps from the callable payload', () {
      final r = ReportRequest.fromMap({
        'id': 'r1',
        'tenantId': 't1',
        'tenantName': 'Paper',
        'requesterUid': 'u1',
        'requesterEmail': 'ada@paper.test',
        'description': 'Overtime by week',
        'status': 'IN_PROGRESS',
        'createdAt': '2026-10-01T09:00:00+00:00',
      });
      expect(r.status, 'IN_PROGRESS');
      expect(r.createdAt, DateTime.utc(2026, 10, 1, 9));
      expect(Copy.reportRequestStatusLabel(r.status), 'IN PROGRESS');
      expect(ReportRequest.fromMap({}).status, 'PENDING');
    });
  });

  Future<void> openReports(WidgetTester tester, RecordingApi recording) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace(includeTodayEntry: true);
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final repo = MemoryRepo(db: db);
    repo.tenantRange.add(testEntry(minutes: 60));
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth, repo: repo),
        child: const MaterialApp(home: Scaffold(body: AdminScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text(Copy.reportsTab));
    await tester.pump();
    await tester.pump(Motion.page);
  }

  testWidgets('report emoji are decorative and stay out of CSVs', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openReports(tester, RecordingApi());
    for (final (key, emoji, label) in [
      ('totals', '🧮', Copy.reportTotals),
      ('personProject', '🗂️', Copy.personByProject),
      ('weekly', '📅', Copy.weeklyHours),
      ('expected', '⚖️', Copy.expectedVsActual),
      ('shortDays', '⏳', Copy.shortDays),
    ]) {
      await tester.tap(find.byKey(ValueKey('report-pick-$key')));
      await tester.pump();
      // Chip and title both carry it.
      expect(find.text('$emoji '), findsNWidgets(2), reason: key);
      expect(find.bySemanticsLabel(RegExp(emoji)), findsNothing, reason: key);
      expect(find.bySemanticsLabel(RegExp(label)), findsWidgets, reason: key);
    }
    handle.dispose();
  });

  testWidgets('picker order, Totals first, grouped by person', (tester) async {
    await openReports(tester, RecordingApi());
    final xs = [
      for (final k in [
        'totals',
        'weekly',
        'personProject',
        'expected',
        'shortDays',
      ])
        tester.getTopLeft(find.byKey(ValueKey('report-pick-$k'))),
    ];
    // Reading order, allowing the chips to wrap.
    for (var i = 1; i < xs.length; i++) {
      final a = xs[i - 1], b = xs[i];
      expect(b.dy > a.dy || (b.dy == a.dy && b.dx > a.dx), isTrue);
    }
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('report-pick-totals')))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<SegmentedButton<Object>>(
            find.byKey(const ValueKey('report-totals-by')),
          )
          .selected
          .single
          .toString(),
      endsWith('person'),
    );
  });

  testWidgets('every report has its Download in the same place', (
    tester,
  ) async {
    await openReports(tester, RecordingApi());
    final download = find.byKey(const ValueKey('report-download'));
    final spot = tester.getTopLeft(download);
    for (final r in [
      'totals',
      'personProject',
      'weekly',
      'expected',
      'shortDays',
    ]) {
      await tester.tap(find.byKey(ValueKey('report-pick-$r')));
      await tester.pump();
      expect(download, findsOneWidget, reason: r);
      expect(tester.getTopLeft(download), spot, reason: r);
    }
    await tester.tap(find.byKey(const ValueKey('report-pick-totals')));
    await tester.pump();
    await tester.tap(download);
    await tester.pump();
    expect(find.text(Copy.csvExported), findsOneWidget);
  });

  testWidgets('suggestion box refuses an empty request, then posts one', (
    tester,
  ) async {
    final recording = RecordingApi();
    await openReports(tester, recording);
    await tester.tap(find.byKey(const ValueKey('suggestion-box')));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('suggestion-box-dialog')), findsOneWidget);
    expect(find.text(Copy.suggestionBoxBody), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('suggestion-box-field')),
      '   ',
    );
    await tester.tap(find.byKey(const ValueKey('suggestion-box-submit')));
    await tester.pump();
    expect(find.text(Copy.suggestionBoxRequired), findsOneWidget);
    expect(recording.calls['submit_report_request'], isNull);

    await tester.enterText(
      find.byKey(const ValueKey('suggestion-box-field')),
      'Hours per client per month, one row per person.',
    );
    await tester.tap(find.byKey(const ValueKey('suggestion-box-submit')));
    await tester.pump();
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.pump(Motion.page);
    final sent = recording.calls['submit_report_request']!.single!;
    expect(sent['tenantId'], 't1');
    expect(
      sent['description'],
      'Hours per client per month, one row per person.',
    );
    expect(find.byKey(const ValueKey('suggestion-box-dialog')), findsNothing);
    expect(find.text(Copy.suggestionBoxSent), findsOneWidget);
  });

  testWidgets('platform Report Requests tab lists and sets status', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final statusCalls = <Map<String, dynamic>?>[];
    var status = 'PENDING';
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'list_report_requests') {
          return {
            'requests': [
              {
                'id': 'r1',
                'tenantId': 't1',
                'tenantName': 'Paper',
                'requesterUid': 'u1',
                'requesterEmail': 'ada@paper.test',
                'description': 'Overtime by week',
                'status': status,
                'createdAt': '2026-10-01T09:00:00+00:00',
              },
            ],
          };
        }
        if (name == 'set_report_request_status') {
          statusCalls.add(data);
          status = '${data?['status']}';
          return {'ok': true, 'status': status};
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.tap(find.text(Copy.reportRequestsTab));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text('Overtime by week'), findsOneWidget);
    expect(find.textContaining('ada@paper.test'), findsOneWidget);
    expect(find.text('PENDING'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('report-request-status-r1')));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.tap(find.text('IN PROGRESS').last);
    await tester.pump();
    // The menu's own close animation outlasts Motion.page.
    await tester.pump(const Duration(milliseconds: 500));
    expect(statusCalls.single, {'requestId': 'r1', 'status': 'IN_PROGRESS'});
    expect(find.text(Copy.reportRequestUpdated), findsOneWidget);
    expect(find.text('IN PROGRESS'), findsOneWidget);
  });
}
