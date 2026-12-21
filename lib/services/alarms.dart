import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../api/tago_client.dart';
import '../models/models.dart';
import 'notifier.dart';

/// "버스가 N분 전에 오면 알려줘"
class ArrivalAlarm {
  final String cityCode;
  final String nodeId;
  final String stopName;
  final String routeId;
  final String routeNo;
  final int minutesBefore;
  final DateTime createdAt = DateTime.now();

  ArrivalAlarm({
    required this.cityCode,
    required this.nodeId,
    required this.stopName,
    required this.routeId,
    required this.routeNo,
    required this.minutesBefore,
  });

  String get key => '$cityCode:$nodeId:$routeId';
  String get label => '$routeNo번 · $stopName 도착 $minutesBefore분 전';
}

/// "내릴 정류장에 가까워지면 알려줘"
class AlightAlarm {
  final String routeNo;
  final StopRef stop;
  final DateTime createdAt = DateTime.now();
  double? lastDistance;

  AlightAlarm({required this.routeNo, required this.stop});

  String get label => '$routeNo번 · ${stop.name}에서 하차';
}

/// 도착 알림·하차 알림을 관리한다.
///
/// 알림이 켜져 있는 동안 안드로이드 포그라운드 서비스(상단 고정 알림)로 위치를 받아서
/// 화면을 꺼도 앱이 멈추지 않게 한다.
class Alarms extends ChangeNotifier {
  static const alightDistanceMeters = 300.0;
  static const maxAge = Duration(minutes: 90);

  TagoClient? api;
  final List<ArrivalAlarm> arrival = [];
  AlightAlarm? alight;

  Timer? _timer;
  StreamSubscription<Position>? _positionSub;
  int _notificationId = 100;
  bool _checking = false;

  bool get isActive => arrival.isNotEmpty || alight != null;

  ArrivalAlarm? arrivalFor(String cityCode, String routeId, Set<String> nodeIds) {
    for (final a in arrival) {
      if (a.cityCode == cityCode && a.routeId == routeId && nodeIds.contains(a.nodeId)) return a;
    }
    return null;
  }

  Future<void> addArrival(ArrivalAlarm alarm) async {
    arrival.removeWhere((a) => a.key == alarm.key);
    arrival.add(alarm);
    await Notifier.requestPermission();
    _changed();
    unawaited(_check());
  }

  void removeArrival(ArrivalAlarm alarm) {
    arrival.removeWhere((a) => a.key == alarm.key);
    _changed();
  }

  Future<void> setAlight(AlightAlarm alarm) async {
    alight = alarm;
    await Notifier.requestPermission();
    _changed();
  }

  void clearAlight() {
    alight = null;
    _changed();
  }

  void _changed() {
    notifyListeners();
    if (isActive) {
      _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => _check());
      _startPositionStream();
    } else {
      _timer?.cancel();
      _timer = null;
      _positionSub?.cancel();
      _positionSub = null;
    }
  }

  Future<void> _startPositionStream() async {
    if (_positionSub != null) return;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      if (_positionSub != null || !isActive) return;
      final settings = defaultTargetPlatform == TargetPlatform.android
          ? AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 20,
              intervalDuration: const Duration(seconds: 10),
              foregroundNotificationConfig: const ForegroundNotificationConfig(
                notificationTitle: '버스 알림 켜짐',
                notificationText: '도착·하차 알림을 확인하고 있어요',
                enableWakeLock: true,
                setOngoing: true,
              ),
            )
          : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 20);
      _positionSub = Geolocator.getPositionStream(locationSettings: settings).listen(
        _onPosition,
        onError: (_) {},
      );
    } catch (_) {
      // 위치를 못 받아도 도착 알림은 앱이 켜져 있는 동안 동작
    }
  }

  void _onPosition(Position p) {
    final a = alight;
    if (a == null) return;
    final d = distanceMeters(p.latitude, p.longitude, a.stop.lat, a.stop.lng);
    a.lastDistance = d;
    notifyListeners();
    if (d <= alightDistanceMeters) {
      Notifier.show(_notificationId++, '곧 내릴 정류장이에요 🚏',
          '${a.stop.name} 정류장까지 약 ${d.round()}m 남았어요. 하차 준비하세요!');
      clearAlight();
    }
  }

  Future<void> _check() async {
    final client = api;
    if (_checking || client == null) return;
    _checking = true;
    try {
      final now = DateTime.now();
      if (alight != null && now.difference(alight!.createdAt) > maxAge) clearAlight();
      for (final alarm in List.of(arrival)) {
        if (now.difference(alarm.createdAt) > maxAge) {
          removeArrival(alarm);
          continue;
        }
        try {
          final list = await client.arrivals(alarm.cityCode, alarm.nodeId);
          final mine = list.where((x) => x.routeId == alarm.routeId).toList()
            ..sort((x, y) => x.arrTimeSec.compareTo(y.arrTimeSec));
          if (mine.isEmpty) continue;
          final next = mine.first;
          if (next.arrTimeSec <= alarm.minutesBefore * 60 || next.stopsAway <= 1) {
            final when = next.arrTimeSec < 60 ? '곧' : '약 ${next.arrTimeSec ~/ 60}분 후';
            await Notifier.show(_notificationId++, '${alarm.routeNo}번 버스가 곧 와요 🚌',
                '${alarm.stopName}에 $when 도착 (${next.stopsAway}정류장 전)');
            removeArrival(alarm);
          }
        } catch (_) {
          // 다음 주기에 다시 확인
        }
      }
    } finally {
      _checking = false;
    }
  }
}

final alarms = Alarms();
