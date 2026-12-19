enum GuidedSaveOutcome { saved, savedWithoutRefresh, writeFailed, ignored }

/// One save per form. Only a failed write unlocks the form for another attempt.
class GuidedSaveAttempt {
  bool _locked = false;
  bool get locked => _locked;

  Future<GuidedSaveOutcome> run({
    required Future<void> Function() write,
    required Future<void> Function() refresh,
  }) async {
    if (_locked) return GuidedSaveOutcome.ignored;
    _locked = true;
    try {
      await write();
    } catch (_) {
      _locked = false;
      return GuidedSaveOutcome.writeFailed;
    }
    try {
      await refresh();
      return GuidedSaveOutcome.saved;
    } catch (_) {
      return GuidedSaveOutcome.savedWithoutRefresh;
    }
  }
}
