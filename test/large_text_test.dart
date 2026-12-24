import 'dart:convert';
import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/main.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/route_screen.dart';
import 'package:asan_bus/screens/search_screen.dart';
import 'package:asan_bus/screens/stop_screen.dart';
import 'package:asan_bus/screens/favorites_screen.dart';
import 'package:asan_bus/screens/timetable_screen.dart';
import 'package:asan_bus/services/favorites.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:asan_bus/services/timetables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const s = StopRef(cityCode: '34040', nodeId: 'ASB1', nodeNo: '1117', name: '쌍용초등학교 입구', lat: 36.9, lng: 127.1);
const s2 = StopRef(cityCode: '34010', nodeId: 'CAB1', nodeNo: '2327', name: '쌍용초등학교 입구', lat: 36.9, lng: 127.1);
final arr = [
  for (final (i, n) in ['1000', '순환5', '심야1', '99-1', '12'].indexed)
    for (final k in [1, 2])
      {'routeid': 'ASB28800010$i', 'routeno': n, 'routetp': '간선버스', 'arrtime': 900 * k + 700 * i, 'arrprevstationcnt': 12 * k, 'vehicletp': '저상버스'}
];
final routes = [
  for (final (i, n) in ['1000', '순환5', '심야1', '99-1', '12', '240'].indexed)
    {'routeid': 'ASB28800010$i', 'routeno': n, 'routetp': '간선버스', 'startnodenm': '아산시평생학습관 건너', 'endnodenm': '신휴3리구부엉골', 'startvehicletime': '0640', 'endvehicletime': 2120, 'intervaltime': 20}
];
/// 작은 폰에서 글자를 크게 써도 글자가 화면 밖으로 잘리지 않는지. 넘치면 시험이 저절로 실패한다.
void main() {
  final api = TagoClient(base: 'https://s.example', httpClient: MockClient((req) async {
    final p = req.url.path;
    final items = p.endsWith('arrivals') ? arr : p.endsWith('stop-routes') ? routes : p.endsWith('/route') ? [routes.first]
      : p.endsWith('route-stops') ? [for (var i = 1; i < 30; i++) {'nodeid': 'ASB$i', 'nodenm': '아산시평생학습관 건너', 'nodeno': 1000 + i, 'gpslati': 36.8, 'gpslong': 127.0 + i / 1000, 'nodeord': i}]
      : p.endsWith('buses') ? [{'vehicleno': '충남70자1523', 'nodeord': 1, 'gpslati': 36.8, 'gpslong': 127.0}, {'vehicleno': '충남70자1234', 'nodeord': 3, 'gpslati': 36.8, 'gpslong': 127.0}] : <Object>[];
    return http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items})), 200);
  }));
  final broken = TagoClient(base: 'https://s.example', httpClient: MockClient((_) async => http.Response('', 502)));
  for (final w in [320.0, 360.0]) {
    for (final scale in [1.0, 1.3, 1.6]) {
      for (final name in ['fav', 'stop', 'route', 'route-fail', 'table', 'search']) {
          testWidgets('$name w$w x$scale', (tester) async {
          tester.view.physicalSize = Size(w, 720);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          SharedPreferences.setMockInitialValues({});
          await favorites.load();
          if (name == 'fav') { await favorites.toggleStop(const MergedStop([s, s2])); await favorites.toggleRoute(BusRoute.fromTago(routes.first, '34040')); }
          searchIndex.setForTest([s, s2], [for (final r in routes) BusRoute.fromTago(r, '34040')]);
          final table = Timetable(routeId: 'ASB288000105', start: '아산시평생학습관 건너', checked: '2026-12-22', times: const ['06:40', '09:00', '21:20'], weekdayOnly: const {'09:00'});
          timetables.setForTest([table]);
          final r = BusRoute.fromTago(routes.last, '34040');
          final page = switch (name) {
            'fav' => Scaffold(body: FavoritesScreen(api: api)),
            'stop' => StopScreen(stop: const MergedStop([s, s2]), api: api),
            'route' => RouteScreen(route: r, api: api, highlightNodeIds: const {'ASB1'}),
            'route-fail' => RouteScreen(route: r, api: broken, highlightNodeIds: const {'ASB1'}),
            'table' => TimetableScreen(route: r, table: table),
            _ => SearchScreen(api: api),
          };
          await tester.pumpWidget(MaterialApp(theme: buildLightTheme(), home: page));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));
          if (name == 'route-fail') await tester.pump(const Duration(seconds: 2)); // 다시 물어도 못 받은 뒤
          if (name == 'search') { await tester.enterText(find.byType(TextField), '1'); await tester.pump(const Duration(seconds: 1)); }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
        });
      }
    }
  }
}
