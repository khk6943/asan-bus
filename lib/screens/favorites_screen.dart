import 'package:material_ui/material_ui.dart';

import '../api/tago_client.dart';
import '../services/favorites.dart';
import '../widgets/common.dart';
import 'search_screen.dart';
import 'stop_screen.dart';

class FavoritesScreen extends StatelessWidget {
  final TagoClient api;
  const FavoritesScreen({required this.api, super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: favorites,
      builder: (context, _) {
        if (favorites.stops.isEmpty && favorites.routes.isEmpty) {
          return const EmptyView(
            '아직 즐겨찾기가 없어요.\n정류장이나 노선 화면에서 ☆를 눌러 추가하세요.',
            icon: Icons.star_border,
          );
        }
        return ListView(children: [
          if (favorites.stops.isNotEmpty) const _Header('정류장'),
          for (final s in favorites.stops)
            Dismissible(
              key: ValueKey('s${s.key}'),
              direction: DismissDirection.endToStart,
              background: _deleteBg(),
              onDismissed: (_) => favorites.toggleStop(s),
              child: ListTile(
                leading: const Icon(Icons.signpost, color: Colors.amber),
                title: Text(s.name),
                subtitle: Text(stopSubtitle(s)),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => StopScreen(stop: s, api: api))),
              ),
            ),
          if (favorites.routes.isNotEmpty) const _Header('버스 노선'),
          for (final r in favorites.routes)
            Dismissible(
              key: ValueKey('r${r.key}'),
              direction: DismissDirection.endToStart,
              background: _deleteBg(),
              onDismissed: (_) => favorites.toggleRoute(r),
              child: routeTile(context, r, api),
            ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('왼쪽으로 밀면 삭제돼요', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
        ]);
      },
    );
  }

  Widget _deleteBg() => Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      );
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text,
            style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
      );
}
