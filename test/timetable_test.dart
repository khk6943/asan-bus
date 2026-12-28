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
    const night = Timetable(routeId: 'R', start: '', checked: '', times: ['00:20', '23:35']); // 심야 버스
    expect(night.justLeft(DateTime.utc(2026, 12, 23, 0, 10), holidays), '23:35');
    expect(night.justLeft(DateTime.utc(2026, 12, 23, 0, 30), holidays), '00:20');
  });

  test('달리는 버스가 있을 만한지: 떠난 지 2시간 반까지', () {
    bool at(int h, int m, [List<String> times = const ['07:35', '08:20']]) =>
        Timetable(routeId: 'R', start: '', checked: '', times: times).mayBeRunning(DateTime.utc(2026, 12, 22, h, m));
    expect(at(7, 34), isFalse);
    expect(at(7, 35), isTrue);
    expect(at(10, 50), isTrue);
    expect(at(10, 51), isFalse);
    expect(at(0, 30, const ['23:00']), isTrue); // 자정을 넘겨 달리는 버스
  });

  test('첫차·막차: 자정을 넘기는 버스는 전날 밤에 이어서 센다', () {
    Timetable of(List<String> times) => Timetable(routeId: 'R', start: '', checked: '', times: times);
    expect(t.span, (first: '07:35', last: '08:20'));
    expect(of(const ['00:30', '03:00', '22:00', '23:30']).span, (first: '22:00', last: '03:00'));
    expect(of(const []).span, isNull);
  });

  test('안내 글은 폰에 저장했다 읽어도 남는다', () {
    final c = Timetable.fromJson(const {
      'routeid': 'CAB285000001', 'start': '백석농공단지', 'checked': '2026-12-22', 'times': ['06:00'], 'note': '안내',
    });
    expect(Timetable.fromJson(c.toJson()).note, '안내');
    expect(Timetable.fromJson(t.toJson()).note, '');
  });

  test('방학 전날에는 방학에 쉬는 버스를 내일 떠난다고 하지 않는다', () {
    // 99번: 2027년 1월 6일(수)부터 쉰다
    final table = Timetable.fromJson({
      'routeid': 'CAB285000053', 'start': '', 'checked': '', 'times': ['07:25'], 'weekday': ['07:25'],
      'off': [['2027-01-06', '2027-03-01']],
    });
    expect(table.next(DateTime.utc(2027, 1, 4, 9), const {})!.label, '내일 07시 25분');
    expect(table.next(DateTime.utc(2027, 1, 5, 9), const {}), isNull);
    expect(Timetable.fromJson(table.toJson()).off, table.off);
  });
}
