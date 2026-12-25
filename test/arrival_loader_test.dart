import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/services/arrival_loader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

  test('두 도시를 다니는 노선은 두 회사 버스를 합쳐서 먼저 오는 버스가 앞에 온다', () {
    final list = groupArrivals([
      a('34010', 'CAB285000244', '900', 1387),
      a('34010', 'CAB285000244', '900', 2400),
      a('34040', 'ASB285000244', '900', 239),
    ]);
    expect(list.single.all.map((x) => x.arrTimeSec), [239, 1387, 2400]);
    expect(list.single.first.cityCode, '34040');
  });

  test('받은 때가 같으면 나중에 온 답을 쓴다 (서버가 지나간 버스를 뺀 답)', () async {
    const stop = StopRef(cityCode: '34010', nodeId: 'SAME', nodeNo: '1', name: 'a', lat: 1, lng: 1);
    var items = [
      {'routeid': 'C1', 'routeno': 7, 'arrtime': 300, 'arrprevstationcnt': 3}
    ];
    final api = TagoClient(
        base: 'https://s.example',
        httpClient: MockClient((_) async => http.Response(jsonEncode({'age': 5, 'stale': false, 'items': items}), 200)));
    ArrivalCache.put(stop, ArrivalSnapshot(DateTime.now().subtract(const Duration(milliseconds: 4500)), [a('34010', 'C1', '7', 300)]));
    items = [];
    await refreshStopArrivals(api, stop);
    expect(ArrivalCache.get(stop)!.arrivals, isEmpty);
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
