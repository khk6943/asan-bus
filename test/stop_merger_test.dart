import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/services/stop_merger.dart';
import 'package:flutter_test/flutter_test.dart';

StopRef s(String city, String id, String name, double lat, double lng) =>
    StopRef(cityCode: city, nodeId: id, nodeNo: '', name: name, lat: lat, lng: lng);

void main() {
  // 2026-12-21 실제 TAGO 응답의 천안아산역·패션2광장 주변 정류장
  final asan1 = s('34040', 'ASB288002022', '천안아산역', 36.79404, 127.1038);
  final cheonan1 = s('34010', 'CAB285002022', '천안아산역', 36.793918, 127.103802);
  final asan2 = s('34040', 'ASB288010956', '천안아산역', 36.79359, 127.1039);
  final cheonan2 = s('34010', 'CAB285071625', '천안아산역', 36.79342, 127.103936);
  final asanAcross = s('34040', 'ASB288002217', '패션2광장 건너', 36.79334135, 127.10718401);
  final cheonanFashion = s('34010', 'CAB285072006', '패션2광장', 36.793179, 127.107155);

  test('같은 자리의 아산·천안 정류장을 하나로 묶는다', () {
    final merged = StopMerger.merge([asan1, cheonan1, asan2, cheonan2]);
    expect(merged, hasLength(2));
    final keys = merged.map((m) => m.key).toSet();
    expect(keys, contains('34040:ASB288002022|34010:CAB285002022'));
    expect(keys, contains('34040:ASB288010956|34010:CAB285071625'));
  });

  test('같은 도시 정류장끼리는 묶지 않는다', () {
    expect(StopMerger.merge([asan1, asan2]), hasLength(2));
  });

  test('이름이 다르고 15m보다 멀면 묶지 않는다 (길 건너편)', () {
    expect(StopMerger.merge([asanAcross, cheonanFashion]), hasLength(2));
  });

  test('한 도시 정류장에 다른 도시 짝을 붙인다', () {
    final m = StopMerger.attachCounterpart(MergedStop([asan2]), [asan1, cheonan1, cheonan2]);
    expect(m.members.map((e) => e.nodeId), ['ASB288010956', 'CAB285071625']);
  });

  test('id 숫자가 같으면 좌표와 이름이 조금 달라도 묶는다 (율금리 82m)', () {
    final a = s('34040', 'ASB285000103', '율금리', 36.90000, 127.1500);
    final c = s('34010', 'CAB285000103', '율금리', 36.90074, 127.1500);
    expect(StopMerger.merge([a, c]), hasLength(1));
    expect(StopMerger.attachCounterpart(MergedStop([a]), [a, c]).members, hasLength(2));
  });

  test('id 숫자가 같은 쪽을 더 가까운 다른 정류장보다 먼저 묶는다', () {
    final a = s('34040', 'ASB285000106', '석곡리', 36.90000, 127.1500);
    final near = s('34010', 'CAB285009999', '석곡리', 36.90005, 127.1500);
    final twin = s('34010', 'CAB285000106', '석곡리', 36.90020, 127.1500);
    final m = StopMerger.merge([a, near, twin]).firstWhere((m) => m.members.length == 2);
    expect(m.key, '34040:ASB285000106|34010:CAB285000106');
    expect(StopMerger.attachCounterpart(MergedStop([a]), [near, twin]).members.last.nodeId, 'CAB285000106');
    // 이미 짝이 있는 정류장을 다른 정류장에 붙이지 않는다
    expect(StopMerger.attachCounterpart(MergedStop([near]), [a, twin]).members, hasLength(1));
  });

  test('길 건너편은 묶지 않고 같은 방향끼리 묶는다 (용정1리, 한라아파트)', () {
    final south = s('34040', 'ASB288000940', '용정1리', 36.90000, 127.1500);
    final north = s('34040', 'ASB288000939', '용정1리', 36.90060, 127.1500);
    final cNorth = s('34010', 'CAB285000186', '용정1리', 36.90017, 127.1500);
    final cSouth = s('34010', 'CAB285001106', '용정1리', 36.89980, 127.1500);
    expect(StopMerger.merge([south, north, cNorth, cSouth]).map((m) => m.key).toSet(), {
      '34040:ASB288000940|34010:CAB285001106',
      '34040:ASB288000939|34010:CAB285000186',
    });
    final halla = s('34040', 'ASB288001059', '한라아파트', 36.9, 127.1);
    final across = s('34010', 'CAB285001088', '한라아파트앞', 36.9001, 127.1);
    expect(StopMerger.merge([halla, across]), hasLength(2));
  });
}
