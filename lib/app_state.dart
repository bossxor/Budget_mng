import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/repo.dart';
import 'data/budget_repo.dart';
import 'data/planning_repo.dart';
import 'data/settlement_repo.dart';
import 'lock.dart';

const fontChoices = {
  'pretendard': 'Pretendard',
  'nanumsquare': '나눔스퀘어',
  'noto': 'Noto Sans KR',
  'nanum': '나눔고딕',
  'gowun': '고운돋움',
  'plex': 'IBM Plex Sans KR',
  'serif': 'Noto Serif KR',
};

/// 앱에 넣은 글자체 키 -> pubspec 의 family 이름 (인터넷 없이도 바로 보인다).
const bundledFonts = {'pretendard': 'Pretendard', 'nanumsquare': 'NanumSquare'};

/// 글자체 키 -> Google Fonts 이름 (처음 쓸 때 내려받는다).
const fontGoogleNames = {
  'noto': 'Noto Sans KR',
  'nanum': 'Nanum Gothic',
  'gowun': 'Gowun Dodum',
  'plex': 'IBM Plex Sans KR',
  'serif': 'Noto Serif KR',
};

const categories = [
  '식비', '카페', '편의점', '배달', '교통', '쇼핑', '구독', '의료', '생활', '문화/여가',
  '경조사', '송금', '기타',
];

/// 사용자가 추가한 카테고리. 앱 시작 시 kv에서 읽는다.
final customCategories = <String>[];

List<String> get allCategories =>
    [...categories, ...customCategories.where((c) => !categories.contains(c))];

const _channel = MethodChannel('jumeoni/native');

class AppState extends ChangeNotifier {
  AppState(this.repo);
  final Repo repo;

  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  String font = 'noto';
  double textScale = 1.0;
  List<TxRow> rows = [];
  final _locallyDeletedTxIds = <String>{};

  bool wasLocallyDeleted(String id) => _locallyDeletedTxIds.contains(id);

  void rememberDeletedTx(TxRow transaction) {
    _locallyDeletedTxIds.add(transaction.id);
    if (transaction.pairId case final pair?) _locallyDeletedTxIds.add(pair);
  }
  Map<String, PersonalSuggestion> classificationSuggestions = {};
  int personalLearnedCount = 0;
  MonthSummary summary = MonthSummary(0, 0, {}, 0);
  List<AccountRow> accounts = [];
  bool listenerOn = true;
  int rawTotal = 0;
  String myNames = '';
  /// 초기 설정을 마쳤는지. 이름이 이미 있는 기존 사용자도 마친 것으로 본다.
  bool setupDone = true;
  int receivable = 0; // 아직 못 받은 정산 금액
  List<LinkSuggestion> suggestions = [];
  List<OverdueItem> overdue = [];
  List<BudgetLine> budgetLines = [];
  List<Recurring> recurring = [];
  String requestTemplate = defaultRequestTemplate;
  SavingsSummary savings = SavingsSummary(0, 0);
  List<PlanStatus> plans = [];
  List<GapAlert> gaps = [];
  List<SourceStatus> sources = [];
  DateTime? lastBackupAt;
  int rawKeepDays = 90;
  DateTime? bgLastRun; // 마지막 백그라운드 처리 시각
  int bgTotalSaved = 0; // 백그라운드에서 변환한 거래 수 누계
  String payAccount = '';
  final lock = AppLock();

  Future<void> load() async {
    await repo.recoverClaims();
    await repo.retryRecognizableNotifications();
    await repo.purgeNoise();
    final keep = int.tryParse(await repo.getKv('raw_keep_days') ?? '') ?? 90;
    await repo.purgeRaw(keep);
    font = (await repo.getKv('font')) ?? 'noto';
    textScale = double.tryParse(await repo.getKv('text_scale') ?? '') ?? 1.0;
    myNames = (await repo.getKv('my_names')) ?? '';
    payAccount = (await repo.getKv('pay_account')) ?? '';
    setupDone = (await repo.getKv('setup_done')) == '1' || myNames.trim().isNotEmpty;
    customCategories
      ..clear()
      ..addAll(((await repo.getKv('custom_categories')) ?? '')
          .split(',')
          .where((c) => c.trim().isNotEmpty));
    await _loadLock();
    await refresh();
  }

  // Only the newest refresh may publish, and the displayed month and its data
  // stay paired while a newer calendar selection is waiting for the database.
  DateTime? _requestedMonth;
  int _refreshGeneration = 0;

