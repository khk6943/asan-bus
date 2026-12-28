import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';

StopRef s(String city, String id, String no, String name, double lat, double lng) =>
    StopRef(cityCode: city, nodeId: id, nodeNo: no, name: name, lat: lat, lng: lng);

void main() {
  final idx = SearchIndex()
    ..setForTest([
      s('34040', 'ASB288000489', '489', '아산시평생학습관 건너', 36.77180472, 126.99455233),
      s('34040', 'ASB288000498', '498', '아산시평생학습관', 36.77164138, 126.99442066),
      s('34040', 'ASB288000736', '736', '온양1동 평생교육원', 36.7865147, 127.00326068),
      s('34040', 'ASB288002022', '2022', '천안아산역', 36.79404, 127.1038),
      s('34010', 'CAB285002022', '2023', '천안아산역', 36.793918, 127.103802),
    ], [
      const BusRoute(cityCode: '34040', routeId: 'A1', routeNo: '1000'),
      const BusRoute(cityCode: '34040', routeId: 'A2', routeNo: '100'),
      const BusRoute(cityCode: '34010', routeId: 'C1', routeNo: '10'),
      const BusRoute(cityCode: '34010', routeId: 'C2', routeNo: '510'),
    ]);

  test('이름 일부만 쳐도 찾는다', () {
    final r = idx.searchStops('평생');
    expect(r.map((e) => e.name), containsAll(['아산시평생학습관', '아산시평생학습관 건너', '온양1동 평생교육원']));
  });

  test('띄어쓰기는 무시한다', () {
    expect(idx.searchStops('평생 학습').map((e) => e.name), contains('아산시평생학습관'));
    expect(idx.searchStops('온양1동평생').single.name, '온양1동 평생교육원');
  });

  test('아산·천안 같은 정류장은 하나로', () {
    final r = idx.searchStops('천안아산');
    expect(r, hasLength(1));
    expect(r.single.members, hasLength(2));
  });

  test('버스 번호: 같은 번호 → 그 번호로 시작 → 포함', () {
    expect(idx.searchRoutes('10').map((e) => e.routeNo).toList(), ['10', '100', '1000', '510']);
  });

  test('주변 정류장은 가까운 순, 반경 밖은 뺀다', () {
    final r = idx.nearby(36.77165, 126.99442, radius: 50);
    expect(r.map((e) => e.nodeNo).toList(), ['498', '489']);
    expect(idx.nearby(36.794, 127.1038).map((e) => e.cityCode), containsAll(['34040', '34010']));
  });

  group('진짜 짝이 찾은 목록에 없을 때', () {
    // 2026-12-27 실제 응답의 호산2리. 길 양쪽 정류장의 이름이 달라 한쪽만 찾아질 수 있다
    final here = s('34040', 'ASB288001061', '1061', '호산2리', 36.8142, 127.0795);
    final across = s('34040', 'ASB288001062', '1062', '호산2리 건너', 36.81435, 127.0795);
    final cheonan = s('34010', 'CAB288001062', '1062', '호산2리', 36.81437, 127.0795);
    final index = SearchIndex()..setForTest([here, across, cheonan], const []);

    test('길 건너편 정류장과 묶지 않고 진짜 짝을 붙인다', () {
      final found = index.mergeFound([here, cheonan]);
      expect(found.map((m) => m.members.map((e) => e.nodeId)), [
        ['ASB288001061'],
        ['CAB288001062', 'ASB288001062'],
      ]);
    });

    test('길 건너편과 묶여 저장된 즐겨찾기를 바로잡는다', () {
      expect(index.repair(MergedStop([here, cheonan])).members, [here]);
      expect(index.repair(MergedStop([cheonan, here])).members, [cheonan, across]);
      final right = MergedStop([cheonan, across]);
      expect(index.repair(right), same(right));
    });

    test('한 도시 목록만 받았으면 저장된 짝을 떼지 않는다', () {
      final half = SearchIndex()..setForTest([here, across], const []);
      final saved = MergedStop([across, cheonan]);
      expect(half.repair(saved), same(saved));
    });
  });
}
