import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:asan_bus/main.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/favorites_screen.dart';
import 'package:asan_bus/services/arrival_loader.dart';
import 'package:asan_bus/services/favorites.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:asan_bus/services/timetables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_location.dart';

/// 파일을 쓰지 않는 폰. 목록과 시간표를 늘 서버에서 새로 받는다.
class NoFiles extends PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => null;
  @override
  Future<String?> getApplicationCachePath() async => Directory.systemTemp.path;
}

/// 느리고, 자주 실패하고, 빈 답이나 빠진 값도 주는 가짜 서버
class RoughServer {
  RoughServer(this.random);
  final Random random;
  double failing = 0.2;

  static const names = ['온양온천역', '천안아산역', '종합터미널', '아산시평생학습관 건너', '두정역', '호산2리', '신휴3리구부엉골'];

  static List<Map<String, Object?>> stops(String city) => [
        for (var i = 0; i < 40; i++)
          {
            'nodeid': '${city == '34040' ? 'ASB' : 'CAB'}28800${1000 + i}',
            if (i % 9 != 0) 'nodeno': 1000 + i,
            'nodenm': '${names[i % names.length]}${i ~/ names.length}',
            'gpslati': 36.7898 + i * 0.0006,
            'gpslong': 127.0018 + (i % 5) * 0.0006,
          }
      ];

  static List<Map<String, Object?>> routes(String city) => [
        for (final (i, no) in ['900', '10', '순환5', '심야1', '99-1', '1000', '91', '12'].indexed)
          {
            'routeid': i == 0 ? '${city == '34040' ? 'ASB' : 'CAB'}285000245' : '${city == '34040' ? 'ASB288' : 'CAB285'}00020$i',
            'routeno': int.tryParse(no) ?? no,
            'routetp': i.isEven ? '간선버스' : '일반버스',
            'startnodenm': names[i % names.length],
            'endnodenm': names[(i + 2) % names.length],
            if (i != 3) 'startvehicletime': '0640',
            if (i != 3) 'endvehicletime': 2120,
            if (i.isOdd) 'intervaltime': 20,
          }
      ];

  static List<Map<String, Object?>> tables(String city) => [
        for (final r in routes(city).skip(1))
          {
            'routeid': r['routeid'], 'start': r['startnodenm'], 'checked': '2026-12-22',
            'times': r['routeno'] == 91 ? const [] : const ['00:20', '06:40', '09:00', '13:10', '21:20', '23:50'],
            'weekday': const ['09:00'], 'school': const ['09:00'], 'note': '주말·공휴일에는 시간이 다를 수 있어요.',
            'off': const [['2027-01-01', '2027-01-31']],
          }
      ];

  Object _items(String name, String city) {
    int n(int max) => random.nextInt(max);
    if (n(12) == 0) return const [];
    return switch (name) {
      'stops' => stops(city),
      'routes' || 'stop-routes' => routes(city),
      'route' => [routes(city)[n(8)]],
      'route-stops' => [for (final (i, s) in stops(city).take(25).indexed) {...s, 'nodeord': i + 1, 'updowncd': 0}],
      'buses' => [
          for (var i = 0; i < n(6); i++)
            {
              if (n(8) != 0) 'vehicleno': '충남70자${1000 + n(9000)}',
              if (n(8) != 0) 'gpslati': 36.79,
              if (n(8) != 0) 'gpslong': 127.0,
              if (n(8) != 0) 'nodeord': n(3) == 0 ? 1 : n(40),
            }
        ],
      'arrivals' => [
          for (var i = 0; i < n(12); i++)
            {
              ...routes(city)[n(8)],
              if (n(10) != 0) 'arrtime': n(2400),
              if (n(10) != 0) 'arrprevstationcnt': n(30),
              if (n(2) == 0) 'vehicletp': '저상버스',
              if (n(5) == 0) 'notime': 1,
            }
        ],
      'timetables' => tables(city),
      _ => const [],
    };
  }

  Future<http.Response> answer(http.Request req) async {
    await Future<void>.delayed(Duration(milliseconds: random.nextInt(4000)));
    if (!req.url.path.startsWith('/v1/')) return http.Response('', 404); // 지도 그림
    if (random.nextDouble() < failing) {
      if (random.nextBool()) throw http.ClientException('끊김');
      return http.Response('<html>', random.nextBool() ? 502 : 200);
    }
    final body = {
      'age': random.nextInt(200),
      'stale': random.nextBool(),
      'holidays': const ['2027-01-01'],
      'items': _items(req.url.pathSegments.last, req.url.queryParameters['city']!),
    };
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  }
}