  /// 쌓인 알림을 거래로 변환하고 화면 데이터를 다시 읽는다.
  Future<void> refresh() async {
    final generation = ++_refreshGeneration;
    final targetMonth = _requestedMonth ?? month;
    try {
      var saved = 0, review = 0;
      await repo.processPending(onComplete: (s, r) {
        saved = s;
        review = r;
      });
      if (saved > 0 || review > 0) {
        try {
          await _channel.invokeMethod('ingestResult', {
            'saved': saved, 'review': review,
          });
        } catch (_) {}
      }
      await repo.pairTransfers();
      await repo.refreshPersonalSuggestions();
      final nextClassificationSuggestions = await repo.personalSuggestions();
      final nextPersonalLearnedCount = await repo.personalExampleCount();
      final nextRows = await repo.monthTx(targetMonth);
      for (final row in nextRows) {
        row.personalReview = nextClassificationSuggestions.containsKey(row.id);
      }
      final nextSummary = await repo.summary(targetMonth);
      final nextAccounts = await repo.accounts();
      final nextRawTotal = await repo.rawCount();
      final nextReceivable =
          (await repo.settlements.all()).fold(0, (a, x) => a + x.outstanding);
      final nextSuggestions = await repo.settlements.suggestions();
      final nextOverdue = await repo.settlements.overdue();
      final nextBudgetLines =
          await repo.budget.status(nextSummary.expense, nextSummary.byCategory);
      final nextRecurring = await repo.budget.recurring();
      final nextRequestTemplate =
          (await repo.getKv('req_template')) ?? defaultRequestTemplate;
      final nextSavings = await repo.planning.savings(targetMonth);
      final nextPlans = await repo.planning.status(targetMonth);
      final nextGaps = await repo.gaps();
      final nextSources = await repo.sourceStatus();
      final lb = int.tryParse(await repo.getKv('last_backup_at') ?? '');
      final nextLastBackupAt =
          lb == null ? null : DateTime.fromMillisecondsSinceEpoch(lb);
      final nextRawKeepDays =
          int.tryParse(await repo.getKv('raw_keep_days') ?? '') ?? 90;
      final bg = int.tryParse(await repo.getKv('bg_last_run') ?? '');
      final nextBgLastRun =
          bg == null ? null : DateTime.fromMillisecondsSinceEpoch(bg);
      final nextBgTotalSaved =
          int.tryParse(await repo.getKv('bg_total_saved') ?? '') ?? 0;
      var nextListenerOn = false;
      try {
        nextListenerOn =
            await _channel.invokeMethod<bool>('isListenerEnabled') ?? false;
      } catch (_) {}
      if (generation != _refreshGeneration) return;
      await repo.writeWidgetSnapshot();
      await updateWidgets();
      if (generation != _refreshGeneration) return;

      month = targetMonth;
      _requestedMonth = null;
      classificationSuggestions = nextClassificationSuggestions;
      personalLearnedCount = nextPersonalLearnedCount;
      rows = nextRows;
      _locallyDeletedTxIds.removeAll(nextRows.map((row) => row.id));
      summary = nextSummary;
      accounts = nextAccounts;
      rawTotal = nextRawTotal;
      receivable = nextReceivable;
      suggestions = nextSuggestions;
      overdue = nextOverdue;
      budgetLines = nextBudgetLines;
      recurring = nextRecurring;
      requestTemplate = nextRequestTemplate;
      savings = nextSavings;
      plans = nextPlans;
      gaps = nextGaps;
      sources = nextSources;
      lastBackupAt = nextLastBackupAt;
      rawKeepDays = nextRawKeepDays;
      bgLastRun = nextBgLastRun;
      bgTotalSaved = nextBgTotalSaved;
      listenerOn = nextListenerOn;
      notifyListeners();
    } finally {
      if (generation == _refreshGeneration) _requestedMonth = null;
    }
  }

  Future<void> requestResultNotifications() async {
    try { await _channel.invokeMethod('requestNotifications'); } catch (_) {}
  }

  Future<void> updateWidgets() async {
    try { await _channel.invokeMethod('updateWidgets'); } catch (_) {}
  }

  Future<bool> pinWidget() async {
    try { return await _channel.invokeMethod<bool>('pinWidget') ?? false; }
    catch (_) { return false; }
  }

  BudgetForecast? get budgetForecast {
    final total = budgetLines.where((b) => b.category == null).firstOrNull;
    if (total == null) return null;
    final now = DateTime.now();
    final spent = rows.where((t) => t.type == 'expense' && !t.occurredAt.isAfter(now))
        .fold<int>(0, (sum, t) => sum + t.effective);
    return BudgetForecast.calculate(month: month, now: now,
        limit: total.limit, spent: spent);
  }

  Future<void> openListenerSettings() async {
    try {
      await _channel.invokeMethod('openListenerSettings');
    } catch (_) {}
  }

  Future<void> shiftMonth(int d) async {
    final from = _requestedMonth ?? month;
    _requestedMonth = DateTime(from.year, from.month + d);
    await refresh();
  }

  Future<void> setFont(String f) async {
    font = f;
    await repo.setKv('font', f);
    notifyListeners();
  }

  Future<void> setTextScale(double s) async {
    textScale = s;
    await repo.setKv('text_scale', s.toString());
    notifyListeners();
  }

  Future<void> _loadLock() async {
    final h = await repo.getKv('lock_hash');
    lock.hash = (h == null || h.isEmpty) ? null : h;
    lock.salt = await repo.getKv('lock_salt');
    lock.enabled = lock.hash != null;
    lock.biometric = (await repo.getKv('lock_bio')) == '1';
    lock.delaySec = int.tryParse(await repo.getKv('lock_delay') ?? '') ?? 60;
    lock.locked = lock.enabled; // 앱을 새로 켜면 항상 잠금
    await applySecureFlag(lock.enabled);
  }

