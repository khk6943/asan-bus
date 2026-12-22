import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import '../services/alarms.dart';
import '../services/favorites.dart';
import '../services/search_index.dart';
import '../widgets/common.dart';
import '../widgets/refresh_strip.dart';
import 'stop_screen.dart';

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
  static const _rowHeight = 60.0;

  late BusRoute _route = widget.route;
  List<RouteStop>? _stops;
  List<BusLocation> _buses = [];
  Object? _error;
  bool _loadingBuses = false;
  bool _showMap = false;
  int _elapsed = 0;
  Timer? _ticker;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onChange);
    alarms.addListener(_onChange);
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_loadingBuses) return;
      setState(() => _elapsed++);
      if (_elapsed >= _period) _loadBuses();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    favorites.removeListener(_onChange);
    alarms.removeListener(_onChange);
    _scroll.dispose();
    super.dispose();
  }

  void _onChange() => setState(() {});

  Future<void> _load() async {
    setState(() => _error = null);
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
      await _loadBuses();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadBuses() async {
    if (_loadingBuses) return;
    setState(() => _loadingBuses = true);
    try {
      void show(List<BusLocation> buses) {
        if (mounted) setState(() => _buses = buses);
      }

      show(await widget.api.busLocations(_route.cityCode, _route.routeId, onStale: show));
    } catch (_) {
      // 위치 정보는 실패해도 정류장 목록은 보여준다
    } finally {
      if (mounted) {
        setState(() {
          _loadingBuses = false;
          _elapsed = 0;
        });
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
    Position? p;
    try {
      p = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(timeLimit: Duration(seconds: 5)));
    } catch (_) {}
    if (p == null) {
      _scrollToHighlight();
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
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text('내 위치에서 가까운 ${stops[best].stop.name} (${bestD.round()}m)'),
            duration: const Duration(seconds: 2)));
    }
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
    return same.firstWhere(
      (r) => n(r.startStop).contains(n(_route.endStop)) || n(_route.endStop).contains(n(r.startStop)),
      orElse: () => same.first,
    );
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
      body: Column(children: [
        _header(),
        RefreshStrip(
          left: '경유 정류장 ${_stops?.length ?? '-'}',
          right: '${_buses.length}대 운행중',
          elapsed: _elapsed,
          period: _period,
          loading: _loadingBuses,
          color: routeColor(_route.routeType),
        ),
        Expanded(
          child: _error != null
              ? ErrorView(_error!, onRetry: _load)
              : _stops == null
                  ? const Center(child: CircularProgressIndicator())
                  : _showMap
                      ? _map()
                      : _stopList(),
        ),
      ]),
    );
  }

  Widget _header() {
    final r = _route;
    final color = routeColor(r.routeType);
    final typeLabel = r.routeType.replaceAll('버스', '');
    // 아산 데이터의 배차간격은 실제와 맞지 않는 값이 많아서 천안만 보여준다
    final showInterval = (r.intervalMin ?? 0) > 0 && r.cityCode == City.cheonan.code;
    final reverse = _reverse;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('${typeLabel.isEmpty ? '' : '$typeLabel '}${r.routeNo}',
              style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          CityChip(cityName(r.cityCode)),
        ]),
        const SizedBox(height: 6),
        if (r.startStop.isNotEmpty)
          Text('${r.startStop} → ${r.endStop}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          [
            if (r.firstBus.isNotEmpty) '첫차 ${formatHm(r.firstBus)}',
            if (r.lastBus.isNotEmpty) '막차 ${formatHm(r.lastBus)}',
          ].join(' · ') +
              (r.firstBus.isNotEmpty ? '  (기점 출발)' : ''),
          style: const TextStyle(fontSize: 14, color: Colors.black87),
        ),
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
                        style: TextStyle(fontSize: 12, color: here.isEmpty ? Colors.grey : color),
                      ),
                    ],
                  ),
                ),
                _alightButton(s),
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

  Widget _alightButton(RouteStop s) {
    final active = alarms.alight?.stop.nodeId == s.stop.nodeId;
    return IconButton(
      tooltip: '여기서 내리기 알림',
      icon: Icon(active ? Icons.hail : Icons.hail_outlined,
          color: active ? const Color(0xFF1E88E5) : Colors.grey.shade400),
      onPressed: () async {
        if (active) {
          alarms.clearAlight();
          return;
        }
        if (!s.stop.hasCoords) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('하차 알림'),
            content: Text('${s.stop.name} 정류장에 가까워지면(약 300m) 알려드릴게요.\n'
                '버스에 탄 뒤 켜 두세요. 화면을 꺼도 알려줘요.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('알림 켜기')),
            ],
          ),
        );
        if (ok == true) {
          await alarms.setAlight(AlightAlarm(routeNo: _route.routeNo, stop: s.stop));
        }
      },
    );
  }

  Widget _map() {
    final stops = _stops!.where((s) => s.stop.hasCoords).toList();
    if (stops.isEmpty) return const EmptyView('지도에 표시할 정류장이 없어요');
    final points = stops.map((s) => LatLng(s.stop.lat, s.stop.lng)).toList();
    final color = routeColor(_route.routeType);
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(32)),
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
                onTap: () => ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(
                    content: Text(s.stop.name),
                    action: SnackBarAction(
                      label: '도착 정보',
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => StopScreen(stop: MergedStop([s.stop]), api: widget.api))),
                    ),
                  )),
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
