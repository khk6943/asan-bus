import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import 'arrival_loader.dart' show sharedRouteId;
import 'stop_merger.dart';

/// 아산·천안의 모든 정류장·노선 목록을 폰에 저장해 두고, 글자를 칠 때마다 바로 찾는다.
///
/// 목록은 처음 실행할 때 한 번 받고(뒤에서), 7일마다 새로 받는다.
class SearchIndex extends ChangeNotifier {
  static const _fileName = 'search_index_v1.json';
  static const maxAge = Duration(days: 7);

  List<StopRef> _stops = [];
  List<BusRoute> _routes = [];
  List<String> _stopKeys = []; // 공백 뺀 이름
  Map<String, StopRef> _byKey = {}; // "도시:id" → 정류장
  Map<String, StopRef> _mates = {}; // "도시:id" → 다른 도시의 같은 정류장
  DateTime? updatedAt;
  bool loading = false;

  bool get ready => _stops.isNotEmpty;

  /// 두 도시의 정류장 목록이 모두 있는지. 한쪽만 받았으면 짝이 없다고 말할 수 없다.
  bool get hasAllCities => City.all.every((c) => _stops.any((s) => s.cityCode == c.code));

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<void> init(TagoClient api) async {
    try {
      final f = await _file();
      if (await f.exists()) {
        _decode(await f.readAsString());
        notifyListeners();
      }
    } catch (_) {
      // 깨진 파일이면 새로 받는다
    }
    await refreshIfOld(api);
  }

  Future<void>? _refreshing;
  DateTime? _triedAt;

  /// 목록이 오래됐거나 한 도시를 못 받았으면 다시 받는다. 계속 실패해도 자주 묻지 않게 1분은 띄운다.
  Future<void> refreshIfOld(TagoClient api) async {
    final now = DateTime.now();
    if (updatedAt != null && now.difference(updatedAt!) <= maxAge) return;
    if (_triedAt != null && now.difference(_triedAt!) < const Duration(minutes: 1)) return;
    await refresh(api);
  }

  /// 목록이 아직 없으면 받을 때까지 기다린다. 못 받으면 예외.
  Future<void> ensureReady(TagoClient api) async {
    if (!ready) await refresh(api);
    if (!ready) throw TagoException('정류장 목록을 받지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.');
  }

  Future<void> refresh(TagoClient api) =>
      _refreshing ??= _refresh(api).whenComplete(() => _refreshing = null);

