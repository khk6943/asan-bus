import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/models.dart';

class TagoException implements Exception {
  final String message;
  TagoException(this.message);
  @override
  String toString() => message;
}

/// 버스 정보 서버(저장소의 server/) 클라이언트. 서버가 국토교통부 TAGO 정보를 받아 준다.
///
/// 서버는 받아 둔 정보가 조금 지났으면(stale) 그것부터 주고 뒤에서 새로 받는다.
/// 이때 `wait=1`로 다시 물으면 새 정보가 온다.
class TagoClient {
  final http.Client _http;
  final String _base;

  /// 서버가 못 받았다고 하면 다시 묻기까지 쉬는 시간
  static const retryDelay = Duration(seconds: 1);

  TagoClient({http.Client? httpClient, this._base = serverUrl})
      : _http = httpClient ?? http.Client();

  /// 도시의 모든 정류장 (검색 목록용, 약 2,500개)
  Future<List<StopRef>> allStops(String cityCode) async =>
      (await _get('stops', cityCode)).items.map((j) => StopRef.fromTago(j, cityCode: cityCode)).toList();

  /// 도시의 모든 노선 (검색 목록용, 약 300개)
  Future<List<BusRoute>> allRoutes(String cityCode) async =>
      (await _get('routes', cityCode)).items.map((j) => BusRoute.fromTago(j, cityCode)).toList();

  /// 도착 예정 버스. [onStale]은 새 정보를 기다리는 동안 조금 지난 정보를 먼저 받는다.
  Future<List<Arrival>> arrivals(String cityCode, String nodeId, {void Function(List<Arrival>)? onStale}) =>
      _live('arrivals', cityCode, {'node': nodeId}, onStale, (r) {
        // 서버가 받은 뒤 지난 시간만큼 남은 시간을 줄인다
        return r.items
            .map((j) => Arrival.fromTago(j, cityCode))
            .where((a) => a.arrTimeSec - r.age > -30)
            .map((a) => a.withArrTime(a.arrTimeSec - r.age))
            .toList();
      });

  Future<List<BusLocation>> busLocations(String cityCode, String routeId,
          {void Function(List<BusLocation>)? onStale}) =>
      _live('buses', cityCode, {'route': routeId}, onStale, (r) => r.items.map(BusLocation.fromTago).toList());

  /// 정류장에 서는 모든 노선 (지금 운행 중이 아니어도)
  Future<List<BusRoute>> stopRoutes(String cityCode, String nodeId) async =>
      (await _get('stop-routes', cityCode, {'node': nodeId})).items.map((j) => BusRoute.fromTago(j, cityCode)).toList();

  /// 기점 출발 시간표가 있는 노선들
  Future<({List<Timetable> items, List<String> holidays})> timetables(String cityCode) async {
    final r = await _get('timetables', cityCode);
    return (items: r.items.map(Timetable.fromJson).toList(), holidays: r.holidays);
  }

  Future<BusRoute?> routeInfo(String cityCode, String routeId) async {
    final items = (await _get('route', cityCode, {'route': routeId})).items;
    return items.isEmpty ? null : BusRoute.fromTago(items.first, cityCode);
  }

  Future<List<RouteStop>> routeStops(String cityCode, String routeId) async {
    final items = (await _get('route-stops', cityCode, {'route': routeId})).items;
    return items.map((j) => RouteStop.fromTago(j, cityCode)).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  // ───────── 공통 ─────────

  Future<List<T>> _live<T>(String name, String cityCode, Map<String, String> params,
      void Function(List<T>)? onStale, List<T> Function(ServerReply) parse) async {
    final first = await _get(name, cityCode, params);
    final list = parse(first);
    if (!first.stale) return list;
    onStale?.call(list);
    try {
      return parse(await _get(name, cityCode, {...params, 'wait': '1'}));
    } catch (_) {
      return list; // 새 정보를 못 받으면 조금 지난 정보라도
    }
  }

  Future<ServerReply> _get(String name, String cityCode, [Map<String, String> params = const {}]) async {
    final uri = Uri.parse('$_base/v1/$name').replace(queryParameters: {'city': cityCode, ...params});
    for (var attempt = 1;; attempt++) {
      final http.Response res;
      try {
        // 서버가 TAGO에 여러 번 다시 묻는 시간까지 기다린다
        res = await _http.get(uri).timeout(const Duration(seconds: 45));
      } catch (e) {
        if (attempt < 2 && e is! TimeoutException) continue; // 연결이 끊기면 한 번 더
        throw TagoException('버스 정보를 받지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.');
      }
      if (res.statusCode == 200) return ServerReply.parse(utf8.decode(res.bodyBytes));
      if (res.statusCode == 429) throw TagoException('요청이 너무 많아요. 잠시 후 다시 시도해 주세요.');
      if (res.statusCode >= 500 && attempt < 2) {
        await Future.delayed(retryDelay); // 공공데이터 서버가 잠깐 바쁜 경우가 많다
        continue;
      }
      throw TagoException('버스 정보를 주는 공공데이터 서버가 바빠요. 잠시 후 다시 시도해 주세요. (${res.statusCode})');
    }
  }
}

/// 서버 답: `{"age": 초, "stale": bool, "items": [...]}`
class ServerReply {
  final int age;
  final bool stale;
  final List<Map<String, dynamic>> items;
  final List<String> holidays; // 시간표에만 있다
  const ServerReply(this.age, this.stale, this.items, [this.holidays = const []]);

  factory ServerReply.parse(String body) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      return ServerReply(
        j['age'] as int,
        j['stale'] as bool,
        (j['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(),
        (j['holidays'] as List? ?? const []).cast<String>(),
      );
    } catch (_) {
      throw TagoException('응답을 읽지 못했어요');
    }
  }
}
