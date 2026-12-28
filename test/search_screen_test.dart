import 'dart:convert';

import 'package:asan_bus/api/tago_client.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/search_screen.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('글자를 치는 동안 키보드 연결이 새로 만들어지지 않는다', (tester) async {
    // 새로 만들어지면 숫자 키보드가 한글로 돌아간다
    SharedPreferences.setMockInitialValues({});
    searchIndex.setForTest(
      const [StopRef(cityCode: '34040', nodeId: 'N1', nodeNo: '240', name: '온양온천역', lat: 36.7, lng: 127)],
      const [BusRoute(cityCode: '34040', routeId: 'R1', routeNo: '240')],
    );
    final api = TagoClient(httpClient: MockClient((_) async => http.Response('', 500)), base: 'https://s.example');
    await tester.pumpWidget(MaterialApp(home: SearchScreen(api: api)));
    await tester.pumpAndSettle();

    int connections() => tester.testTextInput.log.where((MethodCall c) => c.method == 'TextInput.setClient').length;
    final before = connections();
    final field = tester.state(find.byType(EditableText));
    for (final text in ['2', '24', '240', '']) {
      tester.testTextInput.enterText(text);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(EditableText)), same(field), reason: '"$text" 입력 뒤');
    }
    expect(connections(), before);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('숫자가 없는 말로도 버스를 찾는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    searchIndex.setForTest(
      const [StopRef(cityCode: '34040', nodeId: 'N1', nodeNo: '240', name: '온양온천역', lat: 36.7, lng: 127)],
      const [BusRoute(cityCode: '34040', routeId: 'R1', routeNo: '심야1')],
    );
    final api = TagoClient(httpClient: MockClient((_) async => http.Response('', 500)), base: 'https://s.example');
    await tester.pumpWidget(MaterialApp(home: SearchScreen(api: api)));
    await tester.enterText(find.byType(TextField), '심야');
    await tester.pumpAndSettle();
    expect(find.text('심야1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('한 도시 목록을 못 받았으면 검색을 열 때 다시 받아 결과에 넣는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const asan = StopRef(cityCode: '34040', nodeId: 'N1', nodeNo: '1', name: '온양온천역', lat: 36.7, lng: 127);
    searchIndex.setForTest(const [asan], const []);
    searchIndex.updatedAt = DateTime(2020); // 일부만 받으면 오래된 것으로 표시된다
    final api = TagoClient(
      base: 'https://s.example',
      httpClient: MockClient((req) async {
        final items = !req.url.path.endsWith('/stops')
            ? const []
            : req.url.queryParameters['city'] == '34040'
                ? [{'nodeid': 'N1', 'nodenm': '온양온천역', 'gpslati': 36.7, 'gpslong': 127}]
                : [{'nodeid': 'N2', 'nodenm': '두정역', 'gpslati': 36.8, 'gpslong': 127.1}];
        return http.Response.bytes(utf8.encode(jsonEncode({'age': 0, 'stale': false, 'items': items})), 200);
      }),
    );
    await tester.pumpWidget(MaterialApp(home: SearchScreen(api: api)));
    await tester.enterText(find.byType(TextField), '두정');
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없어요'), findsNothing);
    expect(searchIndex.hasAllCities, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
