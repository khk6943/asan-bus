import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('결과 없음은 빈 목록', () {
    const body =
        '{"response":{"header":{"resultCode":"00","resultMsg":"NORMAL SERVICE."},"body":{"items":"","numOfRows":5,"pageNo":1,"totalCount":0}}}';
    expect(TagoClient.parseItems(body), isEmpty);
  });

  test('결과가 하나면 객체로 와도 목록으로', () {
    const body =
        '{"response":{"header":{"resultCode":"00"},"body":{"items":{"item":{"endnodenm":"호서대학교종점 건너","endvehicletime":2100,"routeid":"ASB288001027","routeno":1000,"routetp":"간선버스","startnodenm":"탕정면사무소 지중해마을","startvehicletime":"0700"}}}}}';
    final items = TagoClient.parseItems(body);
    expect(items, hasLength(1));
    final r = BusRoute.fromTago(items.first, '34040');
    expect(r.routeNo, '1000');
    expect(r.firstBus, '0700');
    expect(r.lastBus, '2100');
  });

  test('도착 정보와 저상버스', () {
    const body =
        '{"response":{"header":{"resultCode":"00"},"body":{"items":{"item":[{"arrprevstationcnt":11,"arrtime":1368,"nodeid":"CAB285002022","nodenm":"천안아산역","routeid":"CAB285000310","routeno":90,"routetp":"일반버스","vehicletp":"저상버스"},{"arrprevstationcnt":3,"arrtime":562,"routeid":"CAB285000016","routeno":20,"routetp":"일반버스","vehicletp":"일반차량"}]}}}}';
    final a = TagoClient.parseItems(body).map((j) => Arrival.fromTago(j, '34010')).toList();
    expect(a[0].lowFloor, isTrue);
    expect(a[0].routeNo, '90');
    expect(a[1].lowFloor, isFalse);
    expect(a[1].arrTimeSec, 562);
  });

  test('키 오류는 알기 쉬운 메시지', () {
    const body =
        '{"OpenAPI_ServiceResponse":{"cmmMsgHeader":{"errMsg":"SERVICE_KEY_IS_NOT_REGISTERED_ERROR","returnReasonCode":"30"}}}';
    expect(() => TagoClient.parseItems(body), throwsA(isA<TagoException>()));
  });
}
