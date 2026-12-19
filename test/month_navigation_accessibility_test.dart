import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/app_state.dart';
import 'package:jumeoni/data/repo.dart';
import 'package:jumeoni/ui/screens.dart';

class _PersonaRepo implements Repo {
  final edits = <int?>[];

  @override
  Future<void> updateTx(
    String id, {
    String? title,
    int? amount,
    DateTime? at,
    String? note,
  }) async {
    expect(id, 'synthetic-transaction');
    edits.add(amount);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PersonaState extends AppState {
  _PersonaState(super.repo);

  @override
  Future<void> refresh() async {}

  @override
  Future<void> shiftMonth(int delta) async {
    month = DateTime(month.year, month.month + delta);
    notifyListeners();
  }
}

void _narrow(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  for (final history in [false, true]) {
    testWidgets(
      '${history ? "History" : "Home"} month arrows name their direction at 320px and 200% text',
      (tester) async {
        _narrow(tester);
        final state = _PersonaState(_PersonaRepo())
          ..month = DateTime(2026, 12)
          ..lastBackupAt = DateTime.now();
        addTearDown(state.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: AnimatedBuilder(
              animation: state,
              builder: (_, _) => history
                  ? HistoryScreen(state)
                  : Scaffold(body: HomeScreen(state, goHistory: () {})),
            ),
          ),
        );
        final prev = find.widgetWithIcon(
          IconButton,
          Icons.chevron_left_rounded,
        );
        final next = find.widgetWithIcon(
          IconButton,
          Icons.chevron_right_rounded,
        );
        final previous = tester.getSemantics(prev).getSemanticsData();
        final following = tester.getSemantics(next).getSemanticsData();

        expect([previous.label, following.label], ['이전 달', '다음 달']);
        expect(previous.hasAction(SemanticsAction.tap), isTrue);
        expect(following.hasAction(SemanticsAction.tap), isTrue);
        expect(find.byTooltip('이전 달'), findsOneWidget);
        expect(find.byTooltip('다음 달'), findsOneWidget);
        expect(find.text('2026년 12월'), findsOneWidget);

        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(find.text('2027년 1월'), findsOneWidget);

        await tester.tap(prev);
        await tester.pumpAndSettle();
        expect(find.text('2026년 12월'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'edit save remains visible above an active keyboard on a narrow screen',
    (tester) async {
      _narrow(tester);
      final repo = _PersonaRepo();
      final state = _PersonaState(repo);
      addTearDown(state.dispose);
      final row = TxRow(
        'synthetic-transaction',
        'expense',
        1000,
        '테스트 내역',
        '식비',
        DateTime(2026, 12, 11),
        null,
        'ok',
        null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showTxForm(context, state, row),
                child: const Text('거래 수정 열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('거래 수정 열기'));
      await tester.pumpAndSettle();

      final amount = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.labelText == '금액',
      );
      await tester.enterText(amount, '2345');
      expect(tester.testTextInput.isVisible, isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      expect(tester.getCenter(amount).dy, lessThan(370));

      final save = find.widgetWithText(FilledButton, '저장');
      for (var i = 0; i < 4 && tester.getBottomRight(save).dy > 370; i++) {
        await tester.dragFrom(const Offset(175, 320), const Offset(0, -165));
        await tester.pumpAndSettle();
      }
      expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(370));
      await tester.tap(save);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(repo.edits, [2345]);
      expect(amount, findsNothing);
      expect(find.text('거래 수정 열기'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
