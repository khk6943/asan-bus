import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import '../services/arrival_loader.dart';
import '../services/location.dart';
import '../services/search_index.dart';
import '../services/visibility.dart';
import '../widgets/common.dart';
import 'stop_screen.dart';

/// 내 주변 정류장: 지도 + 가까운 순 목록.
/// [mapOnly]가 true면 지도 화면, false면 가까운 정류장 목록 화면.
class NearbyScreen extends StatefulWidget {
  final TagoClient api;
  final bool mapOnly;

  /// 이 탭이 열려 있는지
  final bool active;

  /// 이보다 오래전에 찾은 위치는 다시 화면을 볼 때 새로 찾는다. 그사이 다른 곳으로 갔을 수 있다.
  @visibleForTesting
  static Duration maxAge = const Duration(minutes: 3);
  const NearbyScreen({required this.api, this.mapOnly = false, this.active = true, super.key});

  @override
  State<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends State<NearbyScreen> {
  final _map = MapController();
  LatLng _center = const LatLng(defaultLat, defaultLng);
  LatLng? _me;
  List<MergedStop>? _stops;
  Object? _error;
  bool _loading = false;
  bool _locating = false;
  bool _moved = false;

  /// 위치를 찾은 뒤에 사용자가 지도를 옮겼는지
  bool _panned = false;

  DateTime? _locatedAt;
  late final AppLifecycleListener _lifecycle;
  String? _locationNote;
  MergedStop? _selected;

  @override
  void initState() {
    super.initState();
    _locateAndLoad();
    _lifecycle = AppLifecycleListener(onResume: _locateIfOld);
  }

  @override
  void didUpdateWidget(NearbyScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _locateIfOld();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _locateIfOld() {
    final at = _locatedAt;
    if (at == null || DateTime.now().difference(at) < NearbyScreen.maxAge) return;
    if (widget.active && isBeingViewed(context)) _locateAndLoad(auto: true);
  }

  /// [auto]: 사용자가 누르지 않았는데 다시 찾는 것. 권한을 묻지 않고, 사용자가 옮기거나 정류장을 골라 둔 지도는 그대로 둔다.
  Future<void> _locateAndLoad({bool auto = false}) async {
    if (_locating) return;
    setState(() => _locating = true);
    final (position: pos, :problem) = await findMyLocation(ask: !auto);
    if (!mounted) return;
    _locatedAt = DateTime.now();
    final keepMap = auto && widget.mapOnly && (_panned || _selected != null);
    setState(() {
      _locating = false;
      if (pos != null) _me = LatLng(pos.latitude, pos.longitude);
      if (keepMap) return;
      _locationNote = problem == null
          ? null
          : _me == null
              ? '$problem 아산시청 주변을 보여줘요'
              : '$problem 조금 전 위치 주변을 보여줘요';
      _center = _me ?? const LatLng(defaultLat, defaultLng);
      _panned = false;
    });
    if (keepMap) return;
    try {
      if (widget.mapOnly) _map.move(_center, 16);
    } catch (_) {
      // 지도가 아직 안 그려졌으면 initialCenter로 처리된다
    }
    await _load(_center);
  }

  Future<void> _load(LatLng at) async {
    setState(() {
      _loading = true;
      _error = null;
      _moved = false;
      _selected = null;
    });
    try {
      await searchIndex.ensureReady(widget.api);
      final merged = searchIndex.mergeFound(searchIndex.nearby(at.latitude, at.longitude))
        ..sort((a, b) => distanceMeters(at.latitude, at.longitude, a.lat, a.lng)
            .compareTo(distanceMeters(at.latitude, at.longitude, b.lat, b.lng)));
      if (mounted) setState(() => _stops = merged);
      if (!widget.mapOnly) prefetchArrivals(widget.api, merged.take(3));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(MergedStop s) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => StopScreen(stop: s, api: widget.api)));
    if (mounted) _locateIfOld();
  }

  @override
  Widget build(BuildContext context) {
    final stops = _stops ?? const <MergedStop>[];
    if (!widget.mapOnly) {
      return Column(children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(children: [
            Icon(_me != null ? Icons.my_location : Icons.location_searching,
                size: 18, color: const Color(0xFF1E88E5)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_locationNote ?? (_me != null ? '내 위치에서 가까운 정류장' : '위치를 찾는 중…'),
                  style: const TextStyle(fontSize: 13)),
            ),
            TextButton.icon(
              onPressed: _loading || _locating ? null : _locateAndLoad,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('새로고침'),
            ),
          ]),
        ),
        const Divider(height: 1),
        Expanded(child: _list(stops)),
      ]);
    }
    return Stack(children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: 16,
              onTap: (_, _) {
                if (_selected != null) setState(() => _selected = null);
              },
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture) {
                  _center = camera.center;
                  _panned = true;
                  if (!_moved) setState(() => _moved = true);
                }
              },
            ),
            children: [
              osmTileLayer(),
              MarkerLayer(markers: [
                for (final s in stops)
                  Marker(
                    point: LatLng(s.lat, s.lng),
                    width: 30,
                    height: 30,
                    child: GestureDetector(
                      onTap: () => setState(() => _selected = s),
                      child: Container(
                        decoration: BoxDecoration(
                          color: _selected?.key == s.key ? const Color(0xFFE53935) : const Color(0xFF1E88E5),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: const Icon(Icons.directions_bus, color: Colors.white, size: 16),
                      ),
                    ),
                  ),
                if (_me != null)
                  Marker(
                    point: _me!,
                    width: 20,
                    height: 20,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                      ),
                    ),
                  ),
              ]),
              SimpleAttributionLayer.singleLink(text: mapAttribution),
            ],
          ),
          if (_moved)
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.icon(
                  onPressed: () => _load(_center),
                  icon: const Icon(Icons.refresh),
                  label: const Text('이 지역에서 다시 찾기'),
                ),
              ),
            ),
          if (_loading || _locating)
            const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
          if (_locationNote != null)
            Positioned(
              left: 12,
              top: _moved ? 60 : 12,
              right: 12,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(_locationNote!, style: const TextStyle(fontSize: 12)),
                ),
              ),
            ),
          Positioned(
            right: 12,
            bottom: _selected == null ? 28 : 130,
            child: FloatingActionButton.small(
              heroTag: 'locate',
              backgroundColor: Colors.white,
              onPressed: _locateAndLoad,
              child: const Icon(Icons.my_location, color: Color(0xFF1E88E5)),
            ),
          ),
          if (_selected != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Card(
                elevation: 4,
                child: ListTile(
                  tileColor: Colors.transparent,
                  leading: const Icon(Icons.signpost_rounded, color: Color(0xFF1E88E5)),
                  title: Text(_selected!.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: StopCityLine(_selected!),
                  ),
                  trailing: FilledButton(
                    onPressed: () => _open(_selected!),
                    child: const Text('도착 정보'),
                  ),
                ),
              ),
            ),
        ]);
  }

  Widget _list(List<MergedStop> stops) {
    if ((_loading || _locating) && _stops == null) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorView(_error!, onRetry: () => _load(_center));
    if (_stops == null) return const SizedBox();
    if (stops.isEmpty) return const EmptyView('주변에 아산·천안 정류장이 없어요');
    return ListView.separated(
      itemCount: stops.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final s = stops[i];
        final from = _me ?? _center;
        final d = distanceMeters(from.latitude, from.longitude, s.lat, s.lng);
        return ListTile(
          leading: const Icon(Icons.signpost_outlined),
          title: Text(s.name),
          subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: StopCityLine(s)),
          trailing: Text('${d.round()}m'),
          onTap: () => _open(s),
        );
      },
    );
  }
}
