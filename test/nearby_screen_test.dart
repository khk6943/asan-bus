import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/config.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/nearby_screen.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_location.dart';

void main() {
  testWidgets('위치를 못 찾아도 멈추지 않고 아산시청 주변 정류장을 보여준다', (tester) async {
    searchIndex.setForTest(const [
      StopRef(cityCode: '34040', nodeId: 'NB1', nodeNo: '1', name: '아산시청', lat: defaultLat, lng: defaultLng),
    ], const []);
    final api = TagoClient(httpClient: MockClient((_) async => http.Response('', 500)), base: 'https://s.example');
    final location = FakeLocation();
    GeolocatorPlatform.instance = location;
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    }

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NearbyScreen(api: api))));
    await settle();
    expect(find.text('지금 위치를 찾지 못해 아산시청 주변을 보여줘요'), findsOneWidget);
    expect(find.text('아산시청'), findsOneWidget);

    location.permission = LocationPermission.deniedForever;
    await tester.tap(find.text('새로고침'));
    await settle();
    expect(find.text('위치 권한이 없어 아산시청 주변을 보여줘요'), findsOneWidget);

    location
      ..permission = LocationPermission.whileInUse
      ..position = FakeLocation.at(defaultLat, defaultLng);
    await tester.tap(find.text('새로고침'));
    await settle();
    expect(find.text('내 위치에서 가까운 정류장'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('다른 곳으로 간 뒤 다시 보면 새 위치에서 가까운 정류장을 보여준다', (tester) async {
    NearbyScreen.maxAge = Duration.zero;
    addTearDown(() => NearbyScreen.maxAge = const Duration(minutes: 3));
    searchIndex.setForTest(const [
      StopRef(cityCode: '34040', nodeId: 'NB1', nodeNo: '1', name: '아산시청', lat: defaultLat, lng: defaultLng),
      StopRef(cityCode: '34040', nodeId: 'NB2', nodeNo: '2', name: '회사 앞', lat: 36.9, lng: 127.1),
    ], const []);
    final api = TagoClient(httpClient: MockClient((_) async => http.Response('', 500)), base: 'https://s.example');
    final location = FakeLocation()..position = FakeLocation.at(defaultLat, defaultLng);
    GeolocatorPlatform.instance = location;
    Future<void> show(bool active) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NearbyScreen(api: api, active: active))));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    }

    await show(true);
    expect(find.text('아산시청'), findsOneWidget);
    location.position = FakeLocation.at(36.9, 127.1);
    await show(false);
    expect(find.text('회사 앞'), findsNothing); // 안 보는 동안에는 찾지 않는다
    await show(true);
    expect(find.text('회사 앞'), findsOneWidget);
    expect(find.text('아산시청'), findsNothing);

    // 새로 못 찾으면 옛 위치라고 알려준다
    location.position = null;
    await show(false);
    await show(true);
    expect(find.text('지금 위치를 찾지 못해 조금 전 위치 주변을 보여줘요'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
