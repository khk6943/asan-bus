import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import '../services/recent_searches.dart';
import '../services/stop_merger.dart';
import '../widgets/common.dart';
import 'route_screen.dart';
import 'stop_screen.dart';

/// 정류장(이름·번호) / 노선(번호) 검색. 아산·천안을 함께 찾는다.
class SearchScreen extends StatefulWidget {
  final TagoClient api;
  const SearchScreen({required this.api, super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)..addListener(_onTab);
  final _controller = TextEditingController();
  List<MergedStop>? _stops;
  List<BusRoute>? _routes;
  Object? _error;
  bool _loading = false;
  String _lastQuery = '';
  List<String> _recent = [];

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  Future<void> _loadRecent() async {
    final r = await RecentSearches.load(_isStopTab);
    if (mounted) setState(() => _recent = r);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onTab() {
    if (_tabs.indexIsChanging) return;
    _loadRecent();
    if (_controller.text.trim().isNotEmpty) _search();
    setState(() {});
  }

  bool get _isStopTab => _tabs.index == 0;

  Future<void> _search() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    final mode = _isStopTab;
    if (q == _lastQuery && (mode ? _stops != null : _routes != null)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (mode) {
        final res = await Future.wait(City.all.map((c) => widget.api.searchStops(c.code, q)));
        final merged = StopMerger.merge(res.expand((e) => e).toList())
          ..sort((a, b) => a.name.compareTo(b.name));
        if (mounted) setState(() => _stops = merged);
      } else {
        final res = await Future.wait(City.all.map((c) => widget.api.searchRoutes(c.code, q)));
        final routes = res.expand((e) => e).toList()
          ..sort((a, b) {
            // 입력과 정확히 같은 번호 → 짧은 번호 → 가나다순
            final ae = a.routeNo == q ? 0 : 1, be = b.routeNo == q ? 0 : 1;
            if (ae != be) return ae - be;
            if (a.routeNo.length != b.routeNo.length) return a.routeNo.length - b.routeNo.length;
            return a.routeNo.compareTo(b.routeNo);
          });
        if (mounted) setState(() => _routes = routes);
      }
      _lastQuery = q;
      final recent = await RecentSearches.add(mode, q);
      if (mounted && mode == _isStopTab) setState(() => _recent = recent);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: TextField(
          controller: _controller,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) {
            _lastQuery = '';
            _search();
          },
          onChanged: (_) => setState(() {
            _stops = null;
            _routes = null;
          }),
          decoration: InputDecoration(
            hintText: _isStopTab ? '정류장 이름 또는 번호 (예: 천안아산역)' : '버스 번호 (예: 1000)',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() {
                      _controller.clear();
                      _stops = null;
                      _routes = null;
                    }),
                  ),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ),
      TabBar(
        controller: _tabs,
        labelColor: Theme.of(context).colorScheme.primary,
        unselectedLabelColor: Colors.grey,
        indicatorColor: Theme.of(context).colorScheme.primary,
        tabs: const [Tab(text: '정류장'), Tab(text: '버스 노선')],
      ),
      Expanded(child: _results()),
    ]);
  }

  /// 검색 전에는 최근 검색어를 보여준다
  Widget _recentOr(Widget empty) {
    if (_recent.isEmpty || _controller.text.trim().isNotEmpty) return empty;
    final stopsTab = _isStopTab;
    return ListView(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
        child: Row(children: [
          const Text('최근 검색', style: TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          TextButton(
            onPressed: () async {
              await RecentSearches.clear(stopsTab);
              _loadRecent();
            },
            child: const Text('전체 삭제'),
          ),
        ]),
      ),
      for (final q in _recent)
        ListTile(
          leading: const Icon(Icons.history, color: Colors.grey),
          title: Text(q),
          trailing: IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: () async {
              final r = await RecentSearches.remove(stopsTab, q);
              if (mounted) setState(() => _recent = r);
            },
          ),
          onTap: () {
            _controller.text = q;
            _lastQuery = '';
            _search();
          },
        ),
    ]);
  }

  Widget _results() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ErrorView(_error!, onRetry: () {
        _lastQuery = '';
        _search();
      });
    }
    if (_isStopTab) {
      final stops = _stops;
      if (stops == null) {
        return _recentOr(const EmptyView('정류장 이름이나 번호를 입력하고 검색하세요.\n아산·천안 정류장을 함께 찾아요.',
            icon: Icons.search));
      }
      if (stops.isEmpty) return const EmptyView('검색 결과가 없어요');
      return ListView.separated(
        itemCount: stops.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final s = stops[i];
          return ListTile(
            leading: const Icon(Icons.signpost_outlined),
            title: Text(s.name),
            subtitle: Text(stopSubtitle(s)),
            onTap: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => StopScreen(stop: s, api: widget.api))),
          );
        },
      );
    }
    final routes = _routes;
    if (routes == null) {
      return _recentOr(const EmptyView('버스 번호를 입력하고 검색하세요.', icon: Icons.search));
    }
    if (routes.isEmpty) return const EmptyView('검색 결과가 없어요');
    return ListView.separated(
      itemCount: routes.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) => routeTile(context, routes[i], widget.api),
    );
  }
}

Widget routeTile(BuildContext context, BusRoute r, TagoClient api) => ListTile(
      leading: RouteNoBadge(r.routeNo, r.routeType),
      title: Text(r.startStop.isEmpty ? r.routeType : '${r.startStop} → ${r.endStop}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Row(children: [
        CityChip(cityName(r.cityCode)),
        const SizedBox(width: 6),
        Text(r.routeType),
      ]),
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => RouteScreen(route: r, api: api))),
    );
