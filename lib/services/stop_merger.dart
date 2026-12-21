import '../models/models.dart';

/// 아산·천안 데이터에 따로 들어 있는 같은 정류장을 하나로 묶는다.
///
/// 규칙 (실제 데이터로 확인):
/// - 같은 도시 정류장끼리는 절대 묶지 않는다 (길 건너편 정류장일 수 있음)
/// - 다른 도시 정류장이 [closeMeters] 이내면 이름이 달라도 같은 곳으로 본다
/// - [nameMatchMeters] 이내이고 이름이 같으면(공백 무시) 같은 곳으로 본다
/// - 가까운 쌍부터 묶는다
class StopMerger {
  static const closeMeters = 15.0;
  static const nameMatchMeters = 30.0;

  static String _norm(String s) => s.replaceAll(RegExp(r'\s+'), '');

  static bool isSamePlace(StopRef a, StopRef b) {
    if (a.cityCode == b.cityCode) return false;
    if (!a.hasCoords || !b.hasCoords) return false;
    final d = distanceMeters(a.lat, a.lng, b.lat, b.lng);
    if (d <= closeMeters) return true;
    return d <= nameMatchMeters && _norm(a.name) == _norm(b.name);
  }

  static List<MergedStop> merge(List<StopRef> stops) {
    // 중복 제거
    final unique = <String, StopRef>{};
    for (final s in stops) {
      unique.putIfAbsent('${s.cityCode}:${s.nodeId}', () => s);
    }
    final list = unique.values.toList();

    // 묶을 수 있는 쌍을 거리순으로
    final pairs = <(int, int, double)>[];
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        if (isSamePlace(list[i], list[j])) {
          pairs.add((i, j, distanceMeters(list[i].lat, list[i].lng, list[j].lat, list[j].lng)));
        }
      }
    }
    pairs.sort((a, b) => a.$3.compareTo(b.$3));

    final partner = <int, int>{};
    for (final (i, j, _) in pairs) {
      if (partner.containsKey(i) || partner.containsKey(j)) continue;
      partner[i] = j;
      partner[j] = i;
    }

    final result = <MergedStop>[];
    final used = <int>{};
    for (var i = 0; i < list.length; i++) {
      if (used.contains(i)) continue;
      used.add(i);
      final p = partner[i];
      if (p != null) {
        used.add(p);
        result.add(MergedStop([list[i], list[p]]));
      } else {
        result.add(MergedStop([list[i]]));
      }
    }
    return result;
  }

  /// 한 도시에서만 찾은 정류장에, 다른 도시의 같은 정류장을 찾아 붙인다.
  static MergedStop attachCounterpart(MergedStop stop, List<StopRef> nearby) {
    final cities = stop.members.map((m) => m.cityCode).toSet();
    StopRef? best;
    double bestD = double.infinity;
    for (final s in nearby) {
      if (cities.contains(s.cityCode)) continue;
      if (!stop.members.any((m) => isSamePlace(m, s))) continue;
      final d = distanceMeters(stop.lat, stop.lng, s.lat, s.lng);
      if (d < bestD) {
        bestD = d;
        best = s;
      }
    }
    return best == null ? stop : MergedStop([...stop.members, best]);
  }
}
