import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/models.dart';

class TagoException implements Exception {
  final String message;

  /// 키 오류·사용량 초과처럼 다시 시도해도 소용없는 오류
  final bool isFatal;
  TagoException(this.message, {this.isFatal = false});
  @override
  String toString() => message;
}

/// 국토교통부 TAGO 버스 API 클라이언트.
///
/// TAGO는 가끔 빈 응답을 주거나 연결을 끊기 때문에 몇 번 다시 시도한다.
class TagoClient {
  static const _base = 'https://apis.data.go.kr/1613000';

  final http.Client _http;
  final String Function() _key;

  TagoClient({http.Client? httpClient, String Function()? apiKey})
      : _http = httpClient ?? http.Client(),
        _key = apiKey ?? (() => ApiKeyStore.current);

  // ───────── 정류장 ─────────

  /// 정류장 이름 또는 번호로 검색 (한 도시)
  Future<List<StopRef>> searchStops(String cityCode, String query) async {
    final isNumber = RegExp(r'^\d+$').hasMatch(query);
    final items = await _get('BusSttnInfoInqireService/getSttnNoList', {
      'cityCode': cityCode,
      if (isNumber) 'nodeNo': query else 'nodeNm': query,
      'numOfRows': '100',
    });
    return items.map((j) => StopRef.fromTago(j, cityCode: cityCode)).toList();
  }

  /// 도시의 모든 정류장 (검색 목록용, 약 2,500개)
  Future<List<StopRef>> allStops(String cityCode) async {
    final items = await _get('BusSttnInfoInqireService/getSttnNoList',
        {'cityCode': cityCode, 'numOfRows': '10000', 'pageNo': '1'}, bulk: true);
    return items.map((j) => StopRef.fromTago(j, cityCode: cityCode)).toList();
  }

  /// 도시의 모든 노선 (검색 목록용, 약 300개)
  Future<List<BusRoute>> allRoutes(String cityCode) async {
    final items = await _get('BusRouteInfoInqireService/getRouteNoList',
        {'cityCode': cityCode, 'numOfRows': '2000', 'pageNo': '1'}, bulk: true);
    return items.map((j) => BusRoute.fromTago(j, cityCode)).toList();
  }

  /// 좌표 주변 정류장 (아산·천안만 남긴다)
  Future<List<StopRef>> nearbyStops(double lat, double lng) async {
    final items = await _get('BusSttnInfoInqireService/getCrdntPrxmtSttnList', {
      'gpsLati': lat.toString(),
      'gpsLong': lng.toString(),
      'numOfRows': '100',
    });
    return items
        .map((j) => StopRef.fromTago(j))
        .where((s) => City.isSupported(s.cityCode))
        .toList();
  }

  // ───────── 도착 ─────────

  Future<List<Arrival>> arrivals(String cityCode, String nodeId) async {
    final items = await _get('ArvlInfoInqireService/getSttnAcctoArvlPrearngeInfoList', {
      'cityCode': cityCode,
      'nodeId': nodeId,
      'numOfRows': '100',
    });
    return items.map((j) => Arrival.fromTago(j, cityCode)).toList();
  }

  // ───────── 노선 ─────────

  Future<List<BusRoute>> searchRoutes(String cityCode, String routeNo) async {
    final items = await _get('BusRouteInfoInqireService/getRouteNoList', {
      'cityCode': cityCode,
      'routeNo': routeNo,
      'numOfRows': '200',
    });
    return items.map((j) => BusRoute.fromTago(j, cityCode)).toList();
  }

  Future<BusRoute?> routeInfo(String cityCode, String routeId) async {
    final items = await _get('BusRouteInfoInqireService/getRouteInfoIem', {
      'cityCode': cityCode,
      'routeId': routeId,
    });
    return items.isEmpty ? null : BusRoute.fromTago(items.first, cityCode);
  }