  Future<void> _refresh(TagoClient api) async {
    loading = true;
    _triedAt = DateTime.now();
    notifyListeners();
    try {
      final stops = <StopRef>[];
      final routes = <BusRoute>[];
      var complete = true;
      for (final c in City.all) {
        try {
          stops.addAll(await api.allStops(c.code));
        } catch (_) {
          complete = false;
          stops.addAll(_stops.where((s) => s.cityCode == c.code)); // 예전 것 유지
        }
        try {
          routes.addAll(await api.allRoutes(c.code));
        } catch (_) {
          complete = false;
          routes.addAll(_routes.where((r) => r.cityCode == c.code));
        }
      }
      if (stops.isEmpty) return;
      // 일부만 받았으면 다음 실행 때 다시 받도록 오래된 것으로 표시
      _set(stops, routes, complete ? DateTime.now() : DateTime.now().subtract(maxAge * 2));
      final f = await _file();
      await f.writeAsString(_encode());
    } catch (_) {
      // 실패하면 예전 목록을 쓴다
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void _set(List<StopRef> stops, List<BusRoute> routes, DateTime at) {
    _stops = stops;
    _routes = routes;
    _stopKeys = stops.map((s) => normalize(s.name)).toList();
    _byKey = {for (final s in stops) _key(s): s};
    _mates = {
      for (final m in StopMerger.merge(stops))
        if (m.members case [final a, final b]) ...{_key(a): b, _key(b): a},
    };
    updatedAt = at;
  }

  static String _key(StopRef s) => '${s.cityCode}:${s.nodeId}';

  /// 찾은 정류장들을 묶는다. 짝은 늘 두 도시의 모든 정류장을 놓고 정한 것을 쓴다.
  /// 찾은 것끼리만 묶으면, 진짜 짝이 목록에 없을 때 길 건너편 정류장과 묶인다.
  List<MergedStop> mergeFound(Iterable<StopRef> found) {
    final used = <String>{};
    return [
      for (final s in found)
        if (used.add(_key(s)))
          switch (_mates[_key(s)]) {
            final mate? when used.add(_key(mate)) => MergedStop([s, mate]),
            _ => MergedStop([s]),
          },
    ];
  }

  /// 예전에 저장한 정류장의 짝을 지금 목록에 맞춘다. 화면에 보이던 이름(첫 정류장)은 그대로 둔다.
  /// 목록에 없는 정류장은 지금 목록으로 판단할 수 없으니 건드리지 않는다.
  MergedStop repair(MergedStop saved) {
    final mate = _mates[_key(saved.primary)];
    if (mate != null) {
      return saved.members.any((m) => _key(m) == _key(mate)) ? saved : MergedStop([saved.primary, mate]);
    }
    if (!hasAllCities || !saved.members.every((m) => _byKey.containsKey(_key(m)))) return saved;
    return saved.members.length == 1 ? saved : MergedStop([saved.primary]);
  }

  String _encode() => jsonEncode({
        'updatedAt': updatedAt!.toIso8601String(),
        'stops': [for (final s in _stops) [s.cityCode, s.nodeId, s.nodeNo, s.name, s.lat, s.lng]],
        'routes': [
          for (final r in _routes)
            [r.cityCode, r.routeId, r.routeNo, r.routeType, r.startStop, r.endStop, r.firstBus, r.lastBus]
        ],
      });

  void _decode(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final stops = [
      for (final s in j['stops'] as List)
        StopRef(
          cityCode: s[0] as String,
          nodeId: s[1] as String,
          nodeNo: s[2] as String,
          name: s[3] as String,
          lat: (s[4] as num).toDouble(),
          lng: (s[5] as num).toDouble(),
        )
    ];
    final routes = [
      for (final r in j['routes'] as List)
        BusRoute(
          cityCode: r[0] as String,
          routeId: r[1] as String,
          routeNo: r[2] as String,
          routeType: r[3] as String,
          startStop: r[4] as String,
          endStop: r[5] as String,
          firstBus: r[6] as String,
          lastBus: r[7] as String,
        )
    ];
    _set(stops, routes, DateTime.parse(j['updatedAt'] as String));
  }

  @visibleForTesting
  void setForTest(List<StopRef> stops, List<BusRoute> routes) => _set(stops, routes, DateTime.now());

  static String normalize(String s) => s.replaceAll(RegExp(r'\s+'), '').toLowerCase();

  BusRoute? route(String cityCode, String routeId) {
    for (final r in _routes) {
      if (r.routeId == routeId && r.cityCode == cityCode) return r;
    }
    return null;
  }

  /// 두 도시를 다니는 노선(900·910번)의 다른 도시 쪽. 정류장과 순번은 같고 버스만 다르다.
  BusRoute? otherCity(BusRoute r) => _routes
      .where((o) => o.cityCode != r.cityCode && sharedRouteId(o.routeId) == sharedRouteId(r.routeId))
      .firstOrNull;

  /// 좌표에서 [radius]m 안의 정류장, 가까운 순
  List<StopRef> nearby(double lat, double lng, {double radius = 500}) {
    final hits = [
      for (final s in _stops)
        if (s.hasCoords && (s.lat - lat).abs() < 0.02 && (s.lng - lng).abs() < 0.02)
          (distanceMeters(lat, lng, s.lat, s.lng), s)
    ]..removeWhere((h) => h.$1 > radius);
    hits.sort((a, b) => a.$1.compareTo(b.$1));
    return hits.map((h) => h.$2).toList();
  }

  /// 이름 일부(공백 무시) 또는 정류장 번호 앞자리로 찾는다.
  List<MergedStop> searchStops(String query, {int limit = 80}) {
    final q = normalize(query);
    if (q.isEmpty) return const [];
    final isNumber = RegExp(r'^\d+$').hasMatch(q);
    final hits = <(int, StopRef)>[];
    for (var i = 0; i < _stops.length; i++) {
      final key = _stopKeys[i];
      final idx = key.indexOf(q);
      if (idx >= 0) {
        hits.add((idx == 0 ? 0 : 1, _stops[i]));
      } else if (isNumber && _stops[i].nodeNo.startsWith(q)) {
        hits.add((2, _stops[i]));
      }
    }
    hits.sort((a, b) {
      if (a.$1 != b.$1) return a.$1 - b.$1;
      final l = a.$2.name.length - b.$2.name.length;
      return l != 0 ? l : a.$2.name.compareTo(b.$2.name);
    });
    return mergeFound(hits.map((h) => h.$2)).take(limit).toList();
  }

  /// 버스 번호 일부로 찾는다. 같은 번호가 앞에, 그 다음 그 번호로 시작하는 것.
  List<BusRoute> searchRoutes(String query, {int limit = 80}) {
    final q = normalize(query);
    if (q.isEmpty) return const [];
    final hits = <(int, BusRoute)>[];
    for (final r in _routes) {
      final no = normalize(r.routeNo);
      if (no == q) {
        hits.add((0, r));
      } else if (no.startsWith(q)) {
        hits.add((1, r));
      } else if (no.contains(q)) {
        hits.add((2, r));
      }
    }
    hits.sort((a, b) {
      if (a.$1 != b.$1) return a.$1 - b.$1;
      final l = a.$2.routeNo.length - b.$2.routeNo.length;
      if (l != 0) return l;
      final c = a.$2.routeNo.compareTo(b.$2.routeNo);
      return c != 0 ? c : a.$2.cityCode.compareTo(b.$2.cityCode);
    });
    return hits.take(limit).map((h) => h.$2).toList();
  }
}

final searchIndex = SearchIndex();
