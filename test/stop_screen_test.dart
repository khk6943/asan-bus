import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/stop_screen.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// 실제 1117번 정류장에 서는 노선 (서버 답, 2026-12-22)
const routes = [
  {'routeid': 'ASB288000238', 'routeno': 240, 'routetp': '간선버스', 'startnodenm': '성환터미널', 'endnodenm': '아산시평생학습관'},
  {'routeid': 'ASB288000235', 'routeno': 220, 'routetp': '간선버스', 'startnodenm': '성환터미널', 'endnodenm': '신휴3리구부엉골'},
];

Future<void> open(WidgetTester tester, String nodeId, List<Map<String, dynamic>> arrivals) async {
  final stop = StopRef(cityCode: '34040', nodeId: nodeId, nodeNo: '1117', name: '쌍용초등학교 입구', lat: 36.9, lng: 127.1);
  searchIndex.setForTest([
    stop
  ], const [
    BusRoute(cityCode: '34040', routeId: 'ASB288000235', routeNo: '220', firstBus: '0640', lastBus: '2010'),
  ]);
  final api = TagoClient(
    base: 'https://s.example',
    httpClient: MockClient((req) async {
      final items = req.url.path.endsWith('stop-routes') ? routes : arrivals;
      return http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items})), 200);
    }),
  );
  await tester.pumpWidget(MaterialApp(home: StopScreen(stop: MergedStop([stop]), api: api)));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('오는 버스가 없어도 정류장의 모든 노선을 번호 순으로 보여준다', (tester) async {
    await open(tester, 'T1', []);
    expect(find.text('지금 오는 버스 없음'), findsNWidgets(2));
    expect(find.text('성환터미널 → 신휴3리구부엉골'), findsOneWidget);
    expect(find.text('기점 출발 첫차 06:40 · 막차 20:10'), findsOneWidget);
    expect(tester.getTopLeft(find.text('220')).dy, lessThan(tester.getTopLeft(find.text('240')).dy));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('오는 버스가 맨 위, 나머지 노선은 아래', (tester) async {
    await open(tester, 'T2', [
      {'routeid': 'ASB288000238', 'routeno': 240, 'routetp': '간선버스', 'arrtime': 300, 'arrprevstationcnt': 4, 'vehicletp': '일반차량'}
    ]);
    expect(find.text('240'), findsOneWidget);
    expect(find.text('4정류장 전'), findsOneWidget);
    expect(find.text('지금 오는 버스 없음'), findsOneWidget);
    expect(tester.getTopLeft(find.text('240')).dy, lessThan(tester.getTopLeft(find.text('220')).dy));
    await tester.pumpWidget(const SizedBox());
  });
}
