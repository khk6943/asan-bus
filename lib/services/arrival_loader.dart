import 'package:flutter/foundation.dart';

import '../api/tago_client.dart';
import '../models/models.dart';

/// 한 노선에 대한 도착 예정 버스들 (가까운 순)
class RouteArrivals {
  final List<Arrival> all;
  RouteArrivals(this.all);
  Arrival get first => all.first;
  Arrival? get second => all.length > 1 ? all[1] : null;
}

/// 최근에 받은 도착 정보. 화면은 늘 여기에 있는 것을 보여준다.
/// 정류장을 다시 열면 새 정보를 기다리는 동안 직전 정보가 나이와 함께 먼저 보인다.
class ArrivalCache {
  /// 이보다 오래된 정보는 보여주지 않는다
  static const maxAge = Duration(minutes: 3);
  static final _data = <String, ArrivalSnapshot>{};

  static String _key(StopRef s) => '${s.cityCode}:${s.nodeId}';

  @visibleForTesting
  static void clearForTest() => _data.clear();

  static void put(StopRef s, ArrivalSnapshot snapshot) => _data[_key(s)] = snapshot;

  static ArrivalSnapshot? get(StopRef s) {
    final hit = _data[_key(s)];
    return hit == null || hit.age > maxAge ? null : hit;
  }
}

/// 두 도시를 다니는 노선인데, 같은 순번의 정류장이 두 도시 데이터에서 서로 다른 곳으로 적힌 곳.
/// 각 데이터에는 그 도시 회사의 버스만 나오므로, 이 노선만은 양쪽에 물어야 두 회사 버스가 다 보인다.
/// 정류장 번호가 달라서(2357, 2356번) 정류장을 통째로 묶지는 않는다.
/// 900·910번의 모든 정류장 가운데 종점인 종합터미널 한 곳뿐이다 (2026-12-27, server/check-shared-routes.mjs).
const _split = [
  (
    asan: StopRef(
        cityCode: '34040', nodeId: 'ASB285010125', nodeNo: '2357', name: '종합터미널', lat: 36.81872, lng: 127.15602),
    cheonan: StopRef(
        cityCode: '34010', nodeId: 'CAB285010014', nodeNo: '2356', name: '종합터미널', lat: 36.818752, lng: 127.156668),
    routes: {'285000245', '285000249'},
  ),
];

/// 정류장 화면에 보여줄 도착 정보를 물어볼 곳. [only]가 있으면 그 노선([sharedRouteId])만 보여준다.
List<({StopRef stop, Set<String>? only})> arrivalSources(MergedStop stop) {
  final has = {for (final m in stop.members) m.nodeId};
  return [
    for (final m in stop.members) (stop: m, only: null),
    for (final s in _split)
      if (has.contains(s.asan.nodeId) != has.contains(s.cheonan.nodeId))
        (stop: has.contains(s.asan.nodeId) ? s.cheonan : s.asan, only: s.routes),
  ];
}

/// 통합 정류장에 대해 지금 알고 있는 도착 정보. 아는 게 없으면 null.
/// [age]는 정보 가운데 가장 오래된 것의 나이, [stops]는 정보가 있는 정류장([StopRef.key]).
({List<RouteArrivals> list, Duration age, Set<String> stops})? knownArrivals(MergedStop stop) {
  final known = [
    for (final s in arrivalSources(stop))
      if (ArrivalCache.get(s.stop) case final snapshot?) (source: s, snapshot: snapshot)
  ];
  if (known.isEmpty) return null;
  return (
    list: groupArrivals([
      for (final k in known)
        for (final a in k.snapshot.arrivals)
          if (k.source.only?.contains(sharedRouteId(a.routeId)) ?? true) a
    ]),
    age: known.map((k) => k.snapshot.age).reduce((a, b) => a > b ? a : b),
    stops: {for (final k in known) k.source.stop.key},
  );
}

/// `방금 받은 정보`, `42초 전 정보`, `2분 5초 전 정보`
String formatAge(Duration age) {
  final s = age.inSeconds;
  if (s < 5) return '방금 받은 정보';
  if (s < 60) return '$s초 전 정보';
  return s % 60 == 0 ? '${s ~/ 60}분 전 정보' : '${s ~/ 60}분 ${s % 60}초 전 정보';
}

/// 같은 자리의 다른 도시 정류장 찾은 결과를 기억 (앱이 켜져 있는 동안)
class CounterpartCache {
  static final _data = <String, StopRef?>{};
  static bool has(StopRef s) => _data.containsKey('${s.cityCode}:${s.nodeId}');
  static StopRef? get(StopRef s) => _data['${s.cityCode}:${s.nodeId}'];
  static void put(StopRef s, StopRef? other) => _data['${s.cityCode}:${s.nodeId}'] = other;
}

/// 정류장에 서는 노선. 거의 바뀌지 않아서 앱이 켜져 있는 동안 기억한다.
class StopRoutesCache {
  static final _data = <String, List<BusRoute>>{};
  static List<BusRoute>? get(StopRef s) => _data['${s.cityCode}:${s.nodeId}'];

