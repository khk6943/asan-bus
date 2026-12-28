import 'dart:math' as math;

import '../config.dart';
import 'json_utils.dart';

/// 한 도시 데이터 안의 정류장 하나.
class StopRef {
  final String cityCode;
  final String nodeId;
  final String nodeNo; // 정류장 번호 (화면 표시용, 없을 수 있음)
  final String name;
  final double lat;
  final double lng;

  const StopRef({
    required this.cityCode,
    required this.nodeId,
    required this.nodeNo,
    required this.name,
    required this.lat,
    required this.lng,
  });

  factory StopRef.fromTago(Map<String, dynamic> j, {String? cityCode}) => StopRef(
        cityCode: cityCode ?? asString(j['citycode']),
        nodeId: asString(j['nodeid']),
        nodeNo: asString(j['nodeno']),
        name: asString(j['nodenm']),
        lat: asDouble(j['gpslati']) ?? 0,
        lng: asDouble(j['gpslong']) ?? 0,
      );

  factory StopRef.fromJson(Map<String, dynamic> j) => StopRef(
        cityCode: j['cityCode'] as String,
        nodeId: j['nodeId'] as String,
        nodeNo: j['nodeNo'] as String? ?? '',
        name: j['name'] as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'cityCode': cityCode,
        'nodeId': nodeId,
        'nodeNo': nodeNo,
        'name': name,
        'lat': lat,
        'lng': lng,
      };

  bool get hasCoords => lat != 0 && lng != 0;

  /// `34040:ASB288002022`
  String get key => '$cityCode:$nodeId';
}

/// 실제 한 곳에 있는 정류장. 아산·천안 데이터에 따로 있는 같은 정류장을 하나로 묶은 것.
class MergedStop {
  final List<StopRef> members;
  const MergedStop(this.members);

  StopRef get primary => members.first;
  String get name => primary.name;
  double get lat => primary.lat;
  double get lng => primary.lng;

  /// 즐겨찾기 등에서 쓰는 고유 키
  String get key => members.map((m) => m.key).join('|');

  /// 같은 곳인지. 어디서 열었는지에 따라 묶인 순서나 개수가 달라도 정류장 하나만 같으면 같은 곳이다.
  bool isSamePlace(MergedStop other) =>
      members.any((a) => other.members.any((b) => a.cityCode == b.cityCode && a.nodeId == b.nodeId));

  String get cityLabel => members.map((m) => City.nameOf(m.cityCode)).toSet().join('·');

  String get nodeNoLabel =>
      members.map((m) => m.nodeNo).where((n) => n.isNotEmpty).toSet().join(', ');

  /// 다른 이름으로 등록된 경우 함께 보여준다.
  List<String> get otherNames =>
      members.map((m) => m.name).toSet().where((n) => n != name).toList();

  factory MergedStop.fromJson(Map<String, dynamic> j) => MergedStop(
      (j['members'] as List).map((e) => StopRef.fromJson(Map<String, dynamic>.from(e))).toList());

  Map<String, dynamic> toJson() => {'members': members.map((m) => m.toJson()).toList()};
}

/// 한 번에 받은 도착 정보. [at]은 공공데이터에서 받은 때이고, 남은 시간은 그때 기준이다.
class ArrivalSnapshot {
  final DateTime at;
  final List<Arrival> _arrivals;
  const ArrivalSnapshot(this.at, this._arrivals);

  Duration get age => DateTime.now().difference(at);

  /// 지난 시간만큼 남은 시간을 줄이고, 이미 지나간 버스는 뺀다.
  List<Arrival> get arrivals {
    final passed = age.inSeconds;
    return [
      for (final a in _arrivals)
        if (a.noTime || a.arrTimeSec - passed > -30) a.withArrTime(a.arrTimeSec - passed)
    ];
  }
}

/// 정류장 도착 예정 정보 한 건 (버스 한 대).
class Arrival {
  final String cityCode;
  final String routeId;
  final String routeNo;
  final String routeType;
  final int arrTimeSec;
  final int stopsAway;
  final bool lowFloor;

  /// 공공데이터의 남은 시간을 믿을 수 없는 버스 (기점에서 막 떠났거나 떠나기 전). 몇 정류장 전인지만 보여준다.
  final bool noTime;

  const Arrival({
    required this.cityCode,
    required this.routeId,
    required this.routeNo,
    required this.routeType,
    required this.arrTimeSec,
    required this.stopsAway,
    required this.lowFloor,
    this.noTime = false,
  });

