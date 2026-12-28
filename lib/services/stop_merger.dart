import '../models/models.dart';

/// 아산·천안 데이터에 따로 들어 있는 같은 정류장을 하나로 묶는다.
///
/// 규칙 (실제 데이터로 확인):
/// - 같은 도시 정류장끼리는 절대 묶지 않는다 (길 건너편 정류장일 수 있음)
/// - 다른 도시 정류장이 [closeMeters] 이내면 이름이 달라도 같은 곳으로 본다
/// - [nameMatchMeters] 이내이고 이름이 같으면(공백 무시) 같은 곳으로 본다
/// - 두 도시의 id는 앞 글자만 다르고 숫자가 같으면 같은 정류장이다 (289곳 확인). 좌표가 조금 달라도 묶는다
/// - 거리와 이름만으로 틀리는 곳은 [_same], [_across]에 적어 둔다
/// - 확실한 쌍, 가까운 쌍부터 묶는다
class StopMerger {
  static const closeMeters = 15.0;
  static const nameMatchMeters = 30.0;

  static const sameIdMeters = 100.0;

  /// 이름이나 좌표가 조금 다르지만 같은 정류장. 거기 서는 버스들이 가는 방향까지 견줘 확인했다
  /// (2026-12-24, server/check-shared-all.mjs).
  static const _same = {
    'ASB288001088|CAB285001413', // 휴대2리 건너 / 휴대2리
    'ASB288000940|CAB285001106', // 용정1리
    'ASB288000939|CAB285000186', // 용정1리 (길 건너편)
    'ASB288001130|CAB285001078', // 석곡리
    'ASB288010940|CAB285071468', // 천안배원예농협
    'ASB285001214|CAB285001372', // 신방리 / 신방1리
    'ASB288001218|CAB285001374', // 신방리 / 신방1리 (길 건너편)
    'ASB288001438|CAB285001691', // 성환터미널
    'ASB288001035|CAB285010165', // 갈산리 건너 / 길산리
    'ASB288001064|CAB285000122', // 동덕초등학교
    'ASB288001424|CAB285000080', // 국립축산과학원
    'ASB288010159|CAB285001412', // 휴대리
  };

  /// 가깝지만 길 건너편이라 버스가 반대로 가는 곳. 묶으면 반대쪽 버스가 섞여 나온다.
  static const _across = {
    'ASB288001059|CAB285001088', // 한라아파트
    'ASB288010222|CAB285001413', // 휴대2리
    'ASB288000940|CAB285000186', // 용정1리
    'ASB288001129|CAB285001078', // 석곡리
  };

  static String _pair(StopRef a, StopRef b) => ([a.nodeId, b.nodeId]..sort()).join('|');
  static String _digits(StopRef s) => s.nodeId.replaceFirst(RegExp(r'^[A-Z]+'), '');

  /// 거리를 따지지 않아도 같은 곳이라고 아는 쌍
  static bool _isSure(StopRef a, StopRef b) => _same.contains(_pair(a, b)) || _digits(a) == _digits(b);

  static String _norm(String s) => s.replaceAll(RegExp(r'\s+'), '');

  static bool isSamePlace(StopRef a, StopRef b) {
    if (a.cityCode == b.cityCode) return false;
    if (!a.hasCoords || !b.hasCoords) return false;
    if (_across.contains(_pair(a, b))) return false;
    final d = distanceMeters(a.lat, a.lng, b.lat, b.lng);
    if (_isSure(a, b)) return d <= sameIdMeters;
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

    // 묶을 수 있는 쌍을 거리순으로. 두 도시 전체(4,700곳쯤)도 바로 끝나게, 남북으로 가까운 것끼리만 견준다
    final byLat = List.generate(list.length, (i) => i)..sort((a, b) => list[a].lat.compareTo(list[b].lat));
    const maxLatGap = sameIdMeters / 110000;
    final pairs = <(int, int, double)>[];
    for (var x = 0; x < byLat.length; x++) {
      for (var y = x + 1; y < byLat.length; y++) {
        final a = list[byLat[x]], b = list[byLat[y]];
        if (b.lat - a.lat > maxLatGap) break;
        if (isSamePlace(a, b)) {
          pairs.add((byLat[x], byLat[y], _isSure(a, b) ? -1 : distanceMeters(a.lat, a.lng, b.lat, b.lng)));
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
  /// 근처 정류장([nearby])끼리도 함께 묶어 보고 정하므로, 목록에서 열 때와 같은 짝이 나온다.
  static MergedStop attachCounterpart(MergedStop stop, List<StopRef> nearby) {
    final cities = stop.members.map((m) => m.cityCode).toSet();
    final found = merge([...stop.members, ...nearby]).firstWhere(stop.isSamePlace);
    return MergedStop([...stop.members, ...found.members.where((m) => !cities.contains(m.cityCode))]);
  }
}
