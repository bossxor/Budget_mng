import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/ui/guided_save_attempt.dart';

void main() {
  test('저장 성공 후 재호출은 ignored', () async {
    final attempt = GuidedSaveAttempt();
    expect(attempt.locked, isFalse);
    expect(
      await attempt.run(write: () async {}, refresh: () async {}),
      GuidedSaveOutcome.saved,
    );
    expect(attempt.locked, isTrue);
    expect(
      await attempt.run(write: () async {}, refresh: () async {}),
      GuidedSaveOutcome.ignored,
    );
  });

  test('쓰기 실패면 잠금 해제, 새로고침 실패면 저장은 유지', () async {
    final attempt = GuidedSaveAttempt();
    expect(
      await attempt.run(
        write: () async => throw StateError('write'),
        refresh: () async {},
      ),
      GuidedSaveOutcome.writeFailed,
    );
    expect(attempt.locked, isFalse);

    expect(
      await attempt.run(
        write: () async {},
        refresh: () async => throw StateError('refresh'),
      ),
      GuidedSaveOutcome.savedWithoutRefresh,
    );
    expect(attempt.locked, isTrue);
    expect(
      await attempt.run(write: () async {}, refresh: () async {}),
      GuidedSaveOutcome.ignored,
    );
  });
}