/// 앱을 켜고 아무 데나 누르고, 밀고, 글자를 치고, 뒤로 가고, 앱을 내렸다 올린다.
/// 그러는 동안 오류가 나거나 글자가 화면을 넘치면 시험이 실패한다.
void main() {
  for (var seed = 0; seed < const int.fromEnvironment('SEEDS', defaultValue: 6); seed++) {
    testWidgets('아무렇게나 써도 오류가 나지 않는다 ($seed)', (tester) async {
      final random = Random(seed);
      final server = RoughServer(random)..failing = [0.0, 0.2, 0.7][seed % 3];
      tester.view.physicalSize = Size([320.0, 360.0, 412.0][random.nextInt(3)], [640.0, 720.0, 900.0][random.nextInt(3)]);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = [1.0, 1.3, 1.6][random.nextInt(3)];
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final start = DateTime.utc(2026, 12, 28 + random.nextInt(6), random.nextInt(24), random.nextInt(60));
      var minutes = 0;
      koreaNow = () => start.add(Duration(minutes: minutes));
      addTearDown(() => koreaNow = realKoreaNow);
      SharedPreferences.setMockInitialValues({});
      await favorites.load();
      searchIndex.setForTest(const [], const []);
      searchIndex.updatedAt = null;
      timetables.setForTest([
        for (final city in ['34040', '34010'])
          for (final t in RoughServer.tables(city)) Timetable.fromJson(t),
      ], const ['2027-01-01']);
      ArrivalCache.clearForTest();
      PathProviderPlatform.instance = NoFiles();
      final location = FakeLocation();
      GeolocatorPlatform.instance = location;

      final trail = <String>[];
      // 어느 위젯이 넘쳤는지 함께 적는다
      final report = FlutterError.onError!;
      FlutterError.onError = (d) {
        trail.add('[${d.toString(minLevel: DiagnosticLevel.info).split('\n').where((l) => l.contains('file://')).join()}]');
        report(d);
      };
      addTearDown(() => FlutterError.onError = report);
      await http.runWithClient(() async {
        await tester.pumpWidget(const AsanBusApp());
        for (var step = 0; step < 150; step++) {
          final what = random.nextInt(20);
          final targets = find.byWidgetPredicate((w) =>
              w is InkWell && w.onTap != null || w is IconButton && w.onPressed != null || w is GestureDetector && w.onTap != null);
          String did;
          if (what < 11) {
            final hits = targets.hitTestable().evaluate().toList();
            if (hits.isEmpty) continue;
            final hit = hits[random.nextInt(hits.length)];
            did = 'tap ${hit.widget.runtimeType} ${tester.getCenter(find.byWidget(hit.widget).first)}';
            await tester.tap(find.byWidget(hit.widget).first, warnIfMissed: false);
          } else if (what < 13) {
            final field = find.byType(TextField).hitTestable();
            final text = ['온', '온양', '900', '1', '심야', 'ㅁ', ' ', '천안아산역', ''][random.nextInt(9)];
            did = 'type "$text"';
            if (field.evaluate().isNotEmpty) await tester.enterText(field.first, text);
          } else if (what < 15) {
            final by = random.nextBool() ? Offset(-300, 0) : Offset(0, random.nextBool() ? 300 : -300);
            did = 'drag $by';
            await tester.dragFrom(Offset(tester.view.physicalSize.width * 0.8, 400), by);
          } else if (what < 17) {
            did = 'back';
            final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
            if (nav.canPop()) nav.pop();
          } else if (what == 17) {
            did = 'background';
            for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
              tester.binding.handleAppLifecycleStateChanged(s);
            }
            await tester.pump(const Duration(seconds: 40));
            for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
              tester.binding.handleAppLifecycleStateChanged(s);
            }
          } else if (what == 18) {
            did = 'move';
            location.position = random.nextBool() ? null : FakeLocation.at(36.79 + random.nextDouble() / 50, 127.002);
          } else {
            did = 'wait';
            minutes += random.nextInt(90);
            await tester.pump(const Duration(seconds: 31));
          }
          trail.add(did);
          for (var i = 0; i < 1 + random.nextInt(4); i++) {
            await tester.pump(Duration(milliseconds: random.nextInt(900)));
          }
          final e = tester.takeException();
          if (e != null) fail('$e\n마지막에 한 일: ${trail.skip(max(0, trail.length - 8)).join(' / ')}');
        }

        tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(FavoritesScreen, skipOffstage: false), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 3));
      }, () => MockClient(server.answer));
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
