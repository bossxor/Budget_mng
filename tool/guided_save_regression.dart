// Run with Dart alone: dart tool/guided_save_regression.dart
import 'dart:async';

import '../lib/ui/guided_save_attempt.dart';

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

Future<void> main() async {
  final submission = GuidedSaveAttempt();
  final releaseWrite = Completer<void>();
  final releaseRefresh = Completer<void>();
  final refreshStarted = Completer<void>();
  int writes = 0;
  int committed = 0;
  Future<void> write() async {
    writes++;
    await releaseWrite.future;
    committed++;
  }

  Future<void> refresh() async {
    refreshStarted.complete();
    await releaseRefresh.future;
  }

  Future<GuidedSaveOutcome> submit() =>
      submission.run(write: write, refresh: refresh);

  final first = submit();
  check(
    submission.locked,
    'the first invocation must lock before awaiting I/O',
  );
  check(
    await submit() == GuidedSaveOutcome.ignored,
    'activation during DB wait',
  );
  check(writes == 1 && committed == 0, 'only one write can be queued');

  releaseWrite.complete();
  await refreshStarted.future;
  check(committed == 1, 'the refresh runs only after commit');
  check(
    await submit() == GuidedSaveOutcome.ignored,
    'activation during refresh wait',
  );

  releaseRefresh.completeError(StateError('synthetic refresh failure'));
  check(
    await first == GuidedSaveOutcome.savedWithoutRefresh,
    'commit survives refresh error',
  );
  check(
    await submit() == GuidedSaveOutcome.ignored,
    'stale activation after committed write',
  );
  check(writes == 1 && committed == 1, 'at most one committed transaction');

  final retry = GuidedSaveAttempt();
  var retryRefreshes = 0;
  Future<void> countRefresh() async {
    retryRefreshes++;
  }

  check(
    await retry.run(
          write: () async => throw StateError('synthetic transaction rollback'),
          refresh: countRefresh,
        ) ==
        GuidedSaveOutcome.writeFailed,
    'write failures are distinct',
  );
  check(
    !retry.locked && retryRefreshes == 0,
    'only a failed write unlocks and never refreshes',
  );
  check(
    await retry.run(write: () async {}, refresh: countRefresh) ==
        GuidedSaveOutcome.saved,
    'retry after rollback is allowed',
  );
  check(retryRefreshes == 1 && retry.locked, 'successful retry refreshes once');
  print('Guided save: delayed DB, refresh error, and rollback retry passed.');
}