  static Future<List<BusRoute>> load(TagoClient api, StopRef s) async {
    final known = get(s);
    if (known != null) return known;
    final routes = await api.stopRoutes(s.cityCode, s.nodeId);
    // 빈 목록은 공공데이터가 잠깐 잘못 준 것일 수 있어서 기억하지 않는다
    if (routes.isNotEmpty) _data['${s.cityCode}:${s.nodeId}'] = routes;
    return routes;
  }
}

/// 두 도시를 다니는 노선은 아산·천안 데이터에 앞 글자만 다른 id로 둘 다 있다.
/// (900번: ASB285000244, CAB285000244) 앞 글자를 떼면 같은 노선인지 알 수 있다.
String sharedRouteId(String routeId) => routeId.replaceFirst(RegExp(r'^[A-Z]+'), '');

/// 도착 정보가 없는 노선만, 번호 순으로. 번호는 숫자 크기로 비교한다(20 → 100 → 1000).
List<BusRoute> waitingRoutes(Iterable<BusRoute> routes, List<RouteArrivals> arrivals) {
  final seen = {for (final a in arrivals) sharedRouteId(a.first.routeId)};
  int number(BusRoute r) => int.tryParse(RegExp(r'\d+').stringMatch(r.routeNo) ?? '') ?? 1 << 30;
  return routes.where((r) => seen.add(sharedRouteId(r.routeId))).toList()
    ..sort((a, b) {
      final c = number(a).compareTo(number(b));
      return c != 0 ? c : a.routeNo.compareTo(b.routeNo);
    });
}

/// 도착 정보를 받아 [ArrivalCache]에 넣는다. 같은 정류장을 이미 받는 중이면 그것을 함께 기다린다.
/// [onUpdate]: 서버에 있던 조금 지난 정보와 새 정보가 들어올 때마다 부른다.
Future<void> refreshStopArrivals(TagoClient api, StopRef s, {void Function()? onUpdate}) async {
  final key = '${s.cityCode}:${s.nodeId}';
  final running = _inFlight[key];
  if (running != null) {
    await running;
    onUpdate?.call();
    return;
  }
  void keep(ArrivalSnapshot snapshot) {
    final old = ArrivalCache.get(s);
    // 같은 도착 정보도 서버가 버스 위치에 새로 맞춰 보내므로, 받은 때가 같으면 나중 답을 쓴다.
    // 나이는 초 단위로 반올림되어 1초쯤 어긋날 수 있다.
    if (old == null || !snapshot.at.isBefore(old.at.subtract(const Duration(milliseconds: 1500)))) ArrivalCache.put(s, snapshot);
    onUpdate?.call();
  }

  final load = api.arrivals(s.cityCode, s.nodeId, onStale: keep).then(keep);
  _inFlight[key] = load;
  try {
    await load;
  } finally {
    _inFlight.remove(key);
  }
}

final _inFlight = <String, Future<void>>{};

/// 곧 열 것 같은 정류장(검색 결과 맨 위, 가장 가까운 곳)을 미리 받아 둔다.
/// 누르면 [ArrivalCache]에서 바로 보인다.
void prefetchArrivals(TagoClient api, Iterable<MergedStop> stops) {
  for (final m in stops.expand(arrivalSources).map((s) => s.stop)) {
    if (ArrivalCache.get(m) != null) continue;
    StopRoutesCache.load(api, m).ignore();
    refreshStopArrivals(api, m).ignore(); // 실패하면 열 때 다시 받는다
  }
}

/// 먼저 오는 순. 시간을 모르는 버스는 뒤로.
int _bySoonest(Arrival a, Arrival b) {
  if (a.noTime != b.noTime) return a.noTime ? 1 : -1;
  return a.noTime ? a.stopsAway.compareTo(b.stopsAway) : a.arrTimeSec.compareTo(b.arrTimeSec);
}

List<RouteArrivals> groupArrivals(Iterable<Arrival> arrivals) {
  // 두 도시를 다니는 노선은 아산 데이터에 아산 회사 버스만, 천안 데이터에 천안 회사 버스만 나온다
  // (900·910번, 2026-12-23 확인). 그래서 양쪽을 합쳐야 먼저 오는 버스가 빠지지 않는다.
  final byRoute = <String, List<Arrival>>{};
  for (final a in arrivals) {
    final l = byRoute.putIfAbsent(sharedRouteId(a.routeId), () => []);
    // 혹시 같은 버스가 양쪽에 나오면 한 번만
    final twice = l.any((b) =>
        b.cityCode != a.cityCode && b.stopsAway == a.stopsAway && (b.arrTimeSec - a.arrTimeSec).abs() < 30);
    if (!twice) l.add(a);
  }
  return byRoute.values.map((l) {
    l.sort(_bySoonest);
    return RouteArrivals(l);
  }).toList()
    ..sort((a, b) => _bySoonest(a.first, b.first));
}
