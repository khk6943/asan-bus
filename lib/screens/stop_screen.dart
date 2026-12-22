import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../models/models.dart';
import '../services/alarms.dart';
import '../services/arrival_loader.dart';
import '../services/favorites.dart';
import '../services/search_index.dart';
import '../services/stop_merger.dart';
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
  List<RouteArrivals>? _arrivals;
  Object? _error;
  bool _loading = false;
  DateTime? _updatedAt;
  Timer? _timer;
  static const _period = 30;
  int _elapsed = 0;
  bool _showMap = false;

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onFav);
    alarms.addListener(_onFav);
    _init();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_loading) return;
      setState(() => _elapsed++);
      if (_elapsed >= _period) _refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    favorites.removeListener(_onFav);
    alarms.removeListener(_onFav);
    super.dispose();
  }

  void _onFav() => setState(() {});

  /// 도시별 정류장(멤버)마다 받은 도착 정보
  final Map<String, List<Arrival>> _perMember = {};
  bool _fromCache = false;

  String _mkey(StopRef s) => '${s.cityCode}:${s.nodeId}';

  void _regroup() {
    _arrivals = groupArrivals(_perMember.values.expand((e) => e));
  }

  Future<void> _init() async {
    // 1) 최근에 받은 정보가 있으면 바로 보여준다
    _applyCounterpartFromCache();
    for (final m in _stop.members) {
      final cached = ArrivalCache.get(m);
      if (cached != null) _perMember[_mkey(m)] = cached;
    }
    if (_perMember.isNotEmpty) {
      setState(() {
        _fromCache = true;
        _regroup();
      });
    }
    // 2) 도착 정보 요청과 "다른 도시 같은 정류장" 찾기를 동시에
    await Future.wait([_refresh(), _findCounterpart()]);
  }

  void _applyCounterpartFromCache() {
    if (_stop.members.length != 1 || !CounterpartCache.has(_stop.primary)) return;
    final other = CounterpartCache.get(_stop.primary);
    if (other != null) _stop = MergedStop([..._stop.members, other]);
  }

  Future<void> _findCounterpart() async {
    if (_stop.members.length != 1 || !_stop.primary.hasCoords) return;
    if (CounterpartCache.has(_stop.primary)) return;
    try {
      await searchIndex.ensureReady(widget.api);
      final nearby = searchIndex.nearby(_stop.lat, _stop.lng, radius: 50);
      final merged = StopMerger.attachCounterpart(_stop, nearby);
      final other = merged.members.length > 1 ? merged.members.last : null;
      CounterpartCache.put(_stop.primary, other);
      if (!mounted || other == null) return;
      final wasFav = favorites.hasStop(_stop);
      setState(() => _stop = merged);
      // 예전 즐겨찾기를 통합 정류장으로 바꿔 둔다
      if (wasFav) {
        await favorites.toggleStop(widget.stop);
        await favorites.toggleStop(merged);
      }
      await _fetchMember(other);
    } catch (_) {
      // 못 찾아도 원래 정류장 정보는 보여준다
    }
  }

  /// 한 도시 정류장의 도착 정보를 받아서, 오는 대로 화면에 반영한다.
  Future<bool> _fetchMember(StopRef m) async {
    try {
      void show(List<Arrival> list) {
        if (!mounted) return;
        setState(() {
          _perMember[_mkey(m)] = list;
          _regroup();
          _error = null;
        });
      }

      show(await fetchStopArrivals(widget.api, m, onStale: show));
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = e);
      return false;
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    final ok = await Future.wait(_stop.members.map(_fetchMember));
    if (!mounted) return;
    setState(() {
      _loading = false;
      _elapsed = 0;
      if (ok.any((x) => x)) {
        _updatedAt = DateTime.now();
        _fromCache = false;
        _error = null;
      }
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
          left: '도착 예정 ${_arrivals?.length ?? 0}개 노선',
          right: '곧 도착 ${_soonCount()}대',
          elapsed: _elapsed,
          period: _period,
          loading: _loading,
          color: const Color(0xFF1E88E5),
        ),
        if (_fromCache && _updatedAt == null)
          Container(
            width: double.infinity,
            color: const Color(0xFFFFF8E1),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: const Text('조금 전 정보를 먼저 보여주고 있어요. 새로 불러오는 중…', style: TextStyle(fontSize: 12)),
          ),
        Expanded(child: _showMap ? _map() : _body()),
      ]),
    );
  }

  int _soonCount() =>
      (_arrivals ?? const <RouteArrivals>[]).where((r) => r.first.arrTimeSec < 180).length;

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

  Widget _bell(Arrival a) {
    final nodeIds = _stop.members.map((m) => m.nodeId).toSet();
    final active = alarms.arrivalFor(a.cityCode, a.routeId, nodeIds);
    return IconButton(
      tooltip: '도착 알림',
      icon: Icon(active != null ? Icons.notifications_active : Icons.notifications_none,
          color: active != null ? const Color(0xFF1E88E5) : null),
      onPressed: () async {
        if (active != null) {
          alarms.removeArrival(active);
          return;
        }
        final minutes = await showModalBottomSheet<int>(
          context: context,
          backgroundColor: Colors.white,
          builder: (context) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                title: Text('${a.routeNo}번 도착 알림',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('버스가 이만큼 남았을 때 알려드려요. 화면을 꺼도 알려줘요.'),
              ),
              for (final m in const [1, 3, 5, 10])
                ListTile(
                  leading: const Icon(Icons.alarm),
                  title: Text('$m분 전'),
                  onTap: () => Navigator.pop(context, m),
                ),
            ]),
          ),
        );
        if (minutes == null) return;
        final member = _stop.members.firstWhere((m) => m.cityCode == a.cityCode,
            orElse: () => _stop.primary);
        await alarms.addArrival(ArrivalAlarm(
          cityCode: a.cityCode,
          nodeId: member.nodeId,
          stopName: _stop.name,
          routeId: a.routeId,
          routeNo: a.routeNo,
          minutesBefore: minutes,
        ));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('${a.routeNo}번 버스가 $minutes분 전에 오면 알려드릴게요')));
        }
      },
    );
  }


  Widget _body() {
    if (_error != null && _arrivals == null) return ErrorView(_error!, onRetry: _refresh);
    final list = _arrivals;
    if (list == null) return const Center(child: CircularProgressIndicator());
    if (list.isEmpty && _loading) return const Center(child: CircularProgressIndicator());
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(children: const [
          SizedBox(height: 80),
          EmptyView('지금 이 정류장으로 오고 있는 버스가 없어요.\n(운행 시간이 아니거나 아직 출발 전일 수 있어요)',
              icon: Icons.directions_bus_outlined),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        itemCount: list.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final r = list[i];
          final a = r.first;
          final next = r.second;
          return ListTile(
            leading: RouteNoBadge(a.routeNo, a.routeType),
            title: Row(children: [
              Text(formatArrival(a.arrTimeSec, a.stopsAway),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Color(0xFFD32F2F))),
              const SizedBox(width: 8),
              Text('${a.stopsAway}정류장 전', style: const TextStyle(fontSize: 13)),
              if (a.lowFloor) ...[const SizedBox(width: 6), const LowFloorChip()],
            ]),
            subtitle: Row(children: [
              CityChip(cityName(a.cityCode)),
              const SizedBox(width: 6),
              Text(a.routeType),
              if (next != null) ...[
                const Text('  ·  다음 '),
                Text(formatArrival(next.arrTimeSec, next.stopsAway)),
                if (next.lowFloor) const Text(' (저상)'),
              ],
            ]),
            trailing: _bell(a),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RouteScreen(
                  route: BusRoute(
                      cityCode: a.cityCode, routeId: a.routeId, routeNo: a.routeNo, routeType: a.routeType),
                  api: widget.api,
                  highlightNodeIds: _stop.members.map((m) => m.nodeId).toSet(),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
