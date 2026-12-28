import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import '../services/arrival_loader.dart';
import '../services/favorites.dart';
import '../services/visibility.dart';
import '../widgets/common.dart';
import 'search_screen.dart';
import 'stop_screen.dart';

/// 첫 화면: 즐겨찾기 정류장의 도착 정보를 바로 보여준다.
class FavoritesScreen extends StatefulWidget {
  final TagoClient api;

  /// 즐겨찾기 탭이 열려 있는지
  final bool active;
  const FavoritesScreen({required this.api, this.active = true, super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  static const _period = 30;
  final Set<StopRef> _failed = {};
  Timer? _ticker;
  late final AppLifecycleListener _lifecycle;
  int _elapsed = 0;
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    favorites.addListener(_onFavChanged);
    _refresh();
    // 앱을 다시 열면 기다리지 않고 바로 새로 받는다
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_viewed) _refresh();
    });
    _ticker = Timer.periodic(const Duration(seconds: 5), (_) {
      setState(() => _elapsed += 5); // 남은 시간과 "몇 초 전 정보"도 바뀐다
      if (_elapsed >= _period && _viewed) _refresh();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _lifecycle.dispose();
    favorites.removeListener(_onFavChanged);
    super.dispose();
  }

  bool get _viewed => widget.active && isBeingViewed(context);

  void _onFavChanged() {
    setState(() {});
    // 새로 넣은 정류장만 받는다
    _fetch(_sources.where((m) => ArrivalCache.get(m) == null));
  }

  Iterable<StopRef> get _sources => favorites.stops.expand(arrivalSources).map((s) => s.stop);

  Future<void> _refresh() {
    _elapsed = 0;
    return _fetch(_sources);
  }

  Future<void> _fetch(Iterable<StopRef> members) async {
    var any = false;
    await Future.wait(members.toList().map((m) async {
      try {
        await refreshStopArrivals(widget.api, m, onUpdate: () {
          if (mounted) setState(() => _failed.remove(m));
        });
        any = true;
      } catch (_) {
        if (mounted) setState(() => _failed.add(m));
      }
    }));
    if (mounted && any) setState(() => _updatedAt = DateTime.now());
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
    final known = knownArrivals(s);
    final list = known?.list;
    // 아직 정보가 없는 곳. 한쪽만 받았을 때 "오는 버스가 없다"고 하지 않는다
    final missing = [
      for (final a in arrivalSources(s))
        if (!(known?.stops.contains(a.stop.key) ?? false)) a.stop
    ];
    final failed = missing.where(_failed.contains).toList();
    Widget body;
    if ((list == null || list.isEmpty) && missing.length > failed.length) {
      body = const Padding(
        padding: EdgeInsets.all(12),
        child: LinearProgressIndicator(minHeight: 2),
      );
    } else if (list == null || list.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text(failed.isNotEmpty ? '도착 정보를 불러오지 못했어요' : '지금 오는 버스가 없어요',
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
                SizedBox(
                  width: 72,
                  child: FittedBox(
                      fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _smallBadge(r.first)),
                ),
                // 글자를 크게 쓰는 폰에서는 잘리지 않고 다음 줄로 넘어간다
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(formatArrival(r.first),
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFE53935))),
                        Text('${r.first.stopsAway}정류장 전', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        if (r.first.lowFloor) const LowFloorChip(),
                      ]),
                      if (r.second != null)
                        Text('다음 ${formatArrival(r.second!)}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                ),
              ]),
            ),
          if (list.length > 4)
            Align(
              alignment: Alignment.centerRight,
              child: Text('외 ${list.length - 4}개 노선', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ),
          for (final city in {for (final m in failed) m.cityCode})
            Align(
              alignment: Alignment.centerLeft,
              child: Text('${City.nameOf(city)} 버스 정보는 불러오지 못했어요',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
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
            // 30초마다 새로 받으므로, 그보다 늦어질 때만 언제 정보인지 알린다
            if (known != null && known.age.inSeconds >= 45)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(formatAge(known.age), style: const TextStyle(fontSize: 12, color: Color(0xFF8D6E00))),
              ),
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
        padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          _GestureTile(Icons.arrow_downward_rounded, '당기면 ', '새로고침', Color(0xFF1565C0)),
          SizedBox(width: 8),
          _GestureTile(Icons.arrow_back_rounded, '왼쪽으로 밀면 ', '삭제', Color(0xFFC62828)),
        ]),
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
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            border: Border.all(color: color.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(8),
          ),
          // 글자를 크게 쓰는 폰에서도 한 줄에 들어가게 줄인다
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 4),
              Text.rich(
                TextSpan(text: gesture, children: [
                  TextSpan(text: result, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
                ]),
                style: const TextStyle(fontSize: 13),
              ),
            ]),
          ),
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
