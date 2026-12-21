import 'package:material_ui/material_ui.dart';

import 'api/tago_client.dart';
import 'config.dart';
import 'screens/favorites_screen.dart';
import 'screens/nearby_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'services/favorites.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiKeyStore.load();
  await favorites.load();
  runApp(const AsanBusApp());
}

class AsanBusApp extends StatelessWidget {
  const AsanBusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '아산·천안 버스',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1565C0), useMaterial3: true),
      darkTheme: ThemeData(
          colorSchemeSeed: const Color(0xFF1565C0), brightness: Brightness.dark, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _api = TagoClient();
  int _index = 0;
  // 내 주변 탭은 처음 열 때 위치 권한을 묻도록 늦게 만든다
  final _built = <int>{0};

  @override
  Widget build(BuildContext context) {
    final pages = [
      FavoritesScreen(api: _api),
      SearchScreen(api: _api),
      NearbyScreen(api: _api),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('아산·천안 버스'),
        actions: [
          IconButton(
            tooltip: '설정',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
              setState(() {});
            },
          ),
        ],
      ),
      body: Column(children: [
        if (!ApiKeyStore.hasKey)
          MaterialBanner(
            content: const Text('API 키가 없어 버스 정보를 불러올 수 없어요.'),
            actions: [
              TextButton(
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
                  setState(() {});
                },
                child: const Text('키 입력'),
              ),
            ],
          ),
        Expanded(
          child: IndexedStack(
            index: _index,
            children: [
              for (var i = 0; i < pages.length; i++) _built.contains(i) ? pages[i] : const SizedBox(),
            ],
          ),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _built.add(i);
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.star_border), selectedIcon: Icon(Icons.star), label: '즐겨찾기'),
          NavigationDestination(icon: Icon(Icons.search), label: '검색'),
          NavigationDestination(icon: Icon(Icons.near_me_outlined), selectedIcon: Icon(Icons.near_me), label: '내 주변'),
        ],
      ),
    );
  }
}
