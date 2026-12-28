import 'dart:async';
import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/stop_screen.dart';
import 'package:asan_bus/services/arrival_loader.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:asan_bus/services/timetables.dart';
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
      final items = req.url.path.endsWith('stop-routes')
          ? routes
          : req.url.path.endsWith('timetables')
              ? const <Map<String, dynamic>>[]
              : arrivals;
      return http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items})), 200);
    }),
  );
  await tester.pumpWidget(MaterialApp(home: StopScreen(stop: MergedStop([stop]), api: api)));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  tearDown(() {
    timetables.setForTest(const []);
    koreaNow = realKoreaNow;
  });

  testWidgets('오는 버스가 없으면 다음 출발 대기 시각을 보여준다', (tester) async {
    timetables.setForTest(const [
      Timetable(routeId: 'ASB288000235', start: '성환터미널', checked: '2026-12-22', times: ['09:40', '13:40', '17:40', '21:20']),
    ]);
    koreaNow = () => DateTime.utc(2026, 12, 22, 12, 45);
    await open(tester, 'T3', []);
    expect(find.text('13시 40분 출발 대기'), findsOneWidget);
    expect(find.text('12월 22일 기준 시간표'), findsOneWidget);
    expect(find.text('지금 오는 버스 없음'), findsOneWidget); // 시간표가 없는 240번

    // 방금 떠난 버스가 있으면 함께 알려준다
    koreaNow = () => DateTime.utc(2026, 12, 22, 13, 50);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('17시 40분 출발 대기'), findsOneWidget);
    expect(find.text('앞차 13:40 출발 · 12월 22일 기준 시간표'), findsOneWidget);

    koreaNow = () => DateTime.utc(2026, 12, 22, 23, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('내일 09시 40분 출발 대기'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('도착 정보를 받기 전에는 출발 대기라고 하지 않고 다음 출발만 작게 알려준다', (tester) async {
    timetables.setForTest(const [
      Timetable(routeId: 'ASB288000238', start: '성환터미널', checked: '2026-12-22', times: ['08:50', '10:40']),
    ]);
    koreaNow = () => DateTime.utc(2026, 12, 24, 9, 45);
    const stop = StopRef(cityCode: '34040', nodeId: 'T13', nodeNo: '1', name: '정류장', lat: 36.8, lng: 127.1);
    searchIndex.setForTest(const [stop], const []);
    final arrived = Completer<void>();
    final api = TagoClient(
      base: 'https://s.example',
      httpClient: MockClient((req) async {
        final isRoutes = req.url.path.endsWith('stop-routes');
        if (!isRoutes) await arrived.future;
        return http.Response.bytes(
            utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': isRoutes ? routes : const []})), 200);
      }),
    );
    await tester.pumpWidget(MaterialApp(home: StopScreen(stop: const MergedStop([stop]), api: api)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('다음 출발 10시 40분 · 앞차 08:50 출발 · 12월 22일 기준 시간표'), findsOneWidget);
    expect(find.text('도착 정보 확인 중…'), findsNWidgets(2)); // 240번, 시간표가 없는 220번
    expect(find.textContaining('출발 대기'), findsNothing);
    // 첫차 전이면 달리는 버스가 있을 수 없으니 바로 알려준다
    koreaNow = () => DateTime.utc(2026, 12, 24, 6, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('08시 50분 출발 대기'), findsOneWidget);
    koreaNow = () => DateTime.utc(2026, 12, 24, 9, 45);
    arrived.complete();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('10시 40분 출발 대기'), findsOneWidget);
    expect(find.text('도착 정보 확인 중…'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('오는 버스가 없어도 정류장의 모든 노선을 번호 순으로 보여준다', (tester) async {
    await open(tester, 'T1', []);
    expect(find.text('지금 오는 버스 없음'), findsNWidgets(2));
    expect(find.text('성환터미널 → 신휴3리구부엉골'), findsOneWidget);
    expect(find.text('기점 첫차 06:40 · 막차 20:10'), findsOneWidget);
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

  testWidgets('"곧 도착" 대수는 목록에 "곧 도착"으로 보이는 버스 수와 같다', (tester) async {
    await open(tester, 'T11', [
      {'routeid': 'ASB288000238', 'routeno': 240, 'routetp': '간선버스', 'arrtime': 40, 'arrprevstationcnt': 1, 'vehicletp': ''},
      {'routeid': 'ASB288000235', 'routeno': 220, 'routetp': '간선버스', 'arrtime': 150, 'arrprevstationcnt': 2, 'vehicletp': ''},
    ]);
    expect(find.text('곧 도착'), findsOneWidget);
    expect(find.text('2분'), findsOneWidget);
    expect(find.text('곧 도착 1대'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('시간을 믿을 수 없는 버스는 몇 정류장 전인지만 보여주고 뒤에 둔다', (tester) async {
    await open(tester, 'T12', [
      {'routeid': 'ASB288000238', 'routeno': 240, 'routetp': '간선버스', 'arrtime': 787, 'arrprevstationcnt': 25, 'vehicletp': '', 'notime': 1},
      {'routeid': 'ASB288000235', 'routeno': 220, 'routetp': '간선버스', 'arrtime': 900, 'arrprevstationcnt': 9, 'vehicletp': ''},
    ]);
    expect(find.text('시간 확인 중'), findsOneWidget);
    expect(find.text('25정류장 전'), findsOneWidget);
    expect(find.text('13분'), findsNothing);
    expect(tester.getTopLeft(find.text('220')).dy, lessThan(tester.getTopLeft(find.text('240')).dy));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('도착 정보를 못 받으면 5초쯤 뒤에 스스로 다시 받는다', (tester) async {
    var broken = true;
    const stop = StopRef(cityCode: '34010', nodeId: 'T9', nodeNo: '2327', name: '코스트코', lat: 36.8, lng: 127.1);
    searchIndex.setForTest(const [stop], const []);
    final api = TagoClient(
      base: 'https://s.example',
      httpClient: MockClient((req) async => broken
          ? http.Response('{"error":"x"}', 502)
          : http.Response.bytes(
              utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': req.url.path.endsWith('stop-routes') ? routes : []})), 200)),
    );
    await tester.pumpWidget(MaterialApp(home: StopScreen(stop: const MergedStop([stop]), api: api)));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('공공데이터 서버가 바빠요'), findsOneWidget);
    broken = false;
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('공공데이터 서버가 바빠요'), findsNothing);
    expect(find.text('240'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('새 정보를 기다리는 동안 직전 정보를 몇 초 전 것인지와 함께 보여준다', (tester) async {
    const stop = StopRef(cityCode: '34040', nodeId: 'T10', nodeNo: '1', name: '정류장', lat: 36.8, lng: 127.1);
    searchIndex.setForTest(const [stop], const []);
    final fresh = Completer<void>();
    http.Response answer(int age, bool stale, List<Object> items) =>
        http.Response.bytes(utf8.encode(jsonEncode({'age': age, 'stale': stale, 'items': items})), 200);
    Map<String, Object> bus(int sec) =>
        {'routeid': 'ASB288000238', 'routeno': 240, 'routetp': '간선버스', 'arrtime': sec, 'arrprevstationcnt': 4, 'vehicletp': ''};
    final api = TagoClient(
      base: 'https://s.example',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('stop-routes')) return answer(0, false, routes);
        if (!req.url.queryParameters.containsKey('wait')) return answer(70, true, [bus(400)]);
        await fresh.future;
        return answer(0, false, [bus(700)]);
      }),
    );
    await tester.pumpWidget(MaterialApp(home: StopScreen(stop: const MergedStop([stop]), api: api)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1분 10초 전 정보 · 새로 받는 중…'), findsOneWidget);
    expect(find.text('5분'), findsOneWidget); // 400초 - 70초
    fresh.complete();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('방금 받은 정보'), findsOneWidget);
    expect(find.text('11분'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('종합터미널: 900번 종점이 아산·천안 데이터에 다른 정류장으로 적혀 있다', () {
    const asan = StopRef(cityCode: '34040', nodeId: 'ASB285010125', nodeNo: '2357', name: '종합터미널', lat: 36.81872, lng: 127.15602);
    const twin = StopRef(cityCode: '34010', nodeId: 'CAB285010125', nodeNo: '2357', name: '종합터미널', lat: 36.818722, lng: 127.156019);
    const cheonan = StopRef(cityCode: '34010', nodeId: 'CAB285010014', nodeNo: '2356', name: '종합터미널', lat: 36.818752, lng: 127.156668);
    Map<String, dynamic> bus(String id, int no, int sec) =>
        {'routeid': id, 'routeno': no, 'routetp': '', 'arrtime': sec, 'arrprevstationcnt': sec ~/ 60, 'vehicletp': ''};
    final arrivals = {
      'ASB285010125': [bus('ASB285000245', 900, 900)],
      'CAB285010014': [bus('CAB285000245', 900, 300), bus('CAB285000099', 600, 420)],
    };
    const stopRoutes = {
      'ASB285010125': [{'routeid': 'ASB285000245', 'routeno': 900}, {'routeid': 'ASB285000249', 'routeno': 910}],
      'CAB285010014': [{'routeid': 'CAB285000245', 'routeno': 900}, {'routeid': 'CAB285000249', 'routeno': 910}, {'routeid': 'CAB285000099', 'routeno': 600}],
    };
    Future<void> show(WidgetTester tester, List<StopRef> members, {String? broken}) async {
      ArrivalCache.clearForTest();
      searchIndex.setForTest(const [asan, twin, cheonan], const []);
      final api = TagoClient(
        base: 'https://s.example',
        httpClient: MockClient((req) async {
          final node = req.url.queryParameters['node'];
          if (req.url.path.endsWith('arrivals') && node == broken) return http.Response('{"error":"x"}', 502);
          final items = req.url.path.endsWith('stop-routes') ? stopRoutes[node] : arrivals[node];
          return http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items ?? []})), 200);
        }),
      );
      await tester.pumpWidget(MaterialApp(home: StopScreen(stop: MergedStop(members), api: api)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('어느 쪽을 열어도 두 회사의 900번이 함께 나온다', (tester) async {
      for (final members in [[asan, twin], [cheonan]]) {
        await show(tester, members);
        expect(find.text('900'), findsOneWidget);
        expect(find.text('5분'), findsOneWidget); // 천안 회사 버스
        expect(find.textContaining('15분'), findsOneWidget); // 아산 회사 버스
        expect(find.text('910'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('다른 정류장에 서는 노선은 섞이지 않는다', (tester) async {
      await show(tester, [asan, twin]);
      expect(find.text('600'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await show(tester, [cheonan]);
      expect(find.text('600'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('한쪽을 못 받았으면 910번에 오는 버스가 없다고 하지 않는다', (tester) async {
      await show(tester, [asan, twin], broken: 'CAB285010014');
      expect(find.text('910'), findsOneWidget);
      expect(find.text('지금 오는 버스 없음'), findsNothing);
      await tester.pump(const Duration(seconds: 3)); // 다시 묻기가 끝날 때까지
      expect(find.text('지금 오는 버스 없음'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
