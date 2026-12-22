import 'dart:async';
import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _ok =
    '{"response":{"header":{"resultCode":"00"},"body":{"items":{"item":[{"arrprevstationcnt":3,"arrtime":562,"routeid":"R1","routeno":20,"routetp":"일반버스","vehicletp":"일반차량"}]}}}}';

void main() {
  test('첫 요청이 늦으면 하나 더 보내서 먼저 온 답을 쓴다', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      if (calls == 1) await Future.delayed(const Duration(seconds: 7)); // 느린 서버
      return http.Response.bytes(utf8.encode(_ok), 200);
    });
    final api = TagoClient(httpClient: client, apiKey: () => 'k');
    final sw = Stopwatch()..start();
    final list = await api.arrivals('34040', 'N1');
    expect(list.single.routeNo, '20');
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    expect(calls, 2);
  });

  test('빈 응답·연결 끊김은 바로 다시 시도', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      if (calls == 1) return http.Response('', 200);
      if (calls == 2) throw http.ClientException('Connection reset by peer');
      return http.Response.bytes(utf8.encode(_ok), 200);
    });
    final api = TagoClient(httpClient: client, apiKey: () => 'k');
    final sw = Stopwatch()..start();
    expect(await api.arrivals('34040', 'N1'), hasLength(1));
    expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
    expect(calls, 3);
  });

  test('키 오류는 다시 시도하지 않는다', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      return http.Response.bytes(
          '{"OpenAPI_ServiceResponse":{"cmmMsgHeader":{"returnReasonCode":"30"}}}'.codeUnits, 200);
    });
    final api = TagoClient(httpClient: client, apiKey: () => 'k');
    await expectLater(api.arrivals('34040', 'N1'), throwsA(isA<TagoException>()));
    await Future.delayed(const Duration(milliseconds: 2500));
    expect(calls, 1);
  });
}
