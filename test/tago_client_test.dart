import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String reply(int age, bool stale, List<Map<String, dynamic>> items) =>
    jsonEncode({'age': age, 'stale': stale, 'items': items});

const bus20 = {'routeid': 'R1', 'routeno': 20, 'routetp': '일반버스', 'arrtime': 562, 'arrprevstationcnt': 3, 'vehicletp': '저상버스'};

TagoClient client(Future<http.Response> Function(http.Request) handler) =>
    TagoClient(httpClient: MockClient(handler), base: 'https://s.example');

http.Response ok(String body) => http.Response.bytes(utf8.encode(body), 200);

void main() {
  test('도착 정보: 서버에 있던 시간만큼 줄이고, 이미 지나간 버스는 뺀다', () async {
    late Uri asked;
    final api = client((req) async {
      asked = req.url;
      return ok(reply(12, false, [bus20, {...bus20, 'arrtime': -30}]));
    });
    final list = (await api.arrivals('34040', 'N1')).arrivals;
    expect(asked.toString(), 'https://s.example/v1/arrivals?city=34040&node=N1');
    expect(list.single.routeNo, '20');
    expect(list.single.arrTimeSec, 550);
    expect(list.single.lowFloor, isTrue);
  });

  test('오래된 정보는 먼저 보여주고 새 정보를 기다린다', () async {
    final api = client((req) async => req.url.queryParameters['wait'] == '1'
        ? ok(reply(0, false, [{...bus20, 'arrtime': 480}]))
        : ok(reply(60, true, [bus20])));
    ArrivalSnapshot? early;
    final list = await api.arrivals('34040', 'N1', onStale: (l) => early = l);
    expect(early!.arrivals.single.arrTimeSec, 502);
    expect(list.arrivals.single.arrTimeSec, 480);
    expect(early!.age.inSeconds, 60);
    expect(list.age.inSeconds, 0);
  });

  test('새 정보를 못 받으면 오래된 정보라도 준다', () async {
    final api = client((req) async => req.url.queryParameters.containsKey('wait')
        ? http.Response('{"error":"x"}', 502)
        : ok(reply(60, true, [bus20])));
    expect((await api.arrivals('34040', 'N1')).arrivals, hasLength(1));
  });

  test('연결이 끊기면 한 번 더 묻는다', () async {
    var calls = 0;
    final api = client((req) async {
      if (++calls == 1) throw http.ClientException('Connection reset by peer');
      return ok(reply(0, false, []));
    });
    expect((await api.arrivals('34040', 'N1')).arrivals, isEmpty);
    expect(calls, 2);
  });

  test('서버가 한 번 못 받았다고 하면 스스로 다시 묻는다', () async {
    var calls = 0;
    final api = client((_) async => ++calls == 1 ? http.Response('{"error":"x"}', 502) : ok(reply(0, false, [bus20])));
    expect((await api.arrivals('34040', 'N1')).arrivals, hasLength(1));
    expect(calls, 2);
  });

  test('서버 오류는 알기 쉬운 메시지', () async {
    final api = client((_) async => http.Response('{"error":"x"}', 502));
    await expectLater(api.arrivals('34040', 'N1'), throwsA(isA<TagoException>()));
  });

  test('노선 정보의 첫차·막차', () async {
    final api = client((_) async => ok(reply(0, false, [
          {'routeid': 'R', 'routeno': 1000, 'startvehicletime': '0700', 'endvehicletime': 2100}
        ])));
    final r = await api.routeInfo('34040', 'RRR');
    expect(r!.routeNo, '1000');
    expect(r.firstBus, '0700');
    expect(r.lastBus, '2100');
  });
}
