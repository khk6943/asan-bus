import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import '../services/recent_searches.dart';
import '../services/search_index.dart';
import '../services/stop_merger.dart';
import '../widgets/common.dart';
import 'route_screen.dart';
import 'stop_screen.dart';

/// 화면 맨 위에 항상 보이는 검색창. 누르면 [SearchScreen]이 열린다.
class SearchBarButton extends StatelessWidget {
  final TagoClient api;
  const SearchBarButton({required this.api, super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.push(
            context,
            PageRouteBuilder(
              pageBuilder: (_, _, _) => SearchScreen(api: api),
              transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
            ),
          ),
          child: const SizedBox(
            height: 44,
            child: Row(children: [
              SizedBox(width: 12),
              Icon(Icons.search, color: Color(0xFF1E88E5)),
              SizedBox(width: 8),
              Text('버스 번호, 정류장 이름 검색', style: TextStyle(color: Colors.grey, fontSize: 15)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 통합 검색: 버스 번호와 정류장(이름·번호)을 아산·천안에서 한 번에 찾는다.
class SearchScreen extends StatefulWidget {
  final TagoClient api;
  const SearchScreen({required this.api, super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _controller = TextEditingController();
  List<MergedStop>? _stops;
  List<BusRoute>? _routes;
  Object? _error;
  bool _loading = false;
  List<String> _recent = [];
  int _searchId = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    RecentSearches.load().then((r) {
      if (mounted) setState(() => _recent = r);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _tabs.dispose();
    _controller.dispose();
    super.dispose();
  }

  bool get _hasResults => _stops != null || _routes != null;

  /// 글자를 칠 때마다: 폰에 저장된 목록에서 바로 찾는다 (없으면 잠시 뒤 서버에서)
  void _onChanged(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.isEmpty) {
      setState(() {
        _stops = null;
        _routes = null;
        _error = null;
        _loading = false;
      });
      return;
    }
    if (searchIndex.ready) {
      _searchId++;
      setState(() {
        _loading = false;
        _error = null;
        _routes = RegExp(r'\d').hasMatch(q) ? searchIndex.searchRoutes(q) : <BusRoute>[];
        _stops = searchIndex.searchStops(q);
      });
      _pickTab(q);
    } else {
      setState(() {});
      _debounce = Timer(const Duration(milliseconds: 600), () => _search(q, true));
    }
  }

  void _pickTab(String q) {
    final isNumber = RegExp(r'^\d+$').hasMatch(q);
    final routes = _routes ?? const [], stops = _stops ?? const [];
    if (isNumber && routes.isNotEmpty && stops.isEmpty) _tabs.animateTo(1);
    if (!isNumber && stops.isNotEmpty && routes.isEmpty) _tabs.animateTo(0);
  }

  Future<void> _remember(String q) async {
    final recent = await RecentSearches.add(q);
    if (mounted) setState(() => _recent = recent);
  }

  Future<void> _search([String? text, bool live = false]) async {
    final q = (text ?? _controller.text).trim();
    if (q.isEmpty) return;
    if (text != null && !live) _controller.text = text;
    if (!live) FocusScope.of(context).unfocus();
    if (searchIndex.ready) {
      _onChanged(q);
      if (!live) await _remember(q);
      return;
    }
    final id = ++_searchId;
    setState(() {
      _loading = true;
      _error = null;
      _stops = null;
      _routes = null;
    });

    List<BusRoute> routes = [];
    List<MergedStop> stops = [];
    Object? routeErr, stopErr;

    await Future.wait([
      // 버스 번호는 숫자(또는 숫자-글자)가 들어 있을 때만 찾는다
      if (RegExp(r'\d').hasMatch(q))
        Future.wait(City.all.map((c) => widget.api.searchRoutes(c.code, q)))
            .then((r) => routes = _sortRoutes(r.expand((e) => e).toList(), q))
            .catchError((Object e) {
          routeErr = e;
          return <BusRoute>[];
        }),
      Future.wait(City.all.map((c) => widget.api.searchStops(c.code, q)))
          .then((r) => stops = StopMerger.merge(r.expand((e) => e).toList())
            ..sort((a, b) => a.name.compareTo(b.name)))
          .catchError((Object e) {
        stopErr = e;
        return <MergedStop>[];
      }),
    ]);

    if (!mounted || id != _searchId) return;
    if (!live) await _remember(q);
    if (!mounted || id != _searchId) return;
    setState(() {
      _loading = false;
      _routes = routes;
      _stops = stops;
      if (routes.isEmpty && stops.isEmpty) _error = routeErr ?? stopErr;
    });
    // 숫자만 입력하면 보통 버스 번호를 찾는 것이므로 결과가 있는 쪽 탭으로
    _pickTab(q);
  }

  static List<BusRoute> _sortRoutes(List<BusRoute> routes, String q) => routes
    ..sort((a, b) {
      // 입력과 정확히 같은 번호 → 짧은 번호 → 가나다순
      final ae = a.routeNo == q ? 0 : 1, be = b.routeNo == q ? 0 : 1;
      if (ae != be) return ae - be;
      if (a.routeNo.length != b.routeNo.length) return a.routeNo.length - b.routeNo.length;
      final c = a.routeNo.compareTo(b.routeNo);
      return c != 0 ? c : a.cityCode.compareTo(b.cityCode);
    });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Container(
          height: 42,
          margin: const EdgeInsets.only(right: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
          child: TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            style: const TextStyle(color: Colors.black87, fontSize: 15),
            cursorColor: const Color(0xFF1E88E5),
            onSubmitted: (_) => _search(),
            onChanged: _onChanged,
            decoration: InputDecoration(
              hintText: '버스 번호, 정류장 이름 검색',
              hintStyle: const TextStyle(color: Colors.grey),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.cancel, color: Colors.grey, size: 20),
                      onPressed: () {
                        _controller.clear();
                        _onChanged('');
                      },
                    ),
            ),
          ),
        ),
        bottom: _hasResults
            ? TabBar(controller: _tabs, tabs: [
                Tab(text: '전체 ${(_routes?.length ?? 0) + (_stops?.length ?? 0)}'),
                Tab(text: '버스 ${_routes?.length ?? 0}'),
                Tab(text: '정류장 ${_stops?.length ?? 0}'),
              ])
            : null,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorView(_error!, onRetry: _search);
    if (!_hasResults) return _recentList();
    final routes = _routes!, stops = _stops!;
    return TabBarView(controller: _tabs, children: [
      _allTab(routes, stops),
      routes.isEmpty
          ? const EmptyView('찾는 버스가 없어요')
          : ListView(children: [for (final r in routes) _routeTile(r)]),
      stops.isEmpty
          ? const EmptyView('찾는 정류장이 없어요')
          : ListView(children: [for (final s in stops) _stopTile(s)]),
    ]);
  }

  Widget _allTab(List<BusRoute> routes, List<MergedStop> stops) {
    if (routes.isEmpty && stops.isEmpty) return const EmptyView('검색 결과가 없어요');
    const preview = 5;
    return ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
      if (routes.isNotEmpty) ...[
        _sectionHeader('버스', routes.length, () => _tabs.animateTo(1), routes.length > preview),
        for (final r in routes.take(preview)) _routeTile(r),
      ],
      if (stops.isNotEmpty) ...[
        _sectionHeader('정류장', stops.length, () => _tabs.animateTo(2), stops.length > preview),
        for (final s in stops.take(preview)) _stopTile(s),
      ],
    ]);
  }

  Widget _sectionHeader(String title, int count, VoidCallback onMore, bool showMore) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Row(children: [
          Text('$title $count', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E88E5))),
          const Spacer(),
          if (showMore) TextButton(onPressed: onMore, child: const Text('더보기')),
        ]),
      );

  Widget _routeTile(BusRoute r) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: (_) => _remember(_controller.text.trim()),
        child: routeTile(context, r, widget.api),
      );

