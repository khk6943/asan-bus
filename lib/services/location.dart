import 'package:geolocator/geolocator.dart';

/// 지금 위치. 필요하면 권한을 묻는다. 못 찾으면 [problem]에 까닭을 담는다("위치 권한이 없어").
Future<({Position? position, String? problem})> findMyLocation(
    {Duration timeLimit = const Duration(seconds: 10)}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return (position: null, problem: '위치(GPS)가 꺼져 있어');
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      return (position: null, problem: '위치 권한이 없어');
    }
    // 방금 확인한 위치가 있으면 새로 잡느라 기다리지 않는다
    var p = await Geolocator.getLastKnownPosition();
    if (p != null && DateTime.now().difference(p.timestamp).inSeconds < 60) return (position: p, problem: null);
    try {
      p = await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(accuracy: LocationAccuracy.high, timeLimit: timeLimit));
    } catch (_) {
      // 건물 안처럼 새로 못 잡으면 마지막으로 알던 위치를 쓴다
    }
    if (p != null) return (position: p, problem: null);
  } catch (_) {
    // 아래에서 못 찾은 것으로 알린다
  }
  return (position: null, problem: '지금 위치를 찾지 못해');
}
