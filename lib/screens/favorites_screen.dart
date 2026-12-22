import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../models/models.dart';
import '../services/arrival_loader.dart';
import '../services/favorites.dart';
import '../widgets/common.dart';
import 'search_screen.dart';
import 'stop_screen.dart';

/// 첫 화면: 즐겨찾기 정류장의 도착 정보를 바로 보여준다.
class FavoritesScreen extends StatefulWidget {
  final TagoClient api;
  const FavoritesScreen({required this.api, super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  final Map<String, List<RouteArrivals>> _arrivals = {};
  final Map<String, Object> _errors = {};
  Timer? _timer;
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onFavChanged);
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    favorites.removeListener(_onFavChanged);
    super.dispose();
  }

  void _onFavChanged() {
    setState(() {});
    _refresh();
  }

  Future<void> _refresh() async {
    final stops = List.of(favorites.stops);
    await Future.wait(stops.map((s) async {
      try {
        final list = await loadArrivals(widget.api, s);
        if (!mounted) return;
        setState(() {
          _arrivals[s.key] = list;
          _errors.remove(s.key);
        });
      } catch (e) {
        if (mounted) setState(() => _errors[s.key] = e);
      }
    }));
    if (mounted) setState(() => _updatedAt = DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    if (favorites.stops.isEmpty && favorites.routes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.star_border_rounded, size: 56, color: Color(0xFFFFC107)),
            const SizedBox(height: 12),
            const Text('자주 타는 정류장과 버스를 즐겨찾기 해 보세요',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            const Text('정류장이나 노선 화면에서 ☆를 누르면\n여기서 도착 정보를 바로 볼 수 있어요.',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => SearchScreen(api: widget.api))),
              icon: const Icon(Icons.search),
              label: const Text('정류장 찾기'),
            ),
          ]),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        const _GestureGuide(),
        if (favorites.stops.isNotEmpty)
          _Header('정류장', trailing: _updatedAt == null ? null : '${_hm(_updatedAt!)} 기준'),
        for (final s in favorites.stops) _stopCard(s),
        if (favorites.routes.isNotEmpty) const _Header('버스 노선'),
        for (final r in favorites.routes)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Dismissible(
              key: ValueKey('r${r.key}'),
              direction: DismissDirection.endToStart,
              background: _deleteBg(),
              onDismissed: (_) => favorites.toggleRoute(r),
              child: routeTile(context, r, widget.api),
            ),
          ),
      ]),
    );
  }

  String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Widget _stopCard(MergedStop s) {
    final list = _arrivals[s.key];
    final err = _errors[s.key];
    Widget body;
    if (list == null && err == null) {
      body = const Padding(
        padding: EdgeInsets.all(12),
        child: LinearProgressIndicator(minHeight: 2),
      );
    } else if (list == null || list.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text(err != null ? '도착 정보를 불러오지 못했어요' : '지금 오는 버스가 없어요',
            style: const TextStyle(color: Colors.grey, fontSize: 13)),
      );
    } else {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Column(children: [
          for (final r in list.take(4))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 72, child: Align(alignment: Alignment.centerLeft, child: _smallBadge(r.first))),
                Text(formatArrival(r.first.arrTimeSec, r.first.stopsAway),
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFE53935))),
                Text('  ${r.first.stopsAway}정류장 전', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                if (r.first.lowFloor) ...[const SizedBox(width: 6), const LowFloorChip()],
                const Spacer(),
                if (r.second != null)
                  Text('다음 ${formatArrival(r.second!.arrTimeSec, r.second!.stopsAway)}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ]),
            ),
          if (list.length > 4)
            Align(
              alignment: Alignment.centerRight,
              child: Text('외 ${list.length - 4}개 노선', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ),
        ]),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Dismissible(
        key: ValueKey('s${s.key}'),
        direction: DismissDirection.endToStart,
        background: _deleteBg(),
        onDismissed: (_) => favorites.toggleStop(s),
        child: InkWell(
          onTap: () async {
            await Navigator.push(
                context, MaterialPageRoute(builder: (_) => StopScreen(stop: s, api: widget.api)));
            _refresh();
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(
              tileColor: Colors.transparent,
              leading: const Icon(Icons.signpost_rounded, color: Color(0xFFFFB300)),
              title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: StopCityLine(s)),
              trailing: const Icon(Icons.chevron_right),
            ),
            body,
          ]),
        ),
      ),
    );
  }

  Widget _smallBadge(Arrival a) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: routeColor(a.routeType), borderRadius: BorderRadius.circular(6)),
        child: Text(a.routeNo,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
      );

  Widget _deleteBg() => Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      );
}

/// 목록 맨 위 안내: 당겨서 새로고침, 밀어서 삭제
class _GestureGuide extends StatelessWidget {
  const _GestureGuide();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _GestureTile(Icons.arrow_downward_rounded, '아래로 당기면', '새로고침', Color(0xFF1565C0)),
            SizedBox(width: 8),
            _GestureTile(Icons.arrow_back_rounded, '왼쪽으로 밀면', '삭제', Color(0xFFC62828)),
          ]),
        ),
      );
}

class _GestureTile extends StatelessWidget {
  final IconData icon;
  final String gesture;
  final String result;
  final Color color;
  const _GestureTile(this.icon, this.gesture, this.result, this.color);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            border: Border.all(color: color.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: color,
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(gesture, style: const TextStyle(fontSize: 13)),
                  Text(result, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: color)),
                ],
              ),
            ),
          ]),
        ),
      );
}

class _Header extends StatelessWidget {
  final String text;
  final String? trailing;
  const _Header(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Row(children: [
          Text(text, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E88E5))),
          const Spacer(),
          if (trailing != null) Text(trailing!, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ]),
      );
}
