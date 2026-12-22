import '../api/tago_client.dart';
import '../models/models.dart';

/// 한 노선에 대한 도착 예정 버스들 (가까운 순)
class RouteArrivals {
  final List<Arrival> all;
  RouteArrivals(this.all);
  Arrival get first => all.first;
  Arrival? get second => all.length > 1 ? all[1] : null;
}

/// 최근에 받은 도착 정보를 잠깐 기억해 둔다.
/// 정류장을 다시 열면 서버 응답을 기다리지 않고 바로 보여주고, 뒤에서 새로 받는다.
class ArrivalCache {
  static const maxAge = Duration(minutes: 3);
  static final _data = <String, (DateTime, List<Arrival>)>{};

  static String _key(StopRef s) => '${s.cityCode}:${s.nodeId}';

  static void put(StopRef s, List<Arrival> list) => _data[_key(s)] = (DateTime.now(), list);

  /// 지난 시간만큼 남은 시간을 줄여서 돌려준다.
  static List<Arrival>? get(StopRef s) {
    final hit = _data[_key(s)];
    if (hit == null) return null;
    final elapsed = DateTime.now().difference(hit.$1);
    if (elapsed > maxAge) return null;
    return hit.$2
        .map((a) => a.withArrTime(a.arrTimeSec - elapsed.inSeconds))
        .where((a) => a.arrTimeSec > -30)
        .toList();
  }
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

  static Future<List<BusRoute>> load(TagoClient api, StopRef s) async =>
      _data['${s.cityCode}:${s.nodeId}'] ??= await api.stopRoutes(s.cityCode, s.nodeId);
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

/// [onStale]: 서버에 조금 지난 정보가 있으면 새 정보를 기다리는 동안 먼저 알려준다.
Future<List<Arrival>> fetchStopArrivals(TagoClient api, StopRef s,
    {void Function(List<Arrival>)? onStale}) async {
  final list = await api.arrivals(s.cityCode, s.nodeId, onStale: onStale);
  ArrivalCache.put(s, list);
  return list;
}

/// 통합 정류장의 모든 도시 데이터에서 도착 정보를 모아 노선별로 정리한다.
Future<List<RouteArrivals>> loadArrivals(TagoClient api, MergedStop stop) async {
  final results = await Future.wait(stop.members.map((m) => fetchStopArrivals(api, m)));
  return groupArrivals(results.expand((e) => e));
}

/// 곧 열 것 같은 정류장(검색 결과 맨 위, 가장 가까운 곳)을 미리 받아 둔다.
/// 누르면 [ArrivalCache]에서 바로 보인다.
void prefetchArrivals(TagoClient api, Iterable<MergedStop> stops) {
  for (final m in stops.expand((s) => s.members)) {
    if (ArrivalCache.get(m) != null || !_prefetching.add(m.nodeId)) continue;
    StopRoutesCache.load(api, m).ignore();
    fetchStopArrivals(api, m)
        .then((_) {}, onError: (_) {}) // 실패하면 열 때 다시 받는다
        .whenComplete(() => _prefetching.remove(m.nodeId));
  }
}

final _prefetching = <String>{};

List<RouteArrivals> groupArrivals(Iterable<Arrival> arrivals) {
  final byRoute = <String, List<Arrival>>{};
  for (final a in arrivals) {
    byRoute.putIfAbsent('${a.cityCode}:${a.routeId}', () => []).add(a);
  }
  // 두 도시 데이터에 같은 노선이 있으면 버스가 더 많이 나온 쪽만
  final shared = <String, List<Arrival>>{};
  for (final l in byRoute.values) {
    final id = sharedRouteId(l.first.routeId);
    if (l.length > (shared[id]?.length ?? 0)) shared[id] = l;
  }
  return shared.values.map((l) {
    l.sort((a, b) => a.arrTimeSec.compareTo(b.arrTimeSec));
    return RouteArrivals(l);
  }).toList()
    ..sort((a, b) => a.first.arrTimeSec.compareTo(b.first.arrTimeSec));
}
