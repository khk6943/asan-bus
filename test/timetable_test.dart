import 'package:asan_bus/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const t = Timetable(
    routeId: 'ASB288000223',
    start: '중리3리',
    checked: '2026-12-22',
    times: ['07:35', '08:20'],
    weekdayOnly: {'07:35'},
    schoolOnly: {'07:35'},
  );
  const holidays = {'2026-12-25'};
  String? label(DateTime now, [Timetable table = t]) => table.next(now, holidays)?.label;

  test('다음 출발: 오늘, 내일, 쉬는 날', () {
    expect(label(DateTime.utc(2026, 12, 22, 7, 35)), '07시 35분');
    expect(t.next(DateTime.utc(2026, 12, 22, 7, 0), holidays)!.schoolOnly, isTrue);
    expect(label(DateTime.utc(2026, 12, 22, 7, 36)), '08시 20분');
    expect(label(DateTime.utc(2026, 12, 22, 9, 0)), '내일 07시 35분');
    expect(label(DateTime.utc(2026, 12, 25, 7, 0)), '08시 20분'); // 금요일 성탄절
    expect(label(DateTime.utc(2026, 12, 26, 7, 0)), '08시 20분'); // 토요일
  });

  test('평일만 다니는 노선은 다음 평일을 알려준다', () {
    const weekday = Timetable(
        routeId: 'R', start: '', checked: '', times: ['07:30'], weekdayOnly: {'07:30'});
    expect(label(DateTime.utc(2026, 12, 24, 9, 0), weekday), '월요일 07시 30분');
    expect(label(DateTime.utc(2026, 12, 27, 9, 0), weekday), '내일 07시 30분');
  });

  test('앞차: 1시간 안에 떠났고 오늘 다니는 버스만', () {
    expect(t.justLeft(DateTime.utc(2026, 12, 22, 8, 0), holidays), '07:35');
    expect(t.justLeft(DateTime.utc(2026, 12, 25, 8, 0), holidays), isNull);
    expect(t.justLeft(DateTime.utc(2026, 12, 22, 9, 30), holidays), isNull);
  });
}
