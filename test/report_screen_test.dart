import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/app_state.dart';
import 'package:jumeoni/data/repo.dart';
import 'package:jumeoni/ui/extras_screens.dart';

class _ReportRepo implements Repo {
  final summaries = <DateTime, Future<MonthSummary> Function()>{};
  final summaryCalls = <DateTime>[];

  @override
  Future<MonthSummary> summary(DateTime month) {
    final date = DateTime(month.year, month.month);
    summaryCalls.add(date);
    return summaries[date]?.call() ?? Future.value(_summary(0));
  }

  @override
  Future<List<TxRow>> monthTx(DateTime month) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MonthSummary _summary(int expense) => MonthSummary(expense, 0, {}, 0);

Future<void> _open(
  WidgetTester tester,
  _ReportRepo repo,
  DateTime month,
) async {
  final state = AppState(repo)..month = month;
  addTearDown(state.dispose);
  await tester.pumpWidget(MaterialApp(home: ReportScreen(state)));
}

void main() {
  final oct = DateTime(2027, 10);
  final nov = DateTime(2027, 11);
  final dec = DateTime(2027, 12);
  final next = find.byIcon(Icons.chevron_right_rounded);

  testWidgets(
    'waiting for a new month never relabels the last month’s amount',
    (tester) async {
      final pending = Completer<MonthSummary>();
      final repo = _ReportRepo()
        ..summaries[oct] = (() async => _summary(1000))
        ..summaries[nov] = (() => pending.future);

      await _open(tester, repo, oct);
      await tester.pumpAndSettle();
      expect(find.text('1,000원'), findsOneWidget);

      await tester.tap(next);
      await tester.pump();
      expect(find.text('2027년 11월'), findsOneWidget);
      expect(find.text('1,000원'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      pending.complete(_summary(900));
      await tester.pumpAndSettle();
      expect(find.text('900원'), findsOneWidget);
      expect(find.text('지난달보다 100원 덜 썼어요'), findsOneWidget);
    },
  );

  testWidgets('read failure displays retry, which keeps the selected month', (
    tester,
  ) async {
    var tries = 0;
    final repo = _ReportRepo()
      ..summaries[nov] = (() async {
        if (++tries == 1) throw StateError('synthetic read failure');
        return _summary(3200);
      });

    await _open(tester, repo, nov);
    await tester.pump();
    await tester.pump();
    expect(find.text('월말 결산을 불러오지 못했어요.'), findsOneWidget);
    expect(find.text('2027년 11월'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('2027년 11월'), findsOneWidget);
    expect(find.text('3,200원'), findsOneWidget);
    expect(repo.summaryCalls.where((date) => date == nov), hasLength(2));
  });

  testWidgets(
    'navigation remains available before data and drops a late month',
    (tester) async {
      final pending = Completer<MonthSummary>();
      final repo = _ReportRepo()
        ..summaries[oct] = (() async => _summary(1000))
        ..summaries[nov] = (() => pending.future)
        ..summaries[dec] = (() async => _summary(5000));

      await _open(tester, repo, nov);
      expect(next, findsOneWidget);
      await tester.tap(next);
      await tester.pump();
      expect(find.text('2027년 12월'), findsOneWidget);

      // The December total can only complete after its November comparison.
      pending.complete(_summary(900));
      await tester.pumpAndSettle();
      expect(find.text('2027년 12월'), findsOneWidget);
      expect(find.text('5,000원'), findsOneWidget);
      expect(find.text('900원'), findsNothing);
    },
  );
}
