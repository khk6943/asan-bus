import 'package:shared_preferences/shared_preferences.dart';

/// 최근 검색어 (최대 15개)
class RecentSearches {
  static const _max = 15;
  static const _key = 'recent_all';

  static Future<List<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_key) ?? [];
  }

  static Future<List<String>> add(String q) async {
    final list = await load();
    list
      ..remove(q)
      ..insert(0, q);
    if (list.length > _max) list.removeRange(_max, list.length);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, list);
    return list;
  }

  static Future<List<String>> remove(String q) async {
    final list = await load()..remove(q);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, list);
    return list;
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
