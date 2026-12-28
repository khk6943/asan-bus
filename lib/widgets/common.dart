import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';

/// 노선 종류별 색 (일반적인 버스 색 관례)
Color routeColor(String routeType) {
  if (routeType.contains('급행') || routeType.contains('좌석')) return const Color(0xFFD32F2F);
  if (routeType.contains('간선')) return const Color(0xFF1565C0);
  if (routeType.contains('마을')) return const Color(0xFF7CB342);
  if (routeType.contains('순환')) return const Color(0xFFF9A825);
  if (routeType.contains('지선')) return const Color(0xFF2E7D32);
  return const Color(0xFF00897B); // 일반
}

class RouteNoBadge extends StatelessWidget {
  final String routeNo;
  final String routeType;
  const RouteNoBadge(this.routeNo, this.routeType, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 56),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: routeColor(routeType),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        routeNo,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
      ),
    );
  }
}

/// 도시 배지. 아산은 초록, 천안은 주황.
class CityChip extends StatelessWidget {
  final String label;
  const CityChip(this.label, {super.key});

  static Color colorOf(String label) {
    if (label == City.asan.name) return const Color(0xFF2E7D32);
    if (label == City.cheonan.name) return const Color(0xFFEF6C00);
    return Colors.blueGrey;
  }

  @override
  Widget build(BuildContext context) {
    final c = colorOf(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        border: Border.all(color: c.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(label, style: TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.w600)),
    );
  }
}

/// 정류장 도시 배지 + 정류장 번호 + 다른 이름
class StopCityLine extends StatelessWidget {
  final MergedStop stop;
  const StopCityLine(this.stop, {super.key});

  @override
  Widget build(BuildContext context) {
    final cities = stop.members.map((m) => City.nameOf(m.cityCode)).toSet().toList()
      ..sort((a, b) => a == City.asan.name ? -1 : (b == City.asan.name ? 1 : 0));
    final extra = [
      if (stop.nodeNoLabel.isNotEmpty) stop.nodeNoLabel,
      if (stop.otherNames.isNotEmpty) '(${stop.otherNames.join(', ')})',
    ].join(' · ');
    // 글자를 크게 쓰거나 자리가 좁으면 다음 줄로 넘어간다
    return Wrap(spacing: 4, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final c in cities) CityChip(c),
      if (extra.isNotEmpty)
        Text(extra, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.grey)),
    ]);
  }
}

class LowFloorChip extends StatelessWidget {
  const LowFloorChip({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF1565C0)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.accessible, size: 13, color: Color(0xFF1565C0)),
        SizedBox(width: 2),
        Text('저상', style: TextStyle(fontSize: 11, color: Color(0xFF1565C0))),
      ]),
    );
  }
}

class ErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback? onRetry;
  const ErrorView(this.error, {this.onRetry, super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, size: 40),
          const SizedBox(height: 12),
          Text('$error', textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onRetry, child: const Text('다시 시도')),
          ],
        ]),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  final String message;
  final IconData icon;
  const EmptyView(this.message, {this.icon = Icons.info_outline, super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 40, color: Colors.grey),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
        ]),
      ),
    );
  }
}

/// "0700" / 700 → "07:00"
String formatHm(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return '-';
  final p = digits.padLeft(4, '0');
  return '${p.substring(0, 2)}:${p.substring(2, 4)}';
}

bool isSoon(Arrival a) => !a.noTime && (a.arrTimeSec < 60 || a.stopsAway <= 1 && a.arrTimeSec < 120);

String formatArrival(Arrival a) {
  if (a.noTime) return '시간 확인 중';
  if (isSoon(a)) return '곧 도착';
  return '${a.arrTimeSec ~/ 60}분';
}

String stopSubtitle(MergedStop s) {
  final parts = <String>[s.cityLabel];
  if (s.nodeNoLabel.isNotEmpty) parts.add(s.nodeNoLabel);
  if (s.otherNames.isNotEmpty) parts.add('(${s.otherNames.join(', ')})');
  return parts.join(' · ');
}

/// 오픈스트리트맵 배경 지도
TileLayer osmTileLayer() => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'kr.asanbus.asan_bus',
    );

const mapAttribution = '© OpenStreetMap contributors';

String cityName(String code) => City.nameOf(code);