  Future<List<RouteStop>> routeStops(String cityCode, String routeId) async {
    final items = await _get('BusRouteInfoInqireService/getRouteAcctoThrghSttnList', {
      'cityCode': cityCode,
      'routeId': routeId,
      'numOfRows': '500',
    });
    final list = items.map((j) => RouteStop.fromTago(j, cityCode)).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  Future<List<BusLocation>> busLocations(String cityCode, String routeId) async {
    final items = await _get('BusLcInfoInqireService/getRouteAcctoBusLcList', {
      'cityCode': cityCode,
      'routeId': routeId,
      'numOfRows': '100',
    });
    return items.map(BusLocation.fromTago).toList();
  }

  // ───────── 공통 ─────────

  /// [bulk]: 전체 목록처럼 큰 요청. 중복 요청 없이 오래 기다리고 몇 번만 다시 시도한다.
  Future<List<Map<String, dynamic>>> _get(String path, Map<String, String> params,
      {bool bulk = false}) async {
    final key = _key();
    if (key.isEmpty) {
      throw TagoException('API 키가 없어요. 설정에서 공공데이터포털 인증키를 입력해 주세요.', isFatal: true);
    }
    // 인코딩된 키(%가 들어간 키)는 그대로, 일반 키는 인코딩해서 붙인다.
    final encodedKey = key.contains('%') ? key : Uri.encodeQueryComponent(key);
    final query = {...params, '_type': 'json'}
        .entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final uri = Uri.parse('$_base/$path?serviceKey=$encodedKey&$query');

    if (bulk) return _bulk(uri);
    return _hedged(uri);
  }

  Future<List<Map<String, dynamic>>> _bulk(Uri uri) async {
    Object? lastError;
    for (var attempt = 0; attempt < 6; attempt++) {
      if (attempt > 0) await Future.delayed(Duration(milliseconds: 700 * attempt));
      try {
        return await _fetchOnce(uri, timeout: const Duration(seconds: 45));
      } on TagoException catch (e) {
        if (e.isFatal) rethrow;
        lastError = e;
      } catch (e) {
        lastError = e;
      }
    }
    throw TagoException('목록을 받지 못했어요 ($lastError)');
  }

  /// 한 번 요청하고 결과를 해석한다. 빈 응답·서버 혼잡은 예외로 던진다.
  Future<List<Map<String, dynamic>>> _fetchOnce(Uri uri, {Duration timeout = attemptTimeout}) async {
    final res = await _http.get(uri).timeout(timeout);
    final body = utf8.decode(res.bodyBytes).trim();
    if (body.isEmpty) throw TagoException('빈 응답');
    return parseItems(body);
  }

  /// 한 번 시도할 때 기다리는 최대 시간
  static const attemptTimeout = Duration(seconds: 8);

  /// 응답이 늦으면 같은 요청을 하나 더 보내는 시간 (먼저 온 답을 쓴다)
  static const hedgeDelays = [Duration(milliseconds: 1800), Duration(milliseconds: 4000)];
  static const maxAttempts = 5;

  /// TAGO 서버는 같은 요청도 어떤 때는 1초, 어떤 때는 10초 넘게 걸리거나
  /// 연결을 끊는다(2026-12-22 측정). 그래서
  /// - 실패하면 바로 다시 보내고
  /// - 오래 걸리면 기다리는 동안 하나를 더 보내서 먼저 오는 답을 쓴다.
  Future<List<Map<String, dynamic>>> _hedged(Uri uri) {
    final done = Completer<List<Map<String, dynamic>>>();
    var started = 0;
    var inFlight = 0;
    Object? lastError;
    final timers = <Timer>[];

    void finishError(Object e) {
      if (done.isCompleted) return;
      for (final t in timers) {
        t.cancel();
      }
      done.completeError(e);
    }

    void launch() {
      if (done.isCompleted || started >= maxAttempts) return;
      started++;
      inFlight++;
      _fetchOnce(uri).then((items) {
        inFlight--;
        if (done.isCompleted) return;
        for (final t in timers) {
          t.cancel();
        }
        done.complete(items);
      }, onError: (Object e) {
        inFlight--;
        if (done.isCompleted) return;
        lastError = e;
        if (e is TagoException && e.isFatal) {
          finishError(e);
        } else if (started < maxAttempts) {
          // 짧게 쉬고 바로 다시
          timers.add(Timer(Duration(milliseconds: 150 * started), launch));
        } else if (inFlight == 0) {
          finishError(TagoException('버스 정보 서버가 응답하지 않아요. 잠시 후 다시 시도해 주세요. ($lastError)'));
        }
      });
    }

    launch();
    for (final d in hedgeDelays) {
      timers.add(Timer(d, () {
        if (inFlight > 0) launch();
      }));
    }
    return done.future;
  }

  /// TAGO JSON 응답에서 item 목록을 꺼낸다.
  /// - 결과가 없으면 items가 빈 문자열("")
  /// - 결과가 하나면 item이 리스트가 아닌 객체
  static List<Map<String, dynamic>> parseItems(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      if (body.contains('SERVICE_KEY')) {
        throw TagoException('API 키가 올바르지 않아요. 설정에서 키를 확인해 주세요.', isFatal: true);
      }
      throw TagoException('응답을 읽지 못했어요');
    }
    if (decoded is! Map<String, dynamic>) throw TagoException('응답 형식이 달라요');

    final err = decoded['OpenAPI_ServiceResponse'];
    if (err is Map) {
      final header = err['cmmMsgHeader'];
      final code = header is Map ? '${header['returnReasonCode']}' : '';
      if (code == '30' || code == '31' || code == '32') {
        throw TagoException('API 키가 올바르지 않거나 아직 등록 중이에요. 설정에서 키를 확인해 주세요.', isFatal: true);
      }
      if (code == '22') {
        throw TagoException('오늘 API 사용 한도를 넘었어요.', isFatal: true);
      }
      throw TagoException('API 오류 ($code)');
    }

    final response = decoded['response'];
    if (response is! Map) throw TagoException('응답 형식이 달라요');
    final header = response['header'];
    if (header is Map && header['resultCode'] != null && '${header['resultCode']}' != '00') {
      throw TagoException('API 오류: ${header['resultMsg']}');
    }
    final items = (response['body'] as Map?)?['items'];
    if (items is! Map) return const [];
    final item = items['item'];
    if (item is List) {
      return item.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    }
    if (item is Map) return [Map<String, dynamic>.from(item)];
    return const [];
  }
}
