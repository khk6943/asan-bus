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

Future<List<Arrival>> fetchStopArrivals(TagoClient api, StopRef s) async {
  final list = await api.arrivals(s.cityCode, s.nodeId);
  ArrivalCache.put(s, list);
  return list;
}

/// 통합 정류장의 모든 도시 데이터에서 도착 정보를 모아 노선별로 정리한다.
Future<List<RouteArrivals>> loadArrivals(TagoClient api, MergedStop stop) async {
  final results = await Future.wait(stop.members.map((m) => fetchStopArrivals(api, m)));
  return groupArrivals(results.expand((e) => e));
}

List<RouteArrivals> groupArrivals(Iterable<Arrival> arrivals) {
  final byRoute = <String, List<Arrival>>{};
  for (final a in arrivals) {
    byRoute.putIfAbsent('${a.cityCode}:${a.routeId}', () => []).add(a);
  }
  return byRoute.values.map((l) {
    l.sort((a, b) => a.arrTimeSec.compareTo(b.arrTimeSec));
    return RouteArrivals(l);
  }).toList()
    ..sort((a, b) => a.first.arrTimeSec.compareTo(b.first.arrTimeSec));
}
