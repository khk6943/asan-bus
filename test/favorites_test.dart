import 'dart:convert';

import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/services/favorites.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

StopRef stop(String city, String id) =>
    StopRef(cityCode: city, nodeId: id, nodeNo: '', name: id, lat: 36.8, lng: 127.1);

void main() {
  final a = stop('34040', 'A'), c = stop('34010', 'C'), other = stop('34040', 'B');

  test('같은 정류장은 어디서 열었든 같은 즐겨찾기다', () async {
    SharedPreferences.setMockInitialValues({});
    await favorites.load();
    await favorites.toggleStop(MergedStop([a, c]));
    expect(favorites.hasStop(MergedStop([c, a])), isTrue);
    expect(favorites.hasStop(MergedStop([c])), isTrue);
    expect(favorites.hasStop(MergedStop([other])), isFalse);
    await favorites.toggleStop(MergedStop([c, a]));
    expect(favorites.stops, isEmpty);
  });

  test('묶은 정류장으로 바꿔도 순서가 그대로고, 두 번 해도 지워지지 않는다', () async {
    SharedPreferences.setMockInitialValues({});
    await favorites.load();
    await favorites.toggleStop(MergedStop([a]));
    await favorites.toggleStop(MergedStop([other]));
    await favorites.upgradeStop(MergedStop([a, c]));
    await favorites.upgradeStop(MergedStop([a, c]));
    expect(favorites.stops.map((s) => s.members.length), [2, 1]);
  });

  test('같은 자리의 두 도시 정류장을 따로 넣어 두었으면 묶을 때 하나만 남는다', () async {
    SharedPreferences.setMockInitialValues({});
    await favorites.load();
    await favorites.toggleStop(MergedStop([a]));
    await favorites.toggleStop(MergedStop([other]));
    await favorites.toggleStop(MergedStop([c]));
    await favorites.upgradeStop(MergedStop([a, c]));
    expect(favorites.stops.map((s) => s.primary.nodeId), ['A', 'B']);
  });

  test('예전에 겹쳐 저장된 것은 하나로, 깨진 것은 건너뛴다', () async {
    SharedPreferences.setMockInitialValues({
      'fav_stops': [jsonEncode(MergedStop([a, c]).toJson()), '{깨짐', jsonEncode(MergedStop([c, a]).toJson())],
      'fav_routes': ['{}'],
    });
    await favorites.load();
    expect(favorites.stops, hasLength(1));
    expect(favorites.routes, isEmpty);
  });

  test('짝을 바로잡으면 순서를 지키고, 겹치면 하나만 남기고, 저장한다', () async {
    SharedPreferences.setMockInitialValues({});
    await favorites.load();
    final wrong = MergedStop([a, c]);
    await favorites.toggleStop(wrong);
    await favorites.toggleStop(MergedStop([other]));
    await favorites.repairStops((s) => identical(s, wrong) ? MergedStop([a, stop('34010', 'D')]) : s);
    expect(favorites.stops.map((s) => s.key), ['34040:A|34010:D', '34040:B']);
    await favorites.repairStops((_) => MergedStop([a]));
    expect(favorites.stops, hasLength(1));
    await favorites.load();
    expect(favorites.stops.single.key, '34040:A');
  });
}
