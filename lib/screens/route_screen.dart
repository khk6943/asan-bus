import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import '../services/favorites.dart';
import '../services/search_index.dart';
import '../services/location.dart';
import '../services/timetables.dart';
import '../services/visibility.dart';
import '../widgets/common.dart';
import '../widgets/refresh_strip.dart';
import 'stop_screen.dart';
import 'timetable_screen.dart';

/// 노선 상세: 노선 정보, 지나는 정류장 목록과 지금 버스 위치.
class RouteScreen extends StatefulWidget {
  final BusRoute route;
  final TagoClient api;
  final Set<String> highlightNodeIds;
  const RouteScreen({
    required this.route,
    required this.api,
    this.highlightNodeIds = const {},
    super.key,
  });

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  static const _period = 30;
  /// 글자를 크게 쓰는 폰에서는 줄도 높인다
  double get _rowHeight => 60 * math.max(1, MediaQuery.textScalerOf(context).scale(15) / 15);

  late BusRoute _route = widget.route;
  List<RouteStop>? _stops;
  /// 도시별로 받은 버스 위치. 두 도시를 다니는 노선은 도시마다 다른 버스가 나온다.
  final Map<String, ({List<BusLocation> buses, DateTime at})> _located = {};
  Object? _error;
  bool _loadingBuses = false;
  bool _showMap = false;
  int _elapsed = 0;
  Timer? _ticker;
  late final AppLifecycleListener _lifecycle;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onChange);
    timetables.addListener(_onChange);
    timetables.refreshIfOld(widget.api);
    _load();
    // 앱을 다시 열면 기다리지 않고 바로 새로 받는다
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_stops != null && isBeingViewed(context)) _loadBuses();
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_loadingBuses) return;
      _elapsed++;
      if (!isBeingViewed(context)) return;
      setState(() {});
      if (_elapsed < _period) return;
      if (_stops?.isNotEmpty ?? false) {
        _loadBuses();
      } else if (_stops != null || _error != null) {
        _elapsed = 0;
        _load(); // 정류장 목록을 못 받았거나 비어 있으면 스스로 다시 받는다
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _lifecycle.dispose();
    favorites.removeListener(_onChange);
    timetables.removeListener(_onChange);
    _scroll.dispose();
    super.dispose();
  }

  void _onChange() => setState(() {});

  Future<void> _load() async {
    setState(() => _error = null);
    unawaited(_loadBuses()); // 정류장 목록을 기다리지 않고 함께 받는다
    try {
      final results = await Future.wait([
        widget.api.routeInfo(_route.cityCode, _route.routeId).catchError((_) => null),
        widget.api.routeStops(_route.cityCode, _route.routeId),
      ]);
      if (!mounted) return;
      setState(() {
        final info = results[0] as BusRoute?;
        if (info != null) _route = info;
        _stops = results[1] as List<RouteStop>;
      });
      _scrollToHighlight();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  List<BusRoute> get _sources => [_route, ?searchIndex.otherCity(_route)];

  List<BusLocation> get _buses => [for (final l in _located.values) ...l.buses];

  /// 떠날 시각이 이만큼(분) 지날 때까지는 기점의 버스가 늦게 떠나는 것일 수 있다
  static const _lateMin = 5;

  /// 기점에 서서 출발을 기다리는 버스. TAGO는 이런 버스도 첫 정류장에 있는 버스로 알려준다(2026-12-24 천안 10번).
  /// 방금 떠나 아직 두 번째 정류장에 못 간 버스도 똑같이 나오므로, 떠날 시각 바로 뒤에는 거리도 본다.
  bool _isWaiting(BusLocation b) {
    final origin = _stops?.firstOrNull;
    final table = timetables.of(_route);
    if (table == null || b.nodeOrder > (origin?.order ?? 1)) return false;
    if (table.justLeft(koreaNow(), timetables.holidays, within: _lateMin) == null) return true;
    return origin != null &&
        b.lat != 0 &&
        distanceMeters(b.lat, b.lng, origin.stop.lat, origin.stop.lng) <= 150;
  }

  /// 기점에서 다음에 떠날 버스. 떠날 시각이 막 지났는데 버스가 아직 기점에 있으면 그 시각.
  Departure? _nextDeparture(Timetable table) {
    final now = koreaNow();
    final due = table.justLeft(now, timetables.holidays, within: _lateMin);
    if (due != null && _buses.any(_isWaiting)) {
      // 막 떠난 버스가 따로 있으면, 서 있는 버스는 그다음 차다
      final origin = _stops?.firstOrNull?.order ?? 1;
      final gone = _buses.any((b) => !_isWaiting(b) && b.nodeOrder <= origin + 10);
      if (!gone) return Departure(due, now, 0, table.schoolOnly.contains(due));
    }
    return table.next(now, timetables.holidays);
  }

  /// `1대 운행중`, `1대 운행중 · 1대 대기`
  String get _busCount {
    final waiting = _buses.where(_isWaiting).length;
    final running = _buses.length - waiting;
    return waiting == 0 ? '$running대 운행중' : '$running대 운행중 · $waiting대 대기';
  }

  /// 믿을 만한 버스 위치가 모두 있는지
  bool get _busesKnown => _sources.every((r) => _located.containsKey(r.cityCode));

  Future<void> _loadBuses() async {
    if (_loadingBuses) return;
    setState(() => _loadingBuses = true);
    await Future.wait(_sources.map(_locate));
    if (!mounted) return;
    setState(() {
      _loadingBuses = false;
      _elapsed = 0;
    });
  }

  Future<void> _locate(BusRoute r) async {
    void show(List<BusLocation> buses) {
      if (mounted) setState(() => _located[r.cityCode] = (buses: buses, at: DateTime.now()));
    }

    try {
      show(await widget.api.busLocations(r.cityCode, r.routeId, onStale: show));
    } catch (_) {
      // 위치 정보는 실패해도 정류장 목록은 보여준다. 오래된 버스 위치는 지운다
      final at = _located[r.cityCode]?.at;
      if (mounted && at != null && DateTime.now().difference(at) > const Duration(minutes: 3)) {
        setState(() => _located.remove(r.cityCode));
      }
    }
  }

  void _scrollToIndex(int idx) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final target = ((idx - 2) * _rowHeight).clamp(0.0, _scroll.position.maxScrollExtent);
      _scroll.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  void _scrollToHighlight() {
    final stops = _stops;
    if (stops == null || widget.highlightNodeIds.isEmpty) return;
    final idx = stops.indexWhere((s) => widget.highlightNodeIds.contains(s.stop.nodeId));
    if (idx >= 0) _scrollToIndex(idx);
  }

  /// "이동": 내 위치에서 가장 가까운 정류장으로
  Future<void> _jumpToNearest() async {
    final stops = _stops;
    if (stops == null || stops.isEmpty) return;
    final (position: p, :problem) = await findMyLocation(timeLimit: const Duration(seconds: 5));
    if (!mounted) return;
    if (p == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$problem 가까운 정류장으로 갈 수 없어요')));
      return;
    }
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < stops.length; i++) {
      final d = distanceMeters(p.latitude, p.longitude, stops[i].stop.lat, stops[i].stop.lng);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (_showMap) setState(() => _showMap = false);
    _scrollToIndex(best);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text('${problem == null ? '내 위치' : '조금 전 위치'}에서 가까운 ${stops[best].stop.name} (${bestD.round()}m)'),
          duration: const Duration(seconds: 2)));
  }

  /// 같은 번호의 반대 방향 노선 (기점·종점이 서로 바뀐 것)
  BusRoute? get _reverse {
    if (!searchIndex.ready || _route.startStop.isEmpty) return null;
    final same = searchIndex
        .searchRoutes(_route.routeNo)
        .where((r) => r.routeNo == _route.routeNo && r.cityCode == _route.cityCode && r.routeId != _route.routeId)
        .toList();
    if (same.isEmpty) return null;
    String n(String s) => SearchIndex.normalize(s).replaceAll('건너', '').replaceAll(RegExp(r'[()]'), '');
    // 이름이 조금 달라 못 찾으면, 같은 곳에서 떠나는(같은 방향) 노선은 빼고 고른다
    return same.where((r) => n(r.startStop).contains(n(_route.endStop)) || n(_route.endStop).contains(n(r.startStop))).firstOrNull ??
        same.where((r) => n(r.startStop) != n(_route.startStop)).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final isFav = favorites.hasRoute(_route);
    return Scaffold(
      appBar: AppBar(
        title: Text(_route.routeNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22)),
        actions: [
          IconButton(
            tooltip: isFav ? '즐겨찾기 해제' : '즐겨찾기',
            icon: Icon(isFav ? Icons.star : Icons.star_border, color: isFav ? Colors.amber : null),
            onPressed: () => favorites.toggleRoute(_route),
          ),
          IconButton(tooltip: '새로고침', icon: const Icon(Icons.refresh), onPressed: _loadBuses),
          IconButton(
            tooltip: '처음 화면',
            icon: const Icon(Icons.home_outlined),
            onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
          ),
        ],
      ),
      floatingActionButton: _showMap || _stops == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'jump',
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF1E88E5),
              onPressed: _jumpToNearest,
              icon: const Icon(Icons.my_location),
              label: const Text('내 위치로'),
            ),
      // 글자를 아주 크게 쓰는 작은 폰에서는 위쪽 정보를 밀어서 보고, 목록 자리를 남긴다
      body: LayoutBuilder(builder: (_, body) => Column(children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: body.maxHeight * 0.5),
          child: SingleChildScrollView(child: _header()),
        ),
        RefreshStrip(
          left: '경유 정류장 ${_stops?.length ?? '-'}',
          right: _busesKnown ? _busCount : '버스 위치 확인 중',
          elapsed: _elapsed,
          period: _period,
          loading: _loadingBuses,
          color: routeColor(_route.routeType),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (_, space) => Column(children: [
              // 글자를 아주 크게 쓰는 폰에서도 목록 자리를 남긴다
              if (_departureCard() case final card?)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: space.maxHeight * 0.6),
                  child: SingleChildScrollView(child: card),
                ),
              Expanded(
                child: _error != null
                    ? Center(child: SingleChildScrollView(child: ErrorView(_error!, onRetry: _load)))
                    : _stops == null
                        ? const Center(child: CircularProgressIndicator())
                        : _showMap
                            ? _map()
                            : _stopList(),
              ),
            ]),
          ),
        ),
      ])),
    );
  }

  Widget _header() {
    final r = _route;
    final color = routeColor(r.routeType);
    final typeLabel = r.routeType.replaceAll('버스', '');
    final reverse = _reverse;
    final table = timetables.of(r);
    // 아산 데이터의 배차간격은 실제와 맞지 않는 값이 많아서 천안만 보여준다.
    // 시간표가 있으면 시간표와 다른 말을 할 수 있어서 (900번: 약 30분, 시간표로는 10~20분) 없는 노선에만 보여준다
    final showInterval = table == null && (r.intervalMin ?? 0) > 0 && r.cityCode == City.cheonan.code;
    // 천안 쪽 TAGO의 첫차·막차는 옛날 값이 있어서 시간표가 있으면 시간표를 따른다
    final first = table?.span?.first ?? r.firstBus;
    final last = table?.span?.last ?? r.lastBus;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${typeLabel.isEmpty ? '' : '$typeLabel '}${r.routeNo}',
                  style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.bold)),
              CityChip(cityName(r.cityCode)),
            ]),
          ),
          if (table != null)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => TimetableScreen(route: _route, table: table))),
              icon: const Icon(Icons.schedule, size: 18),
              label: const Text('운행시간표', style: TextStyle(fontSize: 14)),
            ),
        ]),
        const SizedBox(height: 6),
        if (r.startStop.isNotEmpty)
          Text('${r.startStop} → ${r.endStop}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          [
            if (first.isNotEmpty) '첫차 ${formatHm(first)}',
            if (last.isNotEmpty) '막차 ${formatHm(last)}',
          ].join(' · ') +
              (first.isNotEmpty ? '  (기점 출발)' : ''),
          style: const TextStyle(fontSize: 14, color: Colors.black87),
        ),
        // 운행 중인 버스가 있든 없든 맞는 말이라서 늘 보여준다
        if ((table == null ? null : _nextDeparture(table)) case final next?)
          Text('다음 출발 ${next.label}', style: const TextStyle(fontSize: 14, color: Colors.black87)),
        if (showInterval)
          Text('배차간격 약 ${r.intervalMin}분', style: const TextStyle(fontSize: 14, color: Colors.black87)),
        const SizedBox(height: 10),
        Row(children: [
          HeaderButton('정류장 목록', Icons.format_list_bulleted, () => setState(() => _showMap = false),
              selected: !_showMap),
          HeaderButton('운행경로', Icons.map_outlined, () => setState(() => _showMap = true), selected: _showMap),
          HeaderButton(
            '반대 방향',
            Icons.swap_horiz,
            reverse == null
                ? null
                : () => Navigator.pushReplacement(
                    context, MaterialPageRoute(builder: (_) => RouteScreen(route: reverse, api: widget.api))),
          ),
        ]),
      ]),
    );
  }

  /// 올 버스가 없으면 기점에서 언제 떠나는지 크게 보여준다.
  /// 정류장에서 들어왔으면 그 정류장을 아직 안 지난 버스만 "올 버스"로 본다.
  /// 떴다가 사라지지 않게, 올 버스가 없다고 확인된 뒤에만 보여준다. 시간표로 보아 달리는 버스가
  /// 있을 수 없는 때(첫차 전, 막차가 끝난 뒤)는 버스 위치를 기다리지 않는다.
  Widget? _departureCard() {
    final stops = _stops;
    final table = timetables.of(_route);
    if (table == null) return null;
    final fromStop = widget.highlightNodeIds.isNotEmpty;
    final here = stops?.where((s) => widget.highlightNodeIds.contains(s.stop.nodeId)).lastOrNull;
    // 내 정류장이 몇 번째인지 아직 모르면 버스가 지나갔는지도 모른다
    final canTell = !fromStop || stops != null;
    final running = _buses.where((b) => !_isWaiting(b)).toList();
    if (canTell && running.any((b) => here == null || b.nodeOrder <= here.order)) return null;
    final now = koreaNow();
    final sure = _busesKnown && (canTell || running.isEmpty);
    if (!sure && (running.isNotEmpty || table.mayBeRunning(now))) return null;
    final next = _nextDeparture(table);
    if (next == null) return null;
    final left = table.justLeft(now, timetables.holidays);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFE3F2FD),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF90CAF9)),
      ),
      child: Column(children: [
        Text('출발 대기 : ${next.label}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: Color(0xFF1565C0))),
        const SizedBox(height: 2),
        Text(table.start,
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          [
            if (left != null && left != next.time) '앞차 $left 출발',
            if (next.schoolOnly) '방학에는 쉬어요',
            if (table.note.isNotEmpty && isDayOff(next.day, timetables.holidays)) '쉬는 날은 다를 수 있어요',
            '${formatChecked(table.checked)} 기준 시간표',
          ].join(' · '),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
      ]),
    );
  }

  Widget _stopList() {
    final stops = _stops!;
    if (stops.isEmpty) return const EmptyView('정류장 정보가 없어요');
    final busesAt = <int, List<BusLocation>>{};
    for (final b in _buses) {
      busesAt.putIfAbsent(b.nodeOrder, () => []).add(b);
    }
    final color = routeColor(_route.routeType);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: stops.length,
      itemExtent: _rowHeight,
      itemBuilder: (context, i) {
        final s = stops[i];
        final here = busesAt[s.order] ?? const [];
        final highlight = widget.highlightNodeIds.contains(s.stop.nodeId);
        return Material(
          color: highlight ? color.withValues(alpha: 0.08) : Colors.white,
          child: InkWell(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => StopScreen(stop: MergedStop([s.stop]), api: widget.api)),
            ),
            child: Container(
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE)))),
              child: Row(children: [
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.stop.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: highlight ? const Color(0xFFE53935) : Colors.black87,
                          )),
                      Text(
                        [
                          if (s.stop.nodeNo.isNotEmpty) '[${s.stop.nodeNo}]',
                          ...here.map((b) => b.vehicleNo),
                        ].join('  '),
                        // 기점에 버스가 여러 대 서 있어도 줄을 넘치지 않게
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: here.isEmpty ? Colors.grey : color),
                      ),
                    ],
                  ),
                ),
                _lineCell(i, stops.length, here.isNotEmpty, color),
              ]),
            ),
          ),
        );
      },
    );
  }

  /// 오른쪽 노선 선 + 버스 아이콘
  Widget _lineCell(int i, int count, bool busHere, Color color) => SizedBox(
        width: 48,
        height: _rowHeight,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(
            child: Center(
              child: Container(
                width: 5,
                height: double.infinity,
                margin: EdgeInsets.only(
                    top: i == 0 ? _rowHeight / 2 : 0, bottom: i == count - 1 ? _rowHeight / 2 : 0),
                color: color,
              ),
            ),
          ),
          if (busHere)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle, boxShadow: const [
                BoxShadow(blurRadius: 3, color: Colors.black26),
              ]),
              child: const Icon(Icons.directions_bus, color: Colors.white, size: 18),
            )
          else
            Container(width: 14, height: 4, color: color),
        ]),
      );

  Widget _map() {
    final stops = _stops!.where((s) => s.stop.hasCoords).toList();
    if (stops.isEmpty) return const EmptyView('지도에 표시할 정류장이 없어요');
    final points = stops.map((s) => LatLng(s.stop.lat, s.stop.lng)).toList();
    final color = routeColor(_route.routeType);
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(32), maxZoom: 17),
      ),
      children: [
        osmTileLayer(),
        PolylineLayer(polylines: [Polyline(points: points, strokeWidth: 4, color: color)]),
        MarkerLayer(markers: [
          for (final s in stops)
            Marker(
              point: LatLng(s.stop.lat, s.stop.lng),
              width: 14,
              height: 14,
              child: GestureDetector(
                onTap: () {
                  // 안내줄은 이 화면을 닫은 뒤에도 잠깐 남아 있어서, 이 화면 없이도 열 수 있게 한다
                  final navigator = Navigator.of(context);
                  final api = widget.api;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(
                      content: Text(s.stop.name),
                      action: SnackBarAction(
                        label: '도착 정보',
                        onPressed: () => navigator.push(
                            MaterialPageRoute(builder: (_) => StopScreen(stop: MergedStop([s.stop]), api: api))),
                      ),
                    ));
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 3),
                  ),
                ),
              ),
            ),
          for (final b in _buses.where((b) => b.lat != 0))
            Marker(
              point: LatLng(b.lat, b.lng),
              width: 32,
              height: 32,
              child: Container(
                decoration: BoxDecoration(color: color, shape: BoxShape.circle, boxShadow: const [
                  BoxShadow(blurRadius: 4, color: Colors.black26),
                ]),
                child: const Icon(Icons.directions_bus, color: Colors.white, size: 20),
              ),
            ),
        ]),
        SimpleAttributionLayer.singleLink(text: mapAttribution),
      ],
    );
  }
}
