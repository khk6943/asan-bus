import 'package:shared_preferences/shared_preferences.dart';

/// 지원하는 도시. TAGO cityCode 기준.
class City {
  final String code;
  final String name;
  const City(this.code, this.name);

  static const asan = City('34040', '아산');
  static const cheonan = City('34010', '천안');
  static const all = [asan, cheonan];

  static String nameOf(String code) =>
      all.firstWhere((c) => c.code == code, orElse: () => City(code, code)).name;

  static bool isSupported(String code) => all.any((c) => c.code == code);
}

/// 공공데이터포털 API 키.
///
/// 1순위: 앱 설정 화면에서 입력한 키 (기기에만 저장)
/// 2순위: 빌드할 때 `--dart-define=TAGO_API_KEY=...` 로 넣은 키
/// 키는 절대 저장소에 커밋하지 않는다.
class ApiKeyStore {
  static const _prefKey = 'tago_api_key';
  static const buildTimeKey = String.fromEnvironment('TAGO_API_KEY');

  static String? _cached;

  static Future<String> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey)?.trim() ?? '';
    _cached = saved.isNotEmpty ? saved : buildTimeKey.trim();
    return _cached!;
  }

  static String get current => _cached ?? buildTimeKey.trim();

  static bool get hasKey => current.isNotEmpty;

  static Future<void> save(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_prefKey);
    } else {
      await prefs.setString(_prefKey, trimmed);
    }
    await load();
  }
}

/// 지도 기본 위치: 아산시청
const double defaultLat = 36.7898;
const double defaultLng = 127.0018;
