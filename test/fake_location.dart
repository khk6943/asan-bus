import 'package:geolocator/geolocator.dart';

/// 시험용 위치 기능. [position]이 null이면 위치를 못 잡는다.
class FakeLocation extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  Position? position;

  static Position at(double lat, double lng) => Position(
      latitude: lat, longitude: lng, timestamp: DateTime.now(), accuracy: 5, altitude: 0, altitudeAccuracy: 0,
      heading: 0, headingAccuracy: 0, speed: 0, speedAccuracy: 0);

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async => permission;
  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => null;
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async =>
      position ?? (throw const LocationServiceDisabledException());
}
