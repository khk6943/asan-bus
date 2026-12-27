import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../models/models.dart';
import '../services/arrival_loader.dart';
import '../services/favorites.dart';
import '../services/search_index.dart';
import '../services/stop_merger.dart';
import '../services/timetables.dart';
import '../services/visibility.dart';
import '../widgets/common.dart';
import '../widgets/refresh_strip.dart';
import 'route_screen.dart';

/// 정류장 도착 정보. 아산·천안 버스를 한 화면에 함께 보여준다.
class StopScreen extends StatefulWidget {
  final MergedStop stop;
  final TagoClient api;
  const StopScreen({required this.stop, required this.api, super.key});

  @override
  State<StopScreen> createState() => _StopScreenState();
}

class _StopScreenState extends State<StopScreen> {
  late MergedStop _stop = widget.stop;
  /// 지금 알고 있는 도착 정보. 매초 다시 계산해서 남은 시간이 줄어들고, 너무 오래되면 사라진다.
  List<RouteArrivals>? _arrivals;
  Duration? _age;
  Set<String> _known = const {}; // 도착 정보를 아는 정류장 (StopRef.key)
  final Set<String> _failed = {};
  Object? _error;
  bool _loading = false;
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;
  static const _period = 30;
  int _elapsed = 0;
  bool _showMap = false;

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onFav);
    timetables.addListener(_onFav);
    timetables.refreshIfOld(widget.api);
    _init();
    // 앱을 다시 열면 기다리지 않고 바로 새로 받는다
    _lifecycle = AppLifecycleListener(onResume: () {
      if (isBeingViewed(context)) _refresh();
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_loading) _elapsed++;
      if (!isBeingViewed(context)) return;
      setState(_readKnown);
      if (!_loading && _elapsed >= _period) _refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    favorites.removeListener(_onFav);
    timetables.removeListener(_onFav);
    super.dispose();
  }

  void _onFav() => setState(() {});

  /// 이 정류장에 서는 모든 노선 ("도시:노선id" → 노선)
  final Map<String, BusRoute> _routes = {};

  /// 노선마다 도착 정보를 물어볼 정류장. 두 도시를 다니는 노선은 둘이다
  final Map<String, Set<String>> _stopsOfRoute = {};

  Future<void> _loadRoutes(StopRef m, Set<String>? only) async {
    try {
      final routes = StopRoutesCache.get(m) ?? await StopRoutesCache.load(widget.api, m);
      if (!mounted) return;
      setState(() {
        for (final r in routes) {
          if (!(only?.contains(sharedRouteId(r.routeId)) ?? true)) continue;
          _routes[r.key] = r;
          _stopsOfRoute.putIfAbsent(sharedRouteId(r.routeId), () => {}).add(m.key);
        }
      });
    } catch (_) {
      // 못 받으면 오는 버스만 보여주고, 다음 새로고침 때 다시 받는다
    }
  }

  void _readKnown() {
    final known = knownArrivals(_stop);
    _arrivals = known?.list;
    _age = known?.age;
    _known = known?.stops ?? const {};
  }

  Future<void> _init() async {
    // 1) 최근에 받은 정보가 있으면 바로 보여준다
    _applyCounterpartFromCache();
    setState(_readKnown);
    // 2) 도착 정보 요청과 "다른 도시 같은 정류장" 찾기를 동시에
    await Future.wait([_refresh(), _findCounterpart()]);
  }

  void _applyCounterpartFromCache() {
    if (_stop.members.length != 1 || !CounterpartCache.has(_stop.primary)) return;
    final other = CounterpartCache.get(_stop.primary);
    if (other == null) return;
    _stop = MergedStop([..._stop.members, other]);
    unawaited(favorites.upgradeStop(_stop));
  }

  Future<void> _findCounterpart() async {
    if (_stop.members.length != 1 || !_stop.primary.hasCoords) return;
    if (CounterpartCache.has(_stop.primary)) return;
    try {
      await searchIndex.ensureReady(widget.api);
      final nearby = searchIndex.nearby(_stop.lat, _stop.lng, radius: StopMerger.sameIdMeters);
      final merged = StopMerger.attachCounterpart(_stop, nearby);
      final other = merged.members.length > 1 ? merged.members.last : null;
      if (other != null || searchIndex.hasAllCities) CounterpartCache.put(_stop.primary, other);
      if (!mounted || other == null) return;
      final before = {for (final s in arrivalSources(_stop)) s.stop.key};
      setState(() => _stop = merged);
      // 예전 즐겨찾기를 통합 정류장으로 바꿔 둔다
      await favorites.upgradeStop(merged);
      await Future.wait(arrivalSources(merged).where((s) => !before.contains(s.stop.key)).map(_fetch));
    } catch (_) {
      // 못 찾아도 원래 정류장 정보는 보여준다
    }
  }

  /// 한 도시 정류장의 도착 정보를 받아서, 오는 대로 화면에 반영한다.
  Future<bool> _fetch(({StopRef stop, Set<String>? only}) source) async {
    final m = source.stop;
    unawaited(_loadRoutes(m, source.only));
    try {
      await refreshStopArrivals(widget.api, m, onUpdate: () {
        if (!mounted) return;
        setState(() {
          _readKnown();
          _error = null;
          _failed.remove(m.key);
        });
      });
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _failed.add(m.key);
        });
      }
      return false;
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    final ok = await Future.wait(arrivalSources(_stop).map(_fetch));
    if (!mounted) return;
    setState(() {
      _loading = false;
      // 하나도 못 받았으면 30초를 기다리지 않고 곧 다시 받는다
      _elapsed = ok.any((x) => x) ? 0 : _period - 5;
      if (ok.any((x) => x)) _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isFav = favorites.hasStop(_stop);
    return Scaffold(
      appBar: AppBar(
        title: const Text('정류장'),
        actions: [
          IconButton(
            tooltip: isFav ? '즐겨찾기 해제' : '즐겨찾기',
            icon: Icon(isFav ? Icons.star : Icons.star_border,
                color: isFav ? Colors.amber : null),
            onPressed: () => favorites.toggleStop(_stop),
          ),
          IconButton(
            tooltip: '새로고침',
            icon: _loading
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
            onPressed: _loading ? null : _refresh,
          ),
        ],
      ),
      body: Column(children: [
        _header(),
        RefreshStrip(
          left: _routes.isEmpty
              ? '도착 예정 ${_arrivals?.length ?? 0}개 노선'
              : '전체 ${_waiting.length + (_arrivals?.length ?? 0)}개 중 ${_arrivals?.length ?? 0}개 오는 중',
          right: '곧 도착 ${_soonCount()}대',
          elapsed: _elapsed,
          period: _period,
          loading: _loading,
          color: const Color(0xFF1E88E5),
        ),
        if (!_showMap && _age != null) _ageLine(_age!),
        Expanded(child: _showMap ? _map() : _body()),
      ]),
    );
  }

  List<BusRoute> get _waiting => waitingRoutes(_routes.values, _arrivals ?? const []);

  /// 도착 정보가 언제 것인지 늘 보여준다. 1분쯤 지난 정보는 눈에 띄게.
  Widget _ageLine(Duration age) {
    final old = age.inSeconds >= 45;
    return Container(
      width: double.infinity,
      color: old ? const Color(0xFFFFF8E1) : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Text(
        _loading ? '${formatAge(age)} · 새로 받는 중…' : formatAge(age),
        style: TextStyle(fontSize: 12, color: old ? const Color(0xFF8D6E00) : Colors.grey),
      ),
    );
  }

  /// 목록에 "곧 도착"으로 보이는 버스 수
  int _soonCount() => (_arrivals ?? const <RouteArrivals>[])
      .expand((r) => r.all)
      .where(isSoon)
      .length;

  Widget _header() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_stop.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        StopCityLine(_stop),
        if (_stop.members.length > 1)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('아산·천안 버스를 함께 보여줘요', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
        const SizedBox(height: 10),
        Row(children: [
          HeaderButton('도착 정보', Icons.directions_bus_outlined, () => setState(() => _showMap = false),
              selected: !_showMap),
          HeaderButton('정류장 위치', Icons.map_outlined,
              _stop.primary.hasCoords ? () => setState(() => _showMap = true) : null,
              selected: _showMap),
        ]),
      ]),
    );
  }

  Widget _map() {
    final p = LatLng(_stop.lat, _stop.lng);
    return FlutterMap(
      options: MapOptions(initialCenter: p, initialZoom: 17),
      children: [
        osmTileLayer(),
        MarkerLayer(markers: [
          Marker(
            point: p,
            width: 40,
            height: 40,
            child: const Icon(Icons.location_on, color: Color(0xFFE53935), size: 40),
          ),
        ]),
        SimpleAttributionLayer.singleLink(text: mapAttribution),
      ],
    );
  }

  void _openRoute(BusRoute route) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RouteScreen(
            route: route,
            api: widget.api,
            highlightNodeIds: {
              for (final s in arrivalSources(_stop))
                if (s.only?.contains(sharedRouteId(route.routeId)) ?? true) s.stop.nodeId
            },
          ),
        ),
      );

  Widget _body() {
    final arrivals = _arrivals ?? const <RouteArrivals>[];
    final waiting = _waiting;
    if (arrivals.isEmpty && waiting.isEmpty) {
      if (_error != null && _arrivals == null) return ErrorView(_error!, onRetry: _refresh);
      if (_arrivals == null || _loading) return const Center(child: CircularProgressIndicator());
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(children: const [
          SizedBox(height: 80),
          EmptyView('지금 이 정류장으로 오고 있는 버스가 없어요.\n(운행 시간이 아니거나 아직 출발 전일 수 있어요)',
              icon: Icons.directions_bus_outlined),
        ]),
      );
    }
    final tiles = [
      for (final r in arrivals) _arrivalTile(r),
      for (final r in waiting) _waitingTile(r),
    ];
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        itemCount: tiles.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) => tiles[i],
      ),
    );
  }

  Widget _arrivalTile(RouteArrivals r) {
    final a = r.first;
    final next = r.second;
    final route = _routes['${a.cityCode}:${a.routeId}'];
    return ListTile(
      leading: RouteNoBadge(a.routeNo, a.routeType),
      // 글자를 크게 쓰는 폰에서는 잘리지 않고 다음 줄로 넘어간다
      title: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(formatArrival(a),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Color(0xFFD32F2F))),
        Text('${a.stopsAway}정류장 전', style: const TextStyle(fontSize: 13)),
        if (a.lowFloor) const LowFloorChip(),
      ]),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (route != null) _direction(route),
        Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          CityChip(cityName(a.cityCode)),
          Text(a.routeType),
          if (next != null)
            Text('·  다음 ${formatArrival(next)}${next.lowFloor ? ' (저상)' : ''}'),
        ]),
      ]),
      onTap: () => _openRoute(route ??
          BusRoute(cityCode: a.cityCode, routeId: a.routeId, routeNo: a.routeNo, routeType: a.routeType)),
    );
  }

  /// 이 정류장에 서지만 지금 오는 버스가 없는 노선
  Widget _waitingTile(BusRoute r) {
    // 정류장별 노선 목록에는 첫차·막차가 없어서 폰에 저장된 노선 목록에서 찾는다
    final times = searchIndex.route(r.cityCode, r.routeId) ?? r;
    final table = timetables.of(r);
    final first = table?.span?.first ?? times.firstBus;
    final last = table?.span?.last ?? times.lastBus;
    final now = koreaNow();
    // 두 도시 가운데 한쪽만 받았으면, 못 받은 도시의 노선은 "오는 버스 없음"이라고 하지 않는다
    // 두 도시를 다니는 노선은 양쪽을 다 알아야 한다
    final id = sharedRouteId(r.routeId);
    final stops = {
      ...?_stopsOfRoute[id],
      for (final s in arrivalSources(_stop))
        if (s.only?.contains(id) ?? false) s.stop.key,
    };
    final known = _known.containsAll(stops);
    final next = table?.next(now, timetables.holidays);
    final left = table?.justLeft(now, timetables.holidays);
    final checking = stops.any((s) => _failed.contains(s) && !_known.contains(s))
        ? '도착 정보를 받지 못했어요'
        : '도착 정보 확인 중…';
    // 오는 버스가 없다고 확인됐거나, 시간표로 보아 달리는 버스가 있을 수 없을 때만 "출발 대기"
    final waiting = next != null && (known || !table!.mayBeRunning(now));
    final status = waiting
        ? '${next.label} 출발 대기'
        : known
            ? '지금 오는 버스 없음'
            : checking;
    return ListTile(
      leading: RouteNoBadge(r.routeNo, r.routeType),
      title: Text(status,
          style: waiting
              ? const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF1565C0))
              : const TextStyle(fontSize: 15, color: Colors.black54)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _direction(r),
        Row(children: [
          CityChip(cityName(r.cityCode)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              first.isNotEmpty && last.isNotEmpty
                  ? '기점 첫차 ${formatHm(first)} · 막차 ${formatHm(last)}'
                  : r.routeType,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ]),
        if (next != null)
          Text(
            [
              if (!waiting) '다음 출발 ${next.label}',
              if (left != null) '앞차 $left 출발',
              if (next.schoolOnly) '방학에는 쉬어요',
              if (table!.note.isNotEmpty && isDayOff(next.day, timetables.holidays)) '쉬는 날은 다를 수 있어요',
              '${formatChecked(table.checked)} 기준 시간표',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
      ]),
      onTap: () => _openRoute(r),
    );
  }

  Widget _direction(BusRoute r) => r.startStop.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text('${r.startStop} → ${r.endStop}', maxLines: 1, overflow: TextOverflow.ellipsis),
        );
}
