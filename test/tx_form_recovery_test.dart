import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/app_state.dart';
import 'package:jumeoni/data/repo.dart';
import 'package:jumeoni/ui/screens.dart';

class _EditRepo implements Repo {
  final attempted = <int?>[];
  Future<void> Function()? write;

  @override
  Future<void> updateTx(
    String id, {
    String? title,
    int? amount,
    DateTime? at,
    String? note,
  }) async {
    expect(id, 'synthetic-transaction');
    attempted.add(amount);
    await write?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EditState extends AppState {
  _EditState(super.repo);
  int refreshCalls = 0;
  bool failRefresh = false;

  @override
  Future<void> refresh() async {
    refreshCalls++;
    if (failRefresh) throw StateError('synthetic refresh failure');
  }
}

final _row = TxRow(
  'synthetic-transaction',
  'expense',
  1000,
  '테스트 내역',
  '식비',
  DateTime(2027, 4, 11, 11),
  null,
  'ok',
  null,
);

Finder get _amount => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == '금액',
);

Future<void> _open(WidgetTester tester, _EditState state) async {
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTxForm(context, state, _row),
            child: const Text('홈에서 거래 수정'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('홈에서 거래 수정'));
  await tester.pumpAndSettle();
  await tester.enterText(_amount, '2345');
}

void main() {
  testWidgets(
    'changing amount and explicitly canceling returns without a write',
    (tester) async {
      final repo = _EditRepo();
      final state = _EditState(repo);
      await _open(tester, state);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();

      expect(_amount, findsNothing);
      expect(find.text('홈에서 거래 수정'), findsOneWidget);
      expect(repo.attempted, isEmpty);
      expect(state.refreshCalls, 0);
    },
  );

  testWidgets('back before saving also discards local edits', (tester) async {
    final repo = _EditRepo();
    final state = _EditState(repo);
    await _open(tester, state);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(_amount, findsNothing);
    expect(repo.attempted, isEmpty);
  });

  testWidgets(
    'queued duplicate save and Back during write do not bypass owner',
    (tester) async {
      final blocked = Completer<void>();
      addTearDown(() {
        if (!blocked.isCompleted) blocked.complete();
      });
      final repo = _EditRepo()..write = (() => blocked.future);
      final state = _EditState(repo);
      await _open(tester, state);
      await tester.tap(find.text('저장'));
      await tester.tap(find.text('저장'), warnIfMissed: false);
      await tester.pump();
      expect(repo.attempted, [2345]);
      expect(find.text('저장 중…'), findsOneWidget);
      final cancel = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '취소'),
      );
      expect(cancel.onPressed, isNull);
      await tester.drag(_amount, const Offset(0, 320));
      await tester.pump();
      expect(_amount, findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_amount, findsOneWidget);

      blocked.complete();
      await tester.pumpAndSettle();
      expect(_amount, findsNothing);
      expect(state.refreshCalls, 1);
      expect(repo.attempted, [2345]);
    },
  );

  testWidgets(
    'failed refresh never leaves a committed amount in the save form',
    (tester) async {
      final repo = _EditRepo();
      final state = _EditState(repo)..failRefresh = true;
      await _open(tester, state);
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(repo.attempted, [2345]);
      expect(state.refreshCalls, 1);
      expect(_amount, findsNothing);
      expect(find.text('홈에서 거래 수정'), findsOneWidget);
      expect(
        find.text('수정 내용을 저장했어요. 목록을 새로고침하지 못해 다시 열어 주세요.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a failed write retains the edited amount and allows a retry', (
    tester,
  ) async {
    var writes = 0;
    final repo = _EditRepo()
      ..write = (() async {
        if (++writes == 1) throw StateError('synthetic write failure');
      });
    final state = _EditState(repo);
    await _open(tester, state);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(state.refreshCalls, 0);
    expect(tester.widget<TextField>(_amount).controller?.text, '2345');
    expect(find.text('저장하지 못했어요. 변경 내용을 확인하고 다시 시도해 주세요.'), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(_amount, findsNothing);
    expect(repo.attempted, [2345, 2345]);
    expect(state.refreshCalls, 1);
  });
}
