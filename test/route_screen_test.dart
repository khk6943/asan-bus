import 'dart:async';
import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/route_screen.dart';
import 'package:asan_bus/screens/timetable_screen.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:asan_bus/services/timetables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const route = BusRoute(
    cityCode: '34040', routeId: 'ASB288000002', routeNo: '100', routeType: '간선버스', startStop: '신인2통 방죽안', endStop: '송악환승센터');

Future<void> open(WidgetTester tester,
    {BusRoute shown = route, List<Map<String, dynamic>>? buses, List<Map<String, dynamic>>? otherCityBuses, Map<String, Future<void>> slow = const {}}) async {
  final api = TagoClient(
    base: 'https://s.example',
    httpClient: MockClient((req) async {
      await slow[req.url.path.split('/').last];
      final items = switch (req.url.path.split('/').last) {
        'route-stops' => [
            for (var i = 1; i <= 5; i++)
              {'nodeid': 'N$i', 'nodenm': '정류장 $i', 'nodeord': i, 'gpslati': 36.7 + i / 1000, 'gpslong': 127.0}
          ],
        'buses' => req.url.queryParameters['city'] == '34040' ? buses : otherCityBuses,
        _ => const <Map<String, dynamic>>[],
      };
      if (items == null) return http.Response('', 502);
      return http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items})), 200);
    }),
  );
  await tester.pumpWidget(MaterialApp(home: RouteScreen(route: shown, api: api, highlightNodeIds: const {'N3'})));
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
    expect(find.text('첫차 06:30 · 막차 19:55  (기점 출발)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('내 정류장으로 오는 버스가 있으면 보여주지 않는다', (tester) async {
    await open(tester, buses: [bus(2)]);
    expect(card, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('기점에 서 있는 버스는 운행 중이 아니라 출발 대기로 보여준다', (tester) async {
    await open(tester, buses: [bus(1)]);
    expect(card, findsOneWidget);
    expect(find.text('0대 운행중 · 1대 대기'), findsOneWidget);
    expect(find.textContaining('1234'), findsOneWidget); // 목록에는 그대로 보인다
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('떠날 시각이 막 지났으면 기점 가까이에 있을 때만 출발 대기', (tester) async {
    koreaNow = () => DateTime.utc(2026, 12, 22, 18, 57);
    final late = find.text('출발 대기 : 18시 55분');
    await open(tester, buses: [{...bus(1), 'gpslati': 36.701}]); // 첫 정류장 자리
    expect(late, findsOneWidget);
    expect(find.text('다음 출발 18시 55분'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, buses: [{...bus(1), 'gpslati': 36.7035}]); // 떠나서 달리는 중
    expect(late, findsNothing);
    expect(card, findsNothing);
    expect(find.text('1대 운행중'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('앞차가 막 떠났으면 기점의 버스는 그다음 차', (tester) async {
    koreaNow = () => DateTime.utc(2026, 12, 22, 18, 57);
    await open(tester, buses: [{...bus(1), 'gpslati': 36.701}, bus(4)]);
    expect(card, findsOneWidget);
    expect(find.text('1대 운행중 · 1대 대기'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('버스가 모두 내 정류장을 지났으면 보여준다', (tester) async {
    await open(tester, buses: [bus(5)]);
    expect(card, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('두 도시를 다니는 노선은 두 도시의 버스를 모두 보여준다', (tester) async {
    addTearDown(() => searchIndex.setForTest(const [], const []));
    searchIndex.setForTest(const [], const [route, BusRoute(cityCode: '34010', routeId: 'CAB288000002', routeNo: '100')]);
    await open(tester, buses: [], otherCityBuses: [bus(2)]);
    expect(find.text('1대 운행중'), findsOneWidget);
    expect(find.text('1234'), findsOneWidget);
    expect(card, findsNothing); // 천안 버스가 오고 있다
    await tester.pumpWidget(const SizedBox());
  });

  // 위쪽 노선 정보에 늘 있는 줄
  final next = find.text('다음 출발 19시 55분');

  testWidgets('운행 중일 수 있으면 확인하기 전에는 출발 대기를 띄우지 않는다', (tester) async {
    final located = Completer<void>(), listed = Completer<void>();
    await open(tester, buses: [bus(2)], slow: {'buses': located.future, 'route-stops': listed.future});
    expect(card, findsNothing);
    expect(next, findsOneWidget); // 다음 출발 시각은 기다리지 않고 보인다
    located.complete();
    await tester.pump(const Duration(milliseconds: 100));
    expect(card, findsNothing); // 버스가 내 정류장을 지났는지 아직 모른다
    listed.complete();
    await tester.pump(const Duration(milliseconds: 100));
    expect(card, findsNothing);
    expect(next, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('오는 버스가 없으면 정류장 목록을 기다리지 않고 출발 대기를 띄운다', (tester) async {
    final listed = Completer<void>();
    await open(tester, buses: [], slow: {'route-stops': listed.future});
    expect(card, findsOneWidget);
    listed.complete();
    await tester.pump(const Duration(milliseconds: 100));
    expect(card, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('첫차 전처럼 달리는 버스가 있을 수 없으면 바로 출발 대기를 띄운다', (tester) async {
    koreaNow = () => DateTime.utc(2026, 12, 22, 5, 30);
    final located = Completer<void>();
    await open(tester, buses: [], slow: {'buses': located.future});
    expect(find.text('출발 대기 : 06시 30분'), findsOneWidget);
    located.complete();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('출발 대기 : 06시 30분'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('버스 위치를 받지 못했으면 출발 대기라고 하지 않는다', (tester) async {
    await open(tester);
    expect(card, findsNothing);
    await tester.pump(TagoClient.retryDelay); // 한 번 더 물어도 못 받은 뒤에도
    await tester.pump(const Duration(milliseconds: 100));
    expect(card, findsNothing);
    expect(next, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('운행시간표 버튼을 누르면 하루 전체 출발 시각이 나온다', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, buses: [bus(2)]);
    await tester.tap(find.text('운행시간표'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('100 운행시간표'), findsOneWidget);
    expect(find.text('하루 3번 · 12월 22일 기준 시간표'), findsOneWidget);
    for (final t in ['06:30', '18:55', '19:55']) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text('평일'), findsNothing); // 매일 같으면 나누지 않는다
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('시간표가 없는 노선에는 버튼이 없다', (tester) async {
    timetables.setForTest(const []);
    await open(tester, buses: []);
    expect(find.text('반대 방향'), findsOneWidget);
    expect(find.text('운행시간표'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('배차간격은 시간표가 없는 천안 노선에만 보여준다', (tester) async {
    const cheonan = BusRoute(
        cityCode: '34010', routeId: 'CAB288000002', routeNo: '900', routeType: '일반버스', startStop: '종합터미널', endStop: '고속버스터미널', intervalMin: 30);
    await open(tester, shown: cheonan, buses: [], otherCityBuses: []);
    expect(find.text('운행시간표'), findsOneWidget);
    expect(find.textContaining('배차간격'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    timetables.setForTest(const []);
    await open(tester, shown: cheonan, buses: [], otherCityBuses: []);
    expect(find.text('배차간격 약 30분'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('평일과 쉬는 날 시간표를 나눠 보여준다', (tester) async {
    const table = Timetable(
      routeId: 'ASB288000002',
      start: '신인2통 방죽안',
      checked: '2026-12-22',
      times: ['06:30', '07:30', '19:55'],
      weekdayOnly: {'06:30', '07:30'},
      schoolOnly: {'07:30'},
    );
    await tester.pumpWidget(const MaterialApp(home: TimetableScreen(route: route, table: table)));
    expect(find.text('06:30'), findsOneWidget); // 12월 22일은 화요일
    expect(find.text('07:30*'), findsOneWidget);
    await tester.tap(find.text('토·일·공휴일'));
    await tester.pumpAndSettle();
    expect(find.text('06:30'), findsNothing);
    expect(find.text('07:30*'), findsNothing);
    expect(find.text('19:55'), findsOneWidget);
  });
}
