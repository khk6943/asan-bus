import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/timetables.dart';
import '../widgets/common.dart';

/// 운행시간표: 기점에서 떠나는 하루 전체 시각을 시간대별로 보여준다.
class TimetableScreen extends StatefulWidget {
  final BusRoute route;
  final Timetable table;
  const TimetableScreen({required this.route, required this.table, super.key});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  late final bool _todayOff = isDayOff(koreaNow(), timetables.holidays);
  late bool _dayOff = _todayOff;

  @override
  Widget build(BuildContext context) {
    final r = widget.route;
    final table = widget.table;
    final color = routeColor(r.routeType);
    final splitDays = table.weekdayOnly.isNotEmpty;
    final times = table.timesOn(dayOff: _dayOff);
    final next = table.next(koreaNow(), timetables.holidays);
    // 오늘 시간표를 볼 때만 다음 버스를 표시한다
    final nextTime = next != null && next.daysLater == 0 && (!splitDays || _dayOff == _todayOff) ? next.time : null;
    final byHour = <String, List<String>>{};
    for (final t in times) {
      byHour.putIfAbsent(t.substring(0, 2), () => []).add(t);
    }
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text('${r.routeNo} 운행시간표', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 32), children: [
        Text('${table.start} 출발', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        if (r.endStop.isNotEmpty)
          Text('${r.endStop} 방향', style: const TextStyle(fontSize: 14, color: Colors.black87)),
        const SizedBox(height: 4),
        Text('하루 ${times.length}번 · ${formatChecked(table.checked)} 기준 시간표',
            style: const TextStyle(fontSize: 13, color: Colors.black54)),
        if (splitDays) ...[
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('평일')),
              ButtonSegment(value: true, label: Text('토·일·공휴일')),
            ],
            selected: {_dayOff},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _dayOff = s.first),
          ),
        ],
        const SizedBox(height: 12),
        if (times.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Text('이날은 운행하지 않아요', textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
          ),
        for (final e in byHour.entries)
          Container(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE)))),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 5, right: 12),
                child: Text('${e.key}시',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
              ),
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final t in e.value) _time(t, t == nextTime, table.schoolOnly.contains(t)),
                ]),
              ),
            ]),
          ),
        const SizedBox(height: 14),
        if (nextTime != null) _note('파란색은 다음에 떠나는 버스예요.'),
        if (times.any(table.schoolOnly.contains)) _note('* 표시는 방학에는 쉬는 버스예요.'),
        if (table.note.isNotEmpty) _note(table.note),
        _note('기점에서 떠나는 시각이에요. 실제 출발은 조금 다를 수 있어요.'),
      ]),
    );
  }

  Widget _time(String t, bool isNext, bool school) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isNext ? const Color(0xFF1565C0) : const Color(0xFFF5F5F5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text('$t${school ? '*' : ''}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: isNext ? FontWeight.bold : FontWeight.w500,
              color: isNext ? Colors.white : Colors.black87,
            )),
      );

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text, style: const TextStyle(fontSize: 13, color: Colors.black54)),
      );
}