  Arrival withArrTime(int sec) => Arrival(
        cityCode: cityCode,
        routeId: routeId,
        routeNo: routeNo,
        routeType: routeType,
        arrTimeSec: sec < 0 ? 0 : sec,
        stopsAway: stopsAway,
        lowFloor: lowFloor,
        noTime: noTime,
      );

  factory Arrival.fromTago(Map<String, dynamic> j, String cityCode) => Arrival(
        cityCode: cityCode,
        routeId: asString(j['routeid']),
        routeNo: asString(j['routeno']),
        routeType: asString(j['routetp']),
        arrTimeSec: asInt(j['arrtime']) ?? 0,
        stopsAway: asInt(j['arrprevstationcnt']) ?? 0,
        lowFloor: asString(j['vehicletp']).contains('저상'),
        noTime: j['notime'] != null,
      );
}

/// 노선 기본 정보.
class BusRoute {
  final String cityCode;
  final String routeId;
  final String routeNo;
  final String routeType;
  final String startStop;
  final String endStop;
  final String firstBus; // HHmm
  final String lastBus; // HHmm
  final int? intervalMin;

  const BusRoute({
    required this.cityCode,
    required this.routeId,
    required this.routeNo,
    this.routeType = '',
    this.startStop = '',
    this.endStop = '',
    this.firstBus = '',
    this.lastBus = '',
    this.intervalMin,
  });

  factory BusRoute.fromTago(Map<String, dynamic> j, String cityCode) => BusRoute(
        cityCode: cityCode,
        routeId: asString(j['routeid']),
        routeNo: asString(j['routeno']),
        routeType: asString(j['routetp']),
        startStop: asString(j['startnodenm']),
        endStop: asString(j['endnodenm']),
        firstBus: asString(j['startvehicletime']),
        lastBus: asString(j['endvehicletime']),
        intervalMin: asInt(j['intervaltime']),
      );

  factory BusRoute.fromJson(Map<String, dynamic> j) => BusRoute(
        cityCode: j['cityCode'] as String,
        routeId: j['routeId'] as String,
        routeNo: j['routeNo'] as String,
        routeType: j['routeType'] as String? ?? '',
        startStop: j['startStop'] as String? ?? '',
        endStop: j['endStop'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'cityCode': cityCode,
        'routeId': routeId,
        'routeNo': routeNo,
        'routeType': routeType,
        'startStop': startStop,
        'endStop': endStop,
      };

  String get key => '$cityCode:$routeId';
}

/// 한 노선(한 방향)이 기점에서 떠나는 시각.
class Timetable {
  final String routeId;
  final String start; // 떠나는 곳
  final String checked; // 확인한 날 yyyy-MM-dd
  final List<String> times; // HH:mm, 이른 순
  final Set<String> weekdayOnly; // 토·일·공휴일에 쉬는 시각
  final Set<String> schoolOnly; // 방학에도 쉬는 시각
  final String note; // 시간표 화면에 덧붙일 안내
  final List<(String, String)> off; // 방학이라 쉬는 기간 [첫날, 마지막 날] yyyy-MM-dd

  const Timetable({
    required this.routeId,
    required this.start,
    required this.checked,
    required this.times,
    this.weekdayOnly = const {},
    this.schoolOnly = const {},
    this.note = '',
    this.off = const [],
  });

  factory Timetable.fromJson(Map<String, dynamic> j) {
    List<String> list(String key) => (j[key] as List? ?? const []).map(asString).toList();
    return Timetable(
      routeId: asString(j['routeid']),
      start: asString(j['start']),
      checked: asString(j['checked']),
      times: list('times'),
      weekdayOnly: list('weekday').toSet(),
      schoolOnly: list('school').toSet(),
      note: asString(j['note']),
      off: [for (final r in j['off'] as List? ?? const []) (asString((r as List)[0]), asString(r[1]))],
    );
  }

  Map<String, dynamic> toJson() => {
        'routeid': routeId,
        'start': start,
        'checked': checked,
        'times': times,
        'weekday': weekdayOnly.toList(),
        'school': schoolOnly.toList(),
        'note': note,
        'off': [for (final (from, to) in off) [from, to]],
      };

  /// 첫차·막차. 새벽 4시 전은 전날 밤에 이어서 다니는 버스로 본다.
  ({String first, String last})? get span {
    if (times.isEmpty) return null;
    final night = times.where((t) => t.compareTo('04:00') < 0);
    final day = times.where((t) => t.compareTo('04:00') >= 0);
    return (first: (day.isEmpty ? night : day).first, last: (night.isEmpty ? day : night).last);
  }

  bool _runs(String time, DateTime day, Set<String> holidays) =>
      (!weekdayOnly.contains(time) || !isDayOff(day, holidays)) && !_isBreak(day);

