import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/services/arrival_loader.dart';
import 'package:flutter_test/flutter_test.dart';

Arrival a(String city, String id, String no, int sec) => Arrival(
    cityCode: city, routeId: id, routeNo: no, routeType: '', arrTimeSec: sec, stopsAway: 3, lowFloor: false);

void main() {
  test('두 도시 데이터에 같은 노선이 있으면 한 번만 보여준다', () {
    final list = groupArrivals([
      a('34040', 'ASB285000244', '900', 540),
      a('34010', 'CAB285000244', '900', 540),
      a('34010', 'CAB285000244', '900', 1500),
      a('34040', 'ASB288000238', '240', 300),
    ]);
    expect(list.map((r) => r.first.routeNo), ['240', '900']);
    expect(list.last.second!.arrTimeSec, 1500);

    const routes = [
      BusRoute(cityCode: '34040', routeId: 'ASB285000244', routeNo: '900'),
      BusRoute(cityCode: '34010', routeId: 'CAB285000244', routeNo: '900'),
      BusRoute(cityCode: '34040', routeId: 'ASB285000001', routeNo: '1'),
      BusRoute(cityCode: '34010', routeId: 'CAB285000001', routeNo: '1'),
      BusRoute(cityCode: '34040', routeId: 'ASB288000235', routeNo: '220'),
    ];
    expect(waitingRoutes(routes, list).map((r) => r.routeNo), ['1', '220']);
  });
}
