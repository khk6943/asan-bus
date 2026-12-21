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
    stops
      ..clear()
      ..addAll((prefs.getStringList(_stopsKey) ?? [])
          .map((s) => MergedStop.fromJson(jsonDecode(s) as Map<String, dynamic>)));
    routes
      ..clear()
      ..addAll((prefs.getStringList(_routesKey) ?? [])
          .map((s) => BusRoute.fromJson(jsonDecode(s) as Map<String, dynamic>)));
    notifyListeners();
  }

  bool hasStop(MergedStop s) => stops.any((f) => f.key == s.key);
  bool hasRoute(BusRoute r) => routes.any((f) => f.key == r.key);

  Future<void> toggleStop(MergedStop s) async {
    if (hasStop(s)) {
      stops.removeWhere((f) => f.key == s.key);
    } else {
      stops.add(s);
    }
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