  bool _isBreak(DateTime day) {
    final d = day.toIso8601String().substring(0, 10);
    return off.any((r) => r.$1.compareTo(d) <= 0 && d.compareTo(r.$2) <= 0);
  }

  /// 평일 또는 쉬는 날(토·일·공휴일) 하루의 출발 시각
  List<String> timesOn({required bool dayOff}) =>
      dayOff ? times.where((t) => !weekdayOnly.contains(t)).toList() : times;

  /// [now](한국 시각) 뒤에 처음 떠나는 버스. 오늘 더 없으면 다음에 다니는 날의 첫 버스.
  Departure? next(DateTime now, Set<String> holidays) {
    for (var d = 0; d <= 14; d++) {
      final day = DateTime.utc(now.year, now.month, now.day + d);
      for (final t in times) {
        if (d == 0 && t.compareTo(_hm(now)) < 0 || !_runs(t, day, holidays)) continue;
        return Departure(t, day, d, schoolOnly.contains(t));
      }
    }
    return null;
  }

  /// 최근 [within]분 안에 떠난 시각. 아직 도착 정보에 안 잡힌 버스가 있을 수 있다. 자정 전에 떠난 심야 버스도 본다.
  String? justLeft(DateTime now, Set<String> holidays, {int within = 60}) {
    final at = now.hour * 60 + now.minute;
    int ago(String t) => (at - int.parse(t.substring(0, 2)) * 60 - int.parse(t.substring(3))) % 1440;
    String? latest;
    for (final t in times) {
      final a = ago(t);
      if (a == 0 || a > within || latest != null && ago(latest) < a) continue;
      if (_runs(t, now.subtract(Duration(minutes: a)), holidays)) latest = t;
    }
    return latest;
  }

  /// 기점을 떠난 버스가 아직 달리고 있을 수 있는 시간(분). 서버의 MAX_TRIP_MIN과 같다.
  static const maxTripMin = 150;

  /// 시간표로 보아 지금 달리는 버스가 있을 만한지. 쉬는 날인지는 따지지 않고 넉넉하게 본다.
  bool mayBeRunning(DateTime now) => times.any((t) {
        final left = int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3));
        return (now.hour * 60 + now.minute - left) % 1440 <= maxTripMin;
      });

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// 토·일·공휴일인지
bool isDayOff(DateTime day, Set<String> holidays) =>
    day.weekday > DateTime.friday || holidays.contains(day.toIso8601String().substring(0, 10));

/// 기점에서 다음에 떠날 버스
class Departure {
  final String time; // HH:mm
  final DateTime day;
  final int daysLater; // 0: 오늘
  final bool schoolOnly;
  const Departure(this.time, this.day, this.daysLater, this.schoolOnly);

  /// `19시 55분`, `내일 06시 30분`, `월요일 07시 30분`
  String get label {
    final when = switch (daysLater) {
      0 => '',
      1 => '내일 ',
      < 7 => '${'월화수목금토일'[day.weekday - 1]}요일 ',
      _ => '${day.month}월 ${day.day}일 ',
    };
    return '$when${time.substring(0, 2)}시 ${time.substring(3)}분';
  }
}

/// 노선이 지나는 정류장 (순서 포함).
class RouteStop {
  final StopRef stop;
  final int order;
  final String upDown; // 0: 상행, 1: 하행 (도시마다 다를 수 있음)

  const RouteStop(this.stop, this.order, this.upDown);

  factory RouteStop.fromTago(Map<String, dynamic> j, String cityCode) => RouteStop(
        StopRef.fromTago(j, cityCode: cityCode),
        asInt(j['nodeord']) ?? 0,
        asString(j['updowncd']),
      );
}

/// 운행 중인 버스 위치.
class BusLocation {
  final String vehicleNo;
  final double lat;
  final double lng;
  final String nodeId;
  final int nodeOrder;

  const BusLocation({
    required this.vehicleNo,
    required this.lat,
    required this.lng,
    required this.nodeId,
    required this.nodeOrder,
  });

  factory BusLocation.fromTago(Map<String, dynamic> j) => BusLocation(
        vehicleNo: asString(j['vehicleno']),
        lat: asDouble(j['gpslati']) ?? 0,
        lng: asDouble(j['gpslong']) ?? 0,
        nodeId: asString(j['nodeid']),
        nodeOrder: asInt(j['nodeord']) ?? 0,
      );
}

/// 두 좌표 사이 거리(m)
double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLng = (lng2 - lng1) * math.pi / 180;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.sqrt(a));
}
