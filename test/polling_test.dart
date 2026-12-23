import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/favorites_screen.dart';
import 'package:asan_bus/screens/stop_screen.dart';
import 'package:asan_bus/services/favorites.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

StopRef stop(String city, String id) =>
    StopRef(cityCode: city, nodeId: id, nodeNo: '1', name: '정류장', lat: 36.8, lng: 127.1);

http.Response answer(List<Object> items) =>
    http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items})), 200);

Future<void> wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await favorites.load();
  });

  testWidgets('다른 화면에 가려지거나 앱을 내려 두면 즐겨찾기 도착 정보를 묻지 않는다', (tester) async {
    var asked = 0;
    final api = TagoClient(base: 'https://s.example', httpClient: MockClient((_) async {
      asked++;
      return answer(const []);
    }));
    await favorites.toggleStop(MergedStop([stop('34040', 'P1')]));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FavoritesScreen(api: api))));
    await wait(tester, 41);
    expect(asked, 2); // 처음, 30초 뒤

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute(builder: (_) => const Scaffold()));
    await wait(tester, 100);
    expect(asked, 2);
    nav.pop();
    await wait(tester, 7);
    expect(asked, 3);

    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await wait(tester, 100);
    expect(asked, 3);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await wait(tester, 1);
    expect(asked, 4); // 다시 열면 바로
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('한 도시만 받았으면 못 받은 도시의 노선을 "오는 버스 없음"이라고 하지 않는다', (tester) async {
    searchIndex.setForTest([stop('34040', 'P2A'), stop('34010', 'P2C')], const []);
    final api = TagoClient(base: 'https://s.example', httpClient: MockClient((req) async {
      final cheonan = req.url.queryParameters['city'] == '34010';
      if (req.url.path.endsWith('stop-routes')) {
        return answer([
          {'routeid': cheonan ? 'CAB1' : 'ASB2', 'routeno': cheonan ? 12 : 220, 'routetp': '일반버스'}
        ]);
      }
      return cheonan ? http.Response('{"error":"x"}', 502) : answer(const []);
    }));
    final merged = MergedStop([stop('34040', 'P2A'), stop('34010', 'P2C')]);
    await favorites.toggleStop(merged);
    await tester.pumpWidget(MaterialApp(home: StopScreen(stop: merged, api: api)));
    await wait(tester, 3);
    expect(find.text('지금 오는 버스 없음'), findsOneWidget); // 아산 220
    expect(find.text('도착 정보를 받지 못했어요'), findsOneWidget); // 천안 12

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FavoritesScreen(api: api))));
    await wait(tester, 3);
    expect(find.text('도착 정보를 불러오지 못했어요'), findsOneWidget);
    expect(find.text('지금 오는 버스가 없어요'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