  Widget _stopTile(MergedStop s) => ListTile(
        leading: const CircleAvatar(
          radius: 18,
          backgroundColor: Color(0xFFE3F2FD),
          child: Icon(Icons.signpost_rounded, color: Color(0xFF1E88E5), size: 20),
        ),
        title: _highlight(s.name, _controller.text),
        subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: StopCityLine(s)),
        onTap: () {
          _remember(_controller.text.trim());
          Navigator.push(context, MaterialPageRoute(builder: (_) => StopScreen(stop: s, api: widget.api)));
        },
      );

  /// 입력한 글자와 맞는 부분을 파랗게 (공백 무시)
  static Widget _highlight(String name, String query) {
    final q = SearchIndex.normalize(query);
    if (q.isEmpty) return Text(name);
    // 공백을 뺀 이름에서 찾은 위치를 원래 이름 위치로 바꾼다
    final map = <int>[];
    final buf = StringBuffer();
    for (var i = 0; i < name.length; i++) {
      if (name[i].trim().isEmpty) continue;
      map.add(i);
      buf.write(name[i].toLowerCase());
    }
    final idx = buf.toString().indexOf(q);
    if (idx < 0) return Text(name);
    final start = map[idx], end = map[idx + q.length - 1] + 1;
    return Text.rich(TextSpan(children: [
      TextSpan(text: name.substring(0, start)),
      TextSpan(
          text: name.substring(start, end),
          style: const TextStyle(color: Color(0xFF1E88E5), fontWeight: FontWeight.bold)),
      TextSpan(text: name.substring(end)),
    ]));
  }

  Widget _recentList() {
    if (_recent.isEmpty) {
      return const EmptyView('버스 번호나 정류장 이름을 입력하세요.\n아산·천안을 한 번에 찾아요.', icon: Icons.search);
    }
    return ListView(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
        child: Row(children: [
          const Text('최근 검색', style: TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          TextButton(
            onPressed: () async {
              await RecentSearches.clear();
              if (mounted) setState(() => _recent = []);
            },
            child: const Text('전체 삭제'),
          ),
        ]),
      ),
      for (final q in _recent)
        ListTile(
          leading: Icon(RegExp(r'^\d+$').hasMatch(q) ? Icons.directions_bus_outlined : Icons.history,
              color: Colors.grey),
          title: Text(q),
          trailing: IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: () async {
              final r = await RecentSearches.remove(q);
              if (mounted) setState(() => _recent = r);
            },
          ),
          onTap: () => _search(q),
        ),
    ]);
  }
}

Widget routeTile(BuildContext context, BusRoute r, TagoClient api) => ListTile(
      leading: RouteNoBadge(r.routeNo, r.routeType),
      title: Text(r.startStop.isEmpty ? r.routeType : '${r.startStop} → ${r.endStop}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          CityChip(cityName(r.cityCode)),
          const SizedBox(width: 6),
          Text(r.routeType, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ]),
      ),
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => RouteScreen(route: r, api: api))),
    );
