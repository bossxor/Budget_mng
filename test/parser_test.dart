import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/core/classify.dart';
import 'package:jumeoni/core/parsers.dart';

void main() {
  final samples =
      jsonDecode(File('parser_samples.json').readAsStringSync())['samples']
          as List;
  final me = Identity(names: {'홍길동'});

  for (var i = 0; i < samples.length; i++) {
    final s = samples[i] as Map<String, dynamic>;
    test('sample $i ${s['source']}', () {
      final tx = parseNotification(
          s['text'] as String, DateTime.parse(s['received_at'] as String));
      expect(tx, isNotNull, reason: s['text'] as String);
      classify(tx!, me);
      final got = tx.toMap();
      (s['expect'] as Map<String, dynamic>).forEach((k, v) {
        expect(got[k], v, reason: k);
      });
    });
  }

  test('unrelated text is not parsed', () {
    expect(parseNotification('새 메시지가 도착했습니다', DateTime(2026, 10, 13)), isNull);
  });

  test('year rolls back for future dates', () {
    final tx = parseNotification(
        '삼성1234승인 홍*동\n1,000원 일시불\n12/31 23:50 테스트\n누적1,000원',
        DateTime(2027, 1, 1, 0, 5))!;
    expect(tx.occurredAt.year, 2026);
  });

  test('템플릿 없는 알림에서 금액·방향 짐작', () {
    var g = guessFromText('[KB국민] 홍길동님 10/14 12:30\n출금 12,300원 스타벅스\n잔액 50,000원');
    expect(g.amount, 12300);
    expect(g.type, 'expense');
    expect(g.title, '[KB국민] 홍길동님 10/14 12');
    g = guessFromText('신한 입금 1,000,000 월급');
    expect(g.amount, 1000000);
    expect(g.type, 'income');
    g = guessFromText('금액 정보 없음');
    expect(g.amount, isNull);
  });

  test('잔액·누적이 먼저 나와도 거래 금액을 고른다', () {
    var g = guessFromText('잔액: 900,000원\n출금: 20,000원\n계좌: 생활비 통장\n내용: 마트');
    expect(g.amount, 20000);
    expect(g.type, 'expense');
    g = guessFromText('누적1,200,000원\n승인 1,500원 커피');
    expect(g.amount, 1500);
    expect(g.type, 'expense');
    g = guessFromText('12,000원이 입금되었습니다\n잔액 99,000원');
    expect(g.amount, 12000);
    expect(g.type, 'income');
    g = guessFromText('잔액 30,000원');
    expect(g.amount, isNull);
  });

  test('화살표 없는 카카오뱅크형 두 줄도 읽는다', () {
    final tx = parseNotification(
        '입금 5,000원\n김민수\n입출금통장(0001)\n잔액 15,000원',
        DateTime(2026, 10, 13, 12))!;
    expect(tx.source, 'kakaobank');
    expect(tx.amount, 5000);
    expect(tx.type, 'income');
    expect(tx.counterparty, '김민수');
    expect(tx.account, '입출금통장(0001)');
    expect(tx.balance, 15000);
  });

  test('빈 입력·공백·잘못된 형식은 파싱하지 않는다', () {
    final at = DateTime(2026, 10, 13, 12);
    expect(parseNotification('', at), isNull);
    expect(parseNotification('   \n\t  ', at), isNull);
    expect(parseNotification('승인만 있고 금액 없음', at), isNull);
    expect(parseNotification('출금 0원', at), isNull);
    expect(parseNotification('잔액만 있어요 1원', at), isNull);
    expect(parseBankTransfer('입금 1,000원 인증번호 999999', at), isNull);
    expect(parseBankTransfer('입금: 1,000원\n출금: 500원', at), isNull);
  });

  test('joinNotification은 빈 제목을 본문만으로 합친다', () {
    expect(joinNotification(null, '본문'), '본문');
    expect(joinNotification('', '본문'), '본문');
    expect(joinNotification('  ', '본문'), '본문');
    expect(joinNotification('입금 100원', '잔액 200원'), '입금 100원\n잔액 200원');
  });

  test('guessFromText 빈 입력·0원·VIP 문구 경계', () {
    var g = guessFromText('');
    expect(g.amount, isNull);
    expect(g.title, '');
    expect(g.type, 'expense');

    g = guessFromText('   ');
    expect(g.amount, isNull);

    g = guessFromText('출금 0원');
    expect(g.amount, isNull);

    // VIP/TOP 끝의 라틴 P를 포인트로 오인하면 안 된다.
    g = guessFromText('VIP 5,000원 결제');
    expect(g.amount, 5000);
    expect(g.type, 'expense');

    g = guessFromText('포인트 9,000원\n출금 1,200원');
    expect(g.amount, 1200);

    g = guessFromText('${'가' * 30}\n출금 100원');
    expect(g.title.length, 20);
  });

  test('guessFromText는 날짜·시각을 금액으로 잡지 않는다', () {
    expect(guessFromText('승인 10/14 스타벅스').amount, isNull);
    expect(guessFromText('결제 12:30 편의점').amount, isNull);
    expect(guessFromText('출금 안내 03/01').amount, isNull);
    // 원 없는 실제 금액은 그대로 읽는다.
    expect(guessFromText('신한 입금 1,000,000 월급').amount, 1000000);
  });

  test('guessFromText는 이체·송금 문구가 있어도 입금 금액을 수입으로 본다', () {
    var g = guessFromText('타행이체 입금 50,000원\n잔액 100,000원');
    expect(g.amount, 50000);
    expect(g.type, 'income');

    g = guessFromText('카카오페이 송금으로 입금 3,000원');
    expect(g.amount, 3000);
    expect(g.type, 'income');

    g = guessFromText('이체출금 20,000원');
    expect(g.amount, 20000);
    expect(g.type, 'expense');
  });

  test('guessFromText는 건수·할부·다른 날짜보다 원 금액을 우선한다', () {
    var g = guessFromText('결제 2건\n5,000원 승인');
    expect(g.amount, 5000);
    expect(g.type, 'expense');

    g = guessFromText('결제 3개월\n30,000원 승인');
    expect(g.amount, 30000);

    g = guessFromText('승인 12.31\n5,000원 결제');
    expect(g.amount, 5000);

    g = guessFromText('승인 12월 31일\n5,000원 승인');
    expect(g.amount, 5000);
  });

  test('guessFromText는 송금·입출금 문맥의 받은 돈을 수입으로 본다', () {
    var g = guessFromText('송금 3,000원 받았어요');
    expect(g.amount, 3000);
    expect(g.type, 'income');

    g = guessFromText('입출금통장\n5,000원을 받았어요');
    expect(g.amount, 5000);
    expect(g.type, 'income');
  });

  test('guessFromText는 잔액: 콜론과 긴 숫자 경계를 지킨다', () {
    var g = guessFromText('잔액: 900,000원\n마트 7,000원');
    expect(g.amount, 7000);
    expect(g.type, 'expense');

    g = guessFromText('출금 1234567890123456원'); // 16자리 → 거부
    expect(g.amount, isNull);
    g = guessFromText('출금 123456789012345원'); // 15자리 → 허용
    expect(g.amount, 123456789012345);
  });

  test('화살표 없는 카카오뱅크 출금은 첫 줄을 계좌로 본다', () {
    final tx = parseNotification(
        '출금 8,000원\n입출금통장(0001)\n편의점\n잔액 12,000원',
        DateTime(2026, 10, 13, 12))!;
    expect(tx.source, 'kakaobank');
    expect(tx.type, 'expense');
    expect(tx.amount, 8000);
    expect(tx.account, '입출금통장(0001)');
    expect(tx.counterparty, '편의점');
  });

  test('카드 취소는 양수를 음수로 바꾸고 이미 음수면 유지한다', () {
    final at = DateTime(2026, 10, 9, 20);
    final pos = parseNotification(
        '삼성1234취소 홍*동\n4,020원 일시불\n10/09 19:41 쿠팡\n누적1,100,000원', at)!;
    expect(pos.amount, -4020);
    expect(pos.kind, 'cancel');
    final neg = parseNotification(
        '삼성1234취소 홍*동\n-4,020원 일시불\n10/09 19:41 쿠팡\n누적1,100,000원', at)!;
    expect(neg.amount, -4020);
  });

  test('ParsedTx title은 가맹점·상대·기본값을 순서대로 쓴다', () {
    expect(
        ParsedTx(
                source: 'auto',
                type: 'expense',
                amount: 1,
                occurredAt: DateTime(2026, 1, 1),
                merchant: '마트')
            .title,
        '마트');
    expect(
        ParsedTx(
                source: 'auto',
                type: 'income',
                amount: 1,
                occurredAt: DateTime(2026, 1, 1),
                counterparty: '민수')
            .title,
        '민수');
    expect(
        ParsedTx(
                source: 'auto',
                type: 'expense',
                amount: 1,
                occurredAt: DateTime(2026, 1, 1))
            .title,
        '(알 수 없음)');
  });
}
