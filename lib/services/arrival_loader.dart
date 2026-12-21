import '../api/tago_client.dart';
import '../models/models.dart';

/// 한 노선에 대한 도착 예정 버스들 (가까운 순)
class RouteArrivals {
  final List<Arrival> all;
  RouteArrivals(this.all);
  Arrival get first => all.first;
  Arrival? get second => all.length > 1 ? all[1] : null;
}

/// 통합 정류장의 모든 도시 데이터에서 도착 정보를 모아 노선별로 정리한다.
Future<List<RouteArrivals>> loadArrivals(TagoClient api, MergedStop stop) async {
  final results = await Future.wait(stop.members.map((m) => api.arrivals(m.cityCode, m.nodeId)));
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
