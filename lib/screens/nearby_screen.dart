import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import '../services/stop_merger.dart';
import '../widgets/common.dart';
import 'stop_screen.dart';

/// 내 주변 정류장: 지도 + 가까운 순 목록.
class NearbyScreen extends StatefulWidget {
  final TagoClient api;
  const NearbyScreen({required this.api, super.key});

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
  bool _moved = false;
  String? _locationNote;

  @override
  void initState() {
    super.initState();
    _locateAndLoad();
  }

  Future<void> _locateAndLoad() async {
    final pos = await _currentPosition();
    if (pos != null) {
      _me = LatLng(pos.latitude, pos.longitude);
      _center = _me!;
      try {
        _map.move(_center, 16);
      } catch (_) {
        // 지도가 아직 안 그려졌으면 initialCenter로 처리된다
      }
    }
    await _load(_center);
  }

  Future<Position?> _currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => _locationNote = '위치(GPS)가 꺼져 있어 아산시청 주변을 보여줘요');
        return null;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        setState(() => _locationNote = '위치 권한이 없어 아산시청 주변을 보여줘요');
        return null;
      }
      setState(() => _locationNote = null);
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (_) {
      return await Geolocator.getLastKnownPosition();
    }
  }

  Future<void> _load(LatLng at) async {
    setState(() {
      _loading = true;
      _error = null;
      _moved = false;
    });
    try {
      final raw = await widget.api.nearbyStops(at.latitude, at.longitude);
      final merged = StopMerger.merge(raw)
        ..sort((a, b) => distanceMeters(at.latitude, at.longitude, a.lat, a.lng)
            .compareTo(distanceMeters(at.latitude, at.longitude, b.lat, b.lng)));
      if (mounted) setState(() => _stops = merged);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _open(MergedStop s) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => StopScreen(stop: s, api: widget.api)));

  @override
  Widget build(BuildContext context) {
    final stops = _stops ?? const <MergedStop>[];
    return Column(children: [
      SizedBox(
        height: MediaQuery.of(context).size.height * 0.42,
        child: Stack(children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: 16,
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture) {
                  _center = camera.center;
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
                      onTap: () => _open(s),
                      child: Container(
                        decoration: BoxDecoration(
                          color: s.members.length > 1 ? const Color(0xFF6A1B9A) : const Color(0xFF1565C0),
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
          Positioned(
            right: 12,
            bottom: 28,
            child: FloatingActionButton.small(
              heroTag: 'locate',
              onPressed: _locateAndLoad,
              child: const Icon(Icons.my_location),
            ),
          ),
        ]),
      ),
      if (_locationNote != null)
        Container(
          width: double.infinity,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          padding: const EdgeInsets.all(8),
          child: Text(_locationNote!, style: const TextStyle(fontSize: 12)),
        ),
      Expanded(child: _list(stops)),
    ]);
  }

  Widget _list(List<MergedStop> stops) {
    if (_loading && _stops == null) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorView(_error!, onRetry: () => _load(_center));
    if (_stops == null) return const SizedBox();
    if (stops.isEmpty) return const EmptyView('주변에 아산·천안 정류장이 없어요');
    return ListView.separated(
      itemCount: stops.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final s = stops[i];
        final d = distanceMeters(_center.latitude, _center.longitude, s.lat, s.lng);
        return ListTile(
          leading: const Icon(Icons.signpost_outlined),
          title: Text(s.name),
          subtitle: Text(stopSubtitle(s)),
          trailing: Text('${d.round()}m'),
          onTap: () {
            _map.move(LatLng(s.lat, s.lng), 17);
            _open(s);
          },
        );
      },
    );
  }
}
