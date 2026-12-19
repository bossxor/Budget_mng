import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/app_state.dart';
import 'package:jumeoni/data/repo.dart';
import 'package:jumeoni/ui/screens.dart';

class _NoWriteRepo implements Repo {
  int deletes = 0;

  @override
  Future<void> delete(String id) async {
    deletes++;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets(
    'long paired transaction can be read and canceled at 320dp 200%',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _NoWriteRepo();
      final state = AppState(repo);
      addTearDown(state.dispose);
      final name = List.filled(18, '합성 거래 메모').join(' ');
      final tx = TxRow(
        'synthetic-only',
        'expense',
        1000,
        name,
        '식비',
        DateTime(2027, 4, 11),
        null,
        'ok',
        null,
      )..pairId = 'synthetic-pair';
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showEditSheet(
                  context,
                  state,
                  tx,
                  showRecommendation: false,
                ),
                child: const Text('합성 거래 열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('합성 거래 열기'));
      await tester.pumpAndSettle();
      final open = find.widgetWithText(OutlinedButton, '삭제');
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'confirmation must not overflow',
      );
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      final warning = find.descendant(
        of: dialog,
        matching: find.text('연결된 거래도 함께 삭제돼요.'),
      );
      await tester.ensureVisible(warning);
      expect(warning, findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '취소'));
      await tester.pumpAndSettle();
      expect(repo.deletes, 0);
    },
  );
}
