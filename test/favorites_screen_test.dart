import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/main.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/favorites_screen.dart';
import 'package:asan_bus/services/favorites.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('밀어서 삭제 안내가 목록 위에 보이고, 왼쪽으로 밀면 삭제된다', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await favorites.load();
    await favorites.toggleRoute(
        const BusRoute(cityCode: '34040', routeId: 'ASB288000235', routeNo: '220', firstBus: '0640', lastBus: '2010'));
    final api = TagoClient(
      base: 'https://s.example',
      httpClient: MockClient((_) async =>
          http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': const []})), 200)),
    );
    await tester.pumpWidget(MaterialApp(theme: buildLightTheme(), home: Scaffold(body: FavoritesScreen(api: api))));
    await tester.pumpAndSettle();

    expect(find.text('아래로 당기면'), findsOneWidget);
    expect(find.text('새로고침'), findsOneWidget);
    expect(find.text('왼쪽으로 밀면'), findsOneWidget);
    expect(find.text('삭제'), findsOneWidget);
    expect(tester.getTopLeft(find.text('삭제')).dy, lessThan(tester.getTopLeft(find.text('220')).dy));

    await tester.drag(find.text('220'), const Offset(-340, 0));
    await tester.pumpAndSettle();
    expect(favorites.routes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
