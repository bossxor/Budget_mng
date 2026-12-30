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
}
