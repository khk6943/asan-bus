import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../models/models.dart';
import '../services/alarms.dart';
import '../services/arrival_loader.dart';
import '../services/favorites.dart';
import '../services/stop_merger.dart';
import '../widgets/common.dart';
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

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onFav);
    alarms.addListener(_onFav);
    _init();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    favorites.removeListener(_onFav);
    alarms.removeListener(_onFav);
    super.dispose();
  }

  void _onFav() => setState(() {});

  Future<void> _init() async {
    // 한 도시 정류장만 알고 있으면, 같은 자리의 다른 도시 정류장을 찾아 붙인다.
    if (_stop.members.length == 1 && _stop.primary.hasCoords) {
      try {
        final nearby = await widget.api.nearbyStops(_stop.lat, _stop.lng);
        final merged = StopMerger.attachCounterpart(_stop, nearby);
        if (mounted && merged.members.length > 1) {
          final wasFav = favorites.hasStop(_stop);
          setState(() => _stop = merged);
          // 예전 즐겨찾기를 통합 정류장으로 바꿔 둔다
          if (wasFav) {
            await favorites.toggleStop(widget.stop);
            await favorites.toggleStop(merged);
          }
        }
      } catch (_) {
        // 못 찾아도 원래 정류장 정보는 보여준다
      }
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final grouped = await loadArrivals(widget.api, _stop);
      if (!mounted) return;
      setState(() {
        _arrivals = grouped;
        _error = null;
        _updatedAt = DateTime.now();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFav = favorites.hasStop(_stop);
    return Scaffold(
      appBar: AppBar(
        title: Text(_stop.name),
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
        ListTile(
          dense: true,
          leading: const Icon(Icons.place_outlined),
          title: Text(stopSubtitle(_stop)),
          subtitle: _updatedAt == null
              ? null
              : Text('${_hm(_updatedAt!)} 기준 · 30초마다 자동 새로고침'),
        ),
        const Divider(height: 1),
        Expanded(child: _body()),
      ]),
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

  String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  Widget _body() {
    if (_error != null && _arrivals == null) return ErrorView(_error!, onRetry: _refresh);
    final list = _arrivals;
    if (list == null) return const Center(child: CircularProgressIndicator());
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
