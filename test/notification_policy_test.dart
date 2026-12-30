import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/core/notification_policy.dart';

void main() {
  test('보호·신뢰 출처는 빈 값과 잘못된 조합을 거절한다', () {
    expect(protectedNotificationSource('', '', {}), isFalse);
    expect(protectedNotificationSource('com.example.other', '입금', {}), isFalse);
    expect(
      protectedNotificationSource('com.kakao.talk', '삼성카드', {}),
      isTrue,
    );
    expect(
      protectedNotificationSource('com.kakao.talk', '다른채팅', {}),
      isFalse,
    );
    expect(
      protectedNotificationSource('com.example.bank', '', {'com.example.bank'}),
      isTrue,
    );

    expect(trustedNotification('', '', ''), isFalse);
    expect(
      trustedNotification('com.kakaobank.channel', '입금', 'kakaobank'),
      isTrue,
    );
    expect(
      trustedNotification('com.kakaobank.channel', '입금', 'toss'),
      isFalse,
    );
    expect(
      trustedNotification('com.kakao.talk', '삼성카드', 'card'),
      isTrue,
    );
    expect(
      trustedNotification('com.kakao.talk', '친구', 'card'),
      isFalse,
    );
  });

  test('notificationKey는 필드가 하나라도 다르면 달라진다', () {
    final a = notificationKey('pkg', 'title', 'text', 1);
    expect(a.length, 64);
    expect(notificationKey('pkg', 'title', 'text', 2), isNot(a));
    expect(notificationKey('pkg', 'title', 'other', 1), isNot(a));
    expect(notificationKey('pkg', '', 'text', 1), isNot(a));
    expect(notificationKey('', 'title', 'text', 1), isNot(a));
    expect(notificationKey('pkg', 'title', 'text', 1), a);
  });

  test('normalizedNotificationSnippet은 숫자·공백을 접고 길이를 자른다', () {
    expect(normalizedNotificationSnippet(''), '');
    expect(normalizedNotificationSnippet('  입금  1,000원  '), '입금 #,#원');
    expect(normalizedNotificationSnippet('출금\n12원'), '출금 #원');
    final long = '가' * 400;
    expect(normalizedNotificationSnippet(long).length, 300);
  });

  test('confirmedTxFilter는 후보·거절을 제외한다', () {
    expect(confirmedTxFilter(), contains("NOT IN ('candidate','rejected')"));
    expect(confirmedTxFilter('t.'), startsWith("COALESCE(t.status"));
  });
}
