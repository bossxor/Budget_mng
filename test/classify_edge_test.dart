import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/core/classify.dart';
import 'package:jumeoni/core/parsers.dart';

void main() {
  test('Identity.isOwn은 빈 값·마스킹 이름·내 계좌를 구분한다', () {
    final me = Identity(names: {'홍길동'}, accountAliases: {'입출금통장(0001)'});
    expect(me.isOwn(null), isFalse);
    expect(me.isOwn(''), isFalse);
    expect(me.isOwn('홍길동'), isTrue);
    expect(me.isOwn('홍*동'), isTrue);
    expect(me.isOwn('김*수'), isFalse);
    expect(me.isOwn('입출금통장(0001)'), isTrue);
    expect(me.isOwn('내 토스뱅크 통장'), isTrue);
  });

  test('categorize는 빈 이름·학습 규칙·가장 긴 시드를 따른다', () {
    expect(categorize(null), isNull);
    expect(categorize(''), isNull);
    expect(categorize('스타벅스강남'), '카페');
    expect(categorize('스타벅스', {'스타벅스': '식비'}), '식비');
    expect(categorize('모르는가게'), isNull);
  });

  test('classify는 본인 상대를 이체로 바꾼다', () {
    final me = Identity(names: {'홍길동'});
    final tx = ParsedTx(
      source: 'kakaobank',
      type: 'income',
      amount: 1000,
      occurredAt: DateTime(2026, 10, 1),
      counterparty: '홍길동',
      account: '입출금통장(0001)',
    );
    classify(tx, me);
    expect(tx.type, 'transfer');
  });
}
