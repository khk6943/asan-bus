import 'package:shared_preferences/shared_preferences.dart';

/// 최근 검색어 (정류장/노선 따로, 최대 10개)
class RecentSearches {
  static const _max = 10;
  static String _key(bool stops) => stops ? 'recent_stops' : 'recent_routes';

  static Future<List<String>> load(bool stops) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_key(stops)) ?? [];
  }

  static Future<List<String>> add(bool stops, String q) async {
    final list = await load(stops);
    list
      ..remove(q)
      ..insert(0, q);
    if (list.length > _max) list.removeRange(_max, list.length);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key(stops), list);
    return list;
  }

  static Future<List<String>> remove(bool stops, String q) async {
    final list = await load(stops)..remove(q);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key(stops), list);
    return list;
  }

  static Future<void> clear(bool stops) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(stops));
  }
}
