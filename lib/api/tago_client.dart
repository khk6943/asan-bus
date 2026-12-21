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

  Future<List<Map<String, dynamic>>> _get(String path, Map<String, String> params) async {
    final key = _key();
    if (key.isEmpty) {
      throw TagoException('API 키가 없어요. 설정에서 공공데이터포털 인증키를 입력해 주세요.');
    }
    // 인코딩된 키(%가 들어간 키)는 그대로, 일반 키는 인코딩해서 붙인다.
    final encodedKey = key.contains('%') ? key : Uri.encodeQueryComponent(key);
    final query = {...params, '_type': 'json'}
        .entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final uri = Uri.parse('$_base/$path?serviceKey=$encodedKey&$query');

    Object? lastError;
    for (var attempt = 0; attempt < 4; attempt++) {
      if (attempt > 0) {
        await Future.delayed(Duration(milliseconds: 400 * attempt));
      }
      try {
        final res = await _http.get(uri).timeout(const Duration(seconds: 10));
        final body = utf8.decode(res.bodyBytes).trim();
        if (body.isEmpty) {
          lastError = TagoException('빈 응답');
          continue;
        }
        return parseItems(body);
      } on TagoException catch (e) {
        if (e.message.contains('키')) rethrow; // 키 오류는 재시도해도 소용없다
        lastError = e;
      } catch (e) {
        lastError = e;
      }
    }
    throw TagoException('버스 정보 서버에 연결하지 못했어요. 잠시 후 다시 시도해 주세요. ($lastError)');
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
        throw TagoException('API 키가 올바르지 않아요. 설정에서 키를 확인해 주세요.');
      }
      throw TagoException('응답을 읽지 못했어요');
    }
    if (decoded is! Map<String, dynamic>) throw TagoException('응답 형식이 달라요');

    final err = decoded['OpenAPI_ServiceResponse'];
    if (err is Map) {
      final header = err['cmmMsgHeader'];
      final code = header is Map ? '${header['returnReasonCode']}' : '';
      if (code == '30' || code == '31' || code == '32') {
        throw TagoException('API 키가 올바르지 않거나 아직 등록 중이에요. 설정에서 키를 확인해 주세요.');
      }
      if (code == '22') {
        throw TagoException('오늘 API 사용 한도를 넘었어요.');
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
