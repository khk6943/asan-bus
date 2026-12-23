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

/// 버스 정보 서버 주소 (저장소의 server/). API 키는 서버에만 있다.
const serverUrl = String.fromEnvironment('SERVER_URL',
    defaultValue: 'https://asan-bus.bus-28875285.workers.dev');

/// GitHub가 앱을 만든 순서 번호. 폰에 어떤 버전이 깔렸는지 확인할 때 쓴다.
const buildNumber = String.fromEnvironment('BUILD_NUMBER', defaultValue: '개발용');

/// 사람이 보는 앱 버전. pubspec.yaml의 version과 같아야 한다(테스트가 확인).
const appVersion = '1.0.0';
const appVersionLabel = '$appVersion ($buildNumber)';

/// 지도 기본 위치: 아산시청
const double defaultLat = 36.7898;
const double defaultLng = 127.0018;
