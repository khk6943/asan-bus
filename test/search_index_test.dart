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
}
