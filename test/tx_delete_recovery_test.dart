import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/app_state.dart';
import 'package:jumeoni/data/repo.dart';
import 'package:jumeoni/ui/screens.dart';

class _DeleteRepo implements Repo {
  int writes = 0;
  Completer<void>? deleteGate;
  bool deleteFails = false;

  @override
  Future<void> delete(String id) async {
    expect(id, 'synthetic-delete');
    writes++;
    await deleteGate?.future;
    if (deleteFails) throw StateError('synthetic delete failure');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _State extends AppState {
  _State(super.repo);
  int refreshes = 0;
  bool refreshFails = false;
  @override
  Future<void> refresh() async {
    refreshes++;
    if (refreshFails) throw StateError('synthetic refresh failure');
  }
}

Future<void> _open(WidgetTester tester, _State state) async {
  addTearDown(state.dispose);
  final row = TxRow(
    'synthetic-delete',
    'expense',
    1000,
    '합성 거래',
    '식비',
    DateTime(2027, 4, 11),
    null,
    'ok',
    null,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showEditSheet(context, state, row, showRecommendation: false),
            child: const Text('거래 열기'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('거래 열기'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('삭제'));
  await tester.tap(find.text('삭제'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'closing after refresh failure cannot reopen the stale transaction',
    (tester) async {
      final repo = _DeleteRepo();
      final state = _State(repo)..refreshFails = true;
      await _open(tester, state);
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('닫기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('거래 열기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('이미 삭제된 거래'), findsOneWidget);
      expect(find.text('삭제'), findsNothing);
      expect(repo.writes, 1);
    },
  );

  testWidgets('opening and canceling delete does not write', (tester) async {
    final repo = _DeleteRepo();
    await _open(tester, _State(repo));
    expect(repo.writes, 0);
    expect(find.text('거래를 삭제할까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(repo.writes, 0);
    expect(find.text('합성 거래'), findsOneWidget);
  });

  testWidgets('failed delete stays in context and can safely retry', (
    tester,
  ) async {
    final repo = _DeleteRepo()..deleteFails = true;
    final state = _State(repo);
    await _open(tester, state);
    final confirm = find.widgetWithText(FilledButton, '삭제');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.writes, 1);
    expect(state.refreshes, 0);
    expect(find.text('삭제하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    repo.deleteFails = false;
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.writes, 2);
    expect(state.refreshes, 1);
  });

  testWidgets('one delete; retry after refresh error only refreshes', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repo = _DeleteRepo()..deleteGate = gate;
    final state = _State(repo)..refreshFails = true;
    await _open(tester, state);
    final confirm = find.widgetWithText(FilledButton, '삭제');
    await tester.tap(confirm);
    await tester.tap(confirm, warnIfMissed: false);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(repo.writes, 1);
    expect(find.text('거래를 삭제할까요?'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('삭제했지만'), findsOneWidget);
    state.refreshFails = false;
    await tester.tap(find.text('목록 다시 불러오기'));
    await tester.pumpAndSettle();
    expect(repo.writes, 1);
    expect(state.refreshes, 2);
    expect(find.text('합성 거래'), findsNothing);
  });
}
