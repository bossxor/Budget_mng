# Budget_mng | 저장 성공과 화면 갱신 실패를 구분하기

기준: `main@dcabc5b61374355121c6b2ee88b8bcc40a400fa2`. **가장 먼저 고칠 것: 이미 기록한 거래를 사용자가 다시 입력하도록 안내하지 않는다.**

| 확인한 범위 | 결과 |
|---|---|
| 앱에 선언한 글꼴 자산, Android main의 XML | 파일 7/7 존재, XML 13/13 파싱 통과. 실기기 글꼴·화면 검증은 아님 |
| 수동 거래 저장 후 새로고침 예외 | 코드상 위험 확인. 저장과 새로고침을 같은 catch가 처리하고 버튼을 다시 활성화. 실제 예외 주입 미실행 |
| 월별 카테고리 비교 | 코드상 이번 달에 없는 항목은 비교 목록에서 제외. 전월에만 있던 지출의 감소를 보여주지 않음 |
| Flutter 테스트, 알림 수집, 거래 화면, 기기 실행 | Flutter/Dart SDK 부재로 미실행. 실거래·개인 데이터 사용하지 않음 |

1. **P1 · 저장 결과와 화면 결과 분리.** [입력 화면](https://github.com/bossxor/Budget_mng/blob/dcabc5b61374355121c6b2ee88b8bcc40a400fa2/lib/ui/guided_entry.dart#L89-L97)은 addGuided와 refresh를 연속 호출한다. [저장소](https://github.com/bossxor/Budget_mng/blob/dcabc5b61374355121c6b2ee88b8bcc40a400fa2/lib/data/account_tools.dart#L214-L231)는 호출마다 새 거래 ID를 만든다. 커밋이 끝났다면 ‘저장 완료, 목록 다시 불러오기’로 전환하고 재저장하지 않는다. 완료 기준: 메모리 DB에서 커밋 직후 refresh 실패를 주입하고 재시도해도 수동 지출은 1건.
2. **P2 · 사라진 지출도 비교.** [보고서 계산](https://github.com/bossxor/Budget_mng/blob/dcabc5b61374355121c6b2ee88b8bcc40a400fa2/lib/data/report.dart#L42-L52)은 이번 달 항목만 순회한다. 두 달의 카테고리 합집합으로 계산하고 이번 달 값이 없으면 0으로 둔다. 완료 기준: 전월 합성 교통비 10,000원·이번 달 0원이면 감소 10,000원이 보이고, 이번 달 전체 0원이어도 막대에 0으로 나누기가 발생하지 않음.
3. **P2 · 좁은 화면의 보고서 숫자 보존.** [카테고리 행](https://github.com/bossxor/Budget_mng/blob/dcabc5b61374355121c6b2ee88b8bcc40a400fa2/lib/ui/extras_screens.dart#L97-L117)은 이름·증감·금액을 한 줄에 배치한다. 긴 이름은 줄바꿈하고 금액은 다음 줄로 이동할 수 있게 한다. 확인 기준: 320dp, 글자 200%, 긴 합성 분류명에서 금액·증감 누락이나 넘침 없음. 현재 실제 넘침 재현은 미검증.
