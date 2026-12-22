import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/route_screen.dart';
import 'package:asan_bus/services/timetables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const route = BusRoute(
    cityCode: '34040', routeId: 'ASB288000002', routeNo: '100', routeType: '간선버스', startStop: '신인2통 방죽안', endStop: '송악환승센터');

Future<void> open(WidgetTester tester, {List<Map<String, dynamic>>? buses}) async {
  final api = TagoClient(
    base: 'https://s.example',
    httpClient: MockClient((req) async {
      final items = switch (req.url.path.split('/').last) {
        'route-stops' => [
            for (var i = 1; i <= 5; i++)
              {'nodeid': 'N$i', 'nodenm': '정류장 $i', 'nodeord': i, 'gpslati': 36.7 + i / 1000, 'gpslong': 127.0}
          ],
        'buses' => buses,
        _ => const <Map<String, dynamic>>[],
      };
      if (items == null) return http.Response('', 502);
      return http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items})), 200);
    }),
  );
  await tester.pumpWidget(MaterialApp(home: RouteScreen(route: route, api: api, highlightNodeIds: const {'N3'})));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() {
    timetables.setForTest(const [
      Timetable(routeId: 'ASB288000002', start: '신인2통 방죽안', checked: '2026-12-22', times: ['06:30', '18:55', '19:55']),
    ]);
    koreaNow = () => DateTime.utc(2026, 12, 22, 19, 35);
  });
  tearDown(() {
    timetables.setForTest(const []);
    koreaNow = realKoreaNow;
  });
  final card = find.text('출발 대기 : 19시 55분');
  Map<String, dynamic> bus(int order) =>
      {'vehicleno': '1234', 'gpslati': 36.7, 'gpslong': 127.0, 'nodeid': 'N$order', 'nodeord': order};

  testWidgets('운행 중인 버스가 없으면 출발 대기 시각을 크게 보여준다', (tester) async {
    await open(tester, buses: []);
    expect(card, findsOneWidget);
    expect(find.text('신인2통 방죽안'), findsOneWidget);
    expect(find.text('앞차 18:55 출발 · 12월 22일 기준 시간표'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('내 정류장으로 오는 버스가 있으면 보여주지 않는다', (tester) async {
    await open(tester, buses: [bus(2)]);
    expect(card, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('버스가 모두 내 정류장을 지났으면 보여준다', (tester) async {
    await open(tester, buses: [bus(5)]);
    expect(card, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('버스 위치를 받지 못했으면 보여주지 않는다', (tester) async {
    await open(tester);
    expect(card, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
