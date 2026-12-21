import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../models/models.dart';
import '../services/alarms.dart';
import '../services/favorites.dart';
import '../widgets/common.dart';
import 'stop_screen.dart';

/// 노선 상세: 지나는 정류장 목록과 지금 버스 위치.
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
  late BusRoute _route = widget.route;
  List<RouteStop>? _stops;
  List<BusLocation> _buses = [];
  Object? _error;
  Timer? _timer;
  final _scroll = ScrollController();
  static const _rowHeight = 64.0;

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onFav);
    alarms.addListener(_onFav);
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _loadBuses());
  }

  @override
  void dispose() {
    _timer?.cancel();
    favorites.removeListener(_onFav);
    alarms.removeListener(_onFav);
    _scroll.dispose();
    super.dispose();
  }

  void _onFav() => setState(() {});

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final results = await Future.wait([
        widget.api.routeInfo(_route.cityCode, _route.routeId),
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
    try {
      final buses = await widget.api.busLocations(_route.cityCode, _route.routeId);
      if (mounted) setState(() => _buses = buses);
    } catch (_) {
      // 위치 정보는 실패해도 정류장 목록은 보여준다
    }
  }

  void _scrollToHighlight() {
    final stops = _stops;
    if (stops == null || widget.highlightNodeIds.isEmpty) return;
    final idx = stops.indexWhere((s) => widget.highlightNodeIds.contains(s.stop.nodeId));
    if (idx < 3) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(((idx - 2) * _rowHeight).clamp(0, _scroll.position.maxScrollExtent));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isFav = favorites.hasRoute(_route);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Row(children: [
            RouteNoBadge(_route.routeNo, _route.routeType),
            const SizedBox(width: 8),
            CityChip(cityName(_route.cityCode)),
          ]),
          actions: [
            IconButton(
              tooltip: isFav ? '즐겨찾기 해제' : '즐겨찾기',
              icon: Icon(isFav ? Icons.star : Icons.star_border, color: isFav ? Colors.amber : null),
              onPressed: () => favorites.toggleRoute(_route),
            ),
            IconButton(tooltip: '새로고침', icon: const Icon(Icons.refresh), onPressed: _loadBuses),
          ],
          bottom: const TabBar(tabs: [Tab(text: '정류장'), Tab(text: '지도')]),
        ),
        body: Column(children: [
          _header(),
          const Divider(height: 1),
          Expanded(
            child: _error != null
                ? ErrorView(_error!, onRetry: _load)
                : _stops == null
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(
                        physics: const NeverScrollableScrollPhysics(),
                        children: [_stopList(), _map()],
                      ),
          ),
        ]),
      ),
    );
  }

  Widget _header() {
    final r = _route;
    final interval = (r.intervalMin ?? 0) > 0 ? ' · 배차 약 ${r.intervalMin}분' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (r.startStop.isNotEmpty)
          Text('${r.startStop} → ${r.endStop}', style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(
          [
            if (r.routeType.isNotEmpty) r.routeType,
            if (r.firstBus.isNotEmpty) '첫차 ${formatHm(r.firstBus)}',
            if (r.lastBus.isNotEmpty) '막차 ${formatHm(r.lastBus)}',
          ].join(' · ') +
              interval,
          style: const TextStyle(fontSize: 13),
        ),
        Text('운행 중 ${_buses.length}대', style: const TextStyle(fontSize: 13, color: Colors.grey)),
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
      itemCount: stops.length,
      itemExtent: _rowHeight,
      itemBuilder: (context, i) {
        final s = stops[i];
        final here = busesAt[s.order] ?? const [];
        final highlight = widget.highlightNodeIds.contains(s.stop.nodeId);
        return InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => StopScreen(stop: MergedStop([s.stop]), api: widget.api)),
          ),
          child: Container(
            color: highlight ? color.withValues(alpha: 0.08) : null,
            child: Row(children: [
              SizedBox(
                width: 56,
                child: Stack(alignment: Alignment.center, children: [
                  Positioned.fill(
                    child: Center(
                      child: Container(
                        width: 4,
                        margin: EdgeInsets.only(
                            top: i == 0 ? _rowHeight / 2 : 0,
                            bottom: i == stops.length - 1 ? _rowHeight / 2 : 0),
                        color: color,
                      ),
                    ),
                  ),
                  if (here.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      child: const Icon(Icons.directions_bus, color: Colors.white, size: 20),
                    )
                  else
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: color, width: 3),
                      ),
                    ),
                ]),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.stop.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: highlight ? FontWeight.bold : FontWeight.normal)),
                    Text(
                      [
                        if (s.stop.nodeNo.isNotEmpty) s.stop.nodeNo,
                        ...here.map((b) => b.vehicleNo),
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              _alightButton(s),
            ]),
          ),
        );
      },
    );
  }

  Widget _alightButton(RouteStop s) {
    final active = alarms.alight?.stop.nodeId == s.stop.nodeId;
    return IconButton(
      tooltip: '여기서 내리기 알림',
      icon: Icon(active ? Icons.hail : Icons.hail_outlined,
          color: active ? const Color(0xFF1E88E5) : Colors.grey),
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
                  ..showSnackBar(SnackBar(content: Text(s.stop.name))),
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
