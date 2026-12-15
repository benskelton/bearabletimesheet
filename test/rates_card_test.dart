import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:intl/intl.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

class _RatesRepo extends MemoryRepo {
  _RatesRepo({required super.db, required this.stream});
  final Stream<Map<String, MemberRates>> stream;
  @override
  Stream<Map<String, MemberRates>> memberRates() => stream;
}

void main() {
  tzdata.initializeTimeZones();

  late RecordingApi recording;
  setUp(() {
    recording = RecordingApi();
    FunctionsApi.instance = recording.api;
  });
  tearDown(
    () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
  );

  Future<void> pumpAdmin(
    WidgetTester tester,
    FakeFirebaseFirestore db, {
    MemoryRepo? repo,
    Stream<TenantMember?>? memberStream,
  }) async {
    ensureWideSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          repo: repo ?? MemoryRepo(db: db),
          memberStream: memberStream,
        ),
        child: const MaterialApp(home: Scaffold(body: AdminScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  String field(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

  Finder save() => find.byKey(const ValueKey('rates-save-u1'));
  bool saveEnabled(WidgetTester tester) =>
      tester.widget<OutlinedButton>(save()).onPressed != null;

  testWidgets('history: list newest first, edit and remove rows, gap shown', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await db.doc('tenants/t1/memberRates/u1').set({
      'history': [
        {'from': '2026-06-01', 'billingRateCents': 8000, 'payRateCents': 3000},
        {'from': '2026-11-01', 'billingRateCents': 9000},
      ],
    });
    await pumpAdmin(tester, db);
    expect(find.text(Copy.earlierRates), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rates-history-u1')));
    await tester.pump();
    expect(find.textContaining('1 Nov 2026 onwards'), findsOneWidget);
    expect(find.textContaining('1 Jun 2026 to 31 Oct 2026'), findsOneWidget);
    expect(find.text('Before 1 Jun 2026 · ${Copy.noRates}'), findsOneWidget);
    final newest = tester.getTopLeft(find.textContaining('onwards')).dy;
    expect(
      newest,
      lessThan(tester.getTopLeft(find.textContaining('to 31 Oct')).dy),
    );

    await tester.tap(find.byKey(const ValueKey('rate-row-u1-2026-06-01-edit')));
    await tester.pump();
    expect(field(tester, 'rate-row-u1-2026-06-01-billing'), '80');
    await tester.enterText(
      find.byKey(const ValueKey('rate-row-u1-2026-06-01-pay')),
      '31.5',
    );
    await tester.tap(find.byKey(const ValueKey('rate-row-u1-2026-06-01-save')));
    await tester.pump();
    await tester.pump();
    final edited = recording.calls['set_member_rates']!.last!;
    expect(edited['from'], '2026-06-01');
    expect(edited['billingRate'], 80);
    expect(edited['payRate'], 31.5);

    await tester.tap(
      find.byKey(const ValueKey('rate-row-u1-2026-11-01-delete')),
    );
    await tester.pump();
    await tester.pump();
    final removed = recording.calls['set_member_rates']!.last!;
    expect(removed['from'], '2026-11-01');
    expect(removed['delete'], isTrue);
    expect(find.text(Copy.rateDeleted), findsOneWidget);
  });

  testWidgets('From defaults to today; a backdated save says so', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await pumpAdmin(tester, db);
    final today = calendarToday(testMember().timezone);
    await tester.enterText(
      find.byKey(const ValueKey('rates-u1-billing')),
      '70',
    );
    await tester.tap(save());
    await tester.pump();
    await tester.pump();
    expect(
      recording.calls['set_member_rates']!.last!['from'],
      formatYmd(today),
    );
    expect(find.text(Copy.ratesSaved), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));

    if (today.day == 1) return; // No earlier day this month to pick.
    await tester.tap(find.byKey(const ValueKey('rates-u1-from')));
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('1'),
      ),
    );
    await tester.pump();
    await tester.tap(save());
    await tester.pump();
    await tester.pump();
    final from = DateTime(today.year, today.month, 1);
    expect(recording.calls['set_member_rates']!.last!['from'], formatYmd(from));
    expect(
      find.text(Copy.rateSavedBackdated(DateFormat('d MMM').format(from))),
      findsOneWidget,
    );
  });

  testWidgets('a stream update never clobbers an edit in progress', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final rates = StreamController<Map<String, MemberRates>>();
    addTearDown(rates.close);
    MemberRates one(int cents) => MemberRates([
      RateEntry(from: kEarliestRateDate, billingRateCents: cents),
    ]);
    await pumpAdmin(
      tester,
      db,
      repo: _RatesRepo(db: db, stream: rates.stream),
    );
    rates.add({'u1': one(5000)});
    await tester.pump();
    expect(field(tester, 'rates-u1-billing'), '50');
    // Untouched: a real change reseeds.
    rates.add({'u1': one(5500)});
    await tester.pump();
    expect(field(tester, 'rates-u1-billing'), '55');
    await tester.enterText(
      find.byKey(const ValueKey('rates-u1-billing')),
      '61',
    );
    // An identical snapshot, then a different one: the edit stays.
    rates.add({'u1': one(5500)});
    await tester.pump();
    rates.add({'u1': one(5800)});
    await tester.pump();
    expect(field(tester, 'rates-u1-billing'), '61');
  });

  testWidgets('Save waits for the rates, and a failed read says so', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final rates = StreamController<Map<String, MemberRates>>();
    addTearDown(rates.close);
    await pumpAdmin(
      tester,
      db,
      repo: _RatesRepo(db: db, stream: rates.stream),
    );
    expect(find.byKey(const ValueKey('rates-loading-u1')), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
    rates.addError(Exception('permission-denied'));
    await tester.pump();
    expect(find.text(Copy.ratesReadFailed), findsWidgets);
    expect(saveEnabled(tester), isFalse);
    expect(recording.calls['set_member_rates'], isNull);
  });

  testWidgets('today follows a change to the admin\'s time zone', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final member = StreamController<TenantMember?>.broadcast();
    addTearDown(member.close);
    // A day apart at every moment: UTC+14 and UTC-11.
    const ahead = 'Pacific/Kiritimati';
    const behind = 'Pacific/Pago_Pago';
    String shown() => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('rates-u1-from')),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .firstWhere((d) => d != Copy.rateFrom)!;
    String day(String zone) =>
        DateFormat('d MMM y').format(calendarToday(zone));
    await pumpAdmin(tester, db, memberStream: member.stream);
    member.add(testMember(timezone: ahead));
    await tester.pump();
    await tester.pump();
    expect(shown(), day(ahead));
    member.add(testMember(timezone: behind));
    await tester.pump();
    await tester.pump();
    expect(shown(), day(behind));
    await tester.enterText(
      find.byKey(const ValueKey('rates-u1-billing')),
      '70',
    );
    await tester.tap(save());
    await tester.pump();
    await tester.pump();
    expect(
      recording.calls['set_member_rates']!.last!['from'],
      formatYmd(calendarToday(behind)),
    );
  });

  testWidgets('reports say the rates read failed and keep money columns', (
    tester,
  ) async {
    final db = await seedWorkspace(includeTodayEntry: true);
    final repo = _RatesRepo(
      db: db,
      stream: Stream.error(Exception('permission-denied')),
    );
    repo.tenantRange.add(testEntry(minutes: 90));
    await pumpAdmin(tester, db, repo: repo);
    await tester.tap(find.text('Reports'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('report-rates-error')), findsOneWidget);
    expect(find.text(Copy.reportBilling), findsOneWidget);
    expect(find.text(Copy.reportPay), findsOneWidget);
    // Above the report body, below its header.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('report-rates-error'))).dy,
      lessThan(tester.getTopLeft(find.text(Copy.reportBilling)).dy),
    );
  });
}
