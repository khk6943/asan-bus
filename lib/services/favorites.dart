import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// 즐겨찾기 (정류장, 노선). 기기에만 저장한다.
class Favorites extends ChangeNotifier {
  static const _stopsKey = 'fav_stops';
  static const _routesKey = 'fav_routes';

  final List<MergedStop> stops = [];
  final List<BusRoute> routes = [];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    stops.clear();
    for (final s in _read(prefs, _stopsKey, MergedStop.fromJson)) {
      if (!hasStop(s)) stops.add(s);
    }
    routes
      ..clear()
      ..addAll(_read(prefs, _routesKey, BusRoute.fromJson));
    notifyListeners();
  }

  /// 읽지 못하는 항목은 건너뛴다. 하나가 깨져도 앱은 켜져야 한다.
  static List<T> _read<T>(SharedPreferences prefs, String key, T Function(Map<String, dynamic>) parse) {
    final out = <T>[];
    for (final s in prefs.getStringList(key) ?? const <String>[]) {
      try {
        out.add(parse(jsonDecode(s) as Map<String, dynamic>));
      } catch (_) {}
    }
    return out;
  }

  bool hasStop(MergedStop s) => stops.any(s.isSamePlace);
  bool hasRoute(BusRoute r) => routes.any((f) => f.key == r.key);

  Future<void> toggleStop(MergedStop s) async {
    if (hasStop(s)) {
      stops.removeWhere(s.isSamePlace);
    } else {
      stops.add(s);
    }
    await _save();
  }

  /// 즐겨찾기에 있던 정류장에서 다른 도시의 같은 정류장을 찾으면, 자리를 지킨 채 묶은 것으로 바꾼다.
  Future<void> upgradeStop(MergedStop merged) async {
    final i = stops.indexWhere(merged.isSamePlace);
    if (i < 0 || stops[i].members.length >= merged.members.length) return;
    stops[i] = merged;
    // 두 도시 쪽을 따로 넣어 두었던 경우 하나만 남긴다
    for (var j = stops.length - 1; j > i; j--) {
      if (stops[j].isSamePlace(merged)) stops.removeAt(j);
    }
    await _save();
  }

  /// 저장해 둔 정류장의 짝을 새로 확인한 것으로 바꾼다.
  /// 예전 앱이 길 건너편 정류장과 묶어 저장한 것이 있으면 반대쪽 버스가 계속 섞여 나오기 때문이다.
  Future<void> repairStops(MergedStop Function(MergedStop saved) repair) async {
    final fixed = <MergedStop>[];
    var changed = false;
    for (final s in stops) {
      final r = repair(s);
      if (!identical(r, s)) changed = true;
      if (fixed.any(r.isSamePlace)) {
        changed = true;
      } else {
        fixed.add(r);
      }
    }
    if (!changed) return;
    stops
      ..clear()
      ..addAll(fixed);
    await _save();
  }

  Future<void> toggleRoute(BusRoute r) async {
    if (hasRoute(r)) {
      routes.removeWhere((f) => f.key == r.key);
    } else {
      routes.add(r);
    }
    await _save();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_stopsKey, stops.map((s) => jsonEncode(s.toJson())).toList());
    await prefs.setStringList(_routesKey, routes.map((r) => jsonEncode(r.toJson())).toList());
    notifyListeners();
  }
}

final favorites = Favorites();
