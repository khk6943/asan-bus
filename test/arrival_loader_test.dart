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

  test('직전 정보는 지난 시간만큼 줄여서 보여주고, 3분이 넘으면 숨긴다', () {
    const stop = StopRef(cityCode: '34010', nodeId: 'OLD', nodeNo: '1', name: 'a', lat: 1, lng: 1);
    ArrivalSnapshot ago(int sec) => ArrivalSnapshot(
        DateTime.now().subtract(Duration(seconds: sec)), [a('34010', 'C1', '7', 300), a('34010', 'C2', '8', 40)]);
    ArrivalCache.put(stop, ago(100));
    final known = knownArrivals(const MergedStop([stop]))!;
    expect(known.list.single.first.arrTimeSec, 200); // 8번은 이미 지나갔다
    expect(formatAge(known.age), '1분 40초 전 정보');
    ArrivalCache.put(stop, ago(181));
    expect(knownArrivals(const MergedStop([stop])), isNull);
  });
}