  Future<void> setPin(String pin) async {
    lock.salt = newSalt();
    lock.hash = hashPin(pin, lock.salt!);
    lock.enabled = true;
    lock.locked = false;
    await repo.setKv('lock_hash', lock.hash!);
    await repo.setKv('lock_salt', lock.salt!);
    await applySecureFlag(true);
    await updateWidgets();
    notifyListeners();
  }

  Future<void> disableLock() async {
    lock
      ..enabled = false
      ..locked = false
      ..biometric = false
      ..hash = null
      ..salt = null;
    await repo.setKv('lock_hash', '');
    await repo.setKv('lock_bio', '0');
    await applySecureFlag(false);
    await updateWidgets();
    // kv에 빈 문자열이 남지 않게 정리: 빈 값은 해시 없음으로 취급.
    lock.hash = null;
    notifyListeners();
  }

  Future<void> setBiometric(bool on) async {
    lock.biometric = on;
    await repo.setKv('lock_bio', on ? '1' : '0');
    notifyListeners();
  }

  Future<void> setLockDelay(int sec) async {
    lock.delaySec = sec;
    await repo.setKv('lock_delay', '$sec');
    notifyListeners();
  }

  void unlock() {
    lock.locked = false;
    lock.failures = 0;
    lock.blockedUntil = null;
    notifyListeners();
  }

  void appPaused() => lock.pausedAt = DateTime.now();

  void appResumed() {
    final p = lock.pausedAt;
    if (lock.enabled && !lock.locked && p != null &&
        DateTime.now().difference(p).inSeconds >= lock.delaySec) {
      lock.locked = true;
      notifyListeners();
    }
  }

  /// 백업한 지 14일이 넘었고 기록이 있으면 홈에서 알려 준다.
  bool get backupDue {
    if (rows.isEmpty && accounts.isEmpty) return false;
    final lb = lastBackupAt;
    return lb == null || DateTime.now().difference(lb).inDays >= 14;
  }

  Future<void> markBackupDone() async {
    lastBackupAt = DateTime.now();
    await repo.setKv('last_backup_at', '${lastBackupAt!.millisecondsSinceEpoch}');
    notifyListeners();
  }

  Future<void> setRawKeepDays(int d) async {
    rawKeepDays = d;
    await repo.setKv('raw_keep_days', '$d');
    await repo.purgeRaw(d);
    notifyListeners();
  }

  Future<void> setBudget(String? category, int? amount) async {
    await repo.budget.setBudget(category, amount);
    await refresh();
  }

  /// 보고 있는 달이 이번 달이면 남은 날(오늘 포함) 수, 아니면 null.
  int? get daysLeftThisMonth {
    final n = DateTime.now();
    if (n.year != month.year || n.month != month.month) return null;
    return DateTime(n.year, n.month + 1, 0).day - n.day + 1;
  }

  Future<void> setRequestTemplate(String v) async {
    requestTemplate = v.trim().isEmpty ? defaultRequestTemplate : v;
    await repo.setKv('req_template', requestTemplate);
    notifyListeners();
  }

  String requestText(OverdueItem o) => buildRequestText(requestTemplate,
      name: o.share.name,
      title: o.settlement.title,
      amount: o.share.remaining,
      account: payAccount);

  /// 새 카테고리를 추가한다. 이미 있으면 아무것도 하지 않는다.
  Future<void> addCategory(String name) async {
    final n = name.trim().replaceAll(',', ' ');
    if (n.isEmpty || allCategories.contains(n)) return;
    customCategories.add(n);
    await repo.setKv('custom_categories', customCategories.join(','));
    notifyListeners();
  }

  /// 사용자가 직접 추가한 금융 앱 패키지 (알림 서비스가 같은 kv를 읽는다).
  Future<List<String>> extraPackages() async =>
      ((await repo.getKv('extra_packages')) ?? '')
          .split(',')
          .where((e) => e.trim().isNotEmpty)
          .toList();

  Future<void> setExtraPackages(List<String> v) async {
    await repo.setKv('extra_packages', v.join(','));
    notifyListeners();
  }

  Future<List<({String name, String package})>> installedApps() async {
    final r = await _channel.invokeListMethod<Map>('listApps') ?? [];
    return [for (final m in r) (name: m['name'] as String, package: m['package'] as String)];
  }

  Future<void> setPayAccount(String v) async {
    payAccount = v;
    await repo.setKv('pay_account', v);
    notifyListeners();
  }

  Future<void> finishSetup(String names, String account) async {
    await setMyNames(names);
    if (account.isNotEmpty) await setPayAccount(account);
    await repo.setKv('setup_done', '1');
    setupDone = true;
    notifyListeners();
  }

  Future<void> setMyNames(String v) async {
    myNames = v;
    await repo.setKv('my_names', v);
    notifyListeners();
  }
}
