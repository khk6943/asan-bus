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
}
