import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api/tago_client.dart';
import 'screens/favorites_screen.dart';
import 'screens/nearby_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'services/favorites.dart';
import 'services/search_index.dart';
import 'services/timetables.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await favorites.load();
  runApp(const AsanBusApp());
}

/// 앱 대표 색 (밝은 파랑)
const brandBlue = Color(0xFF1E88E5);

ThemeData buildLightTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandBlue,
    brightness: Brightness.light,
  ).copyWith(primary: brandBlue, surface: Colors.white);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFFF5F7FA),
    appBarTheme: const AppBarTheme(
      backgroundColor: brandBlue,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: Color(0xCCFFFFFF),
      indicatorColor: Colors.white,
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
    ),
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0.5,
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    ),
    listTileTheme: const ListTileThemeData(tileColor: Colors.white),
  );
}

class AsanBusApp extends StatelessWidget {
  const AsanBusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '아산·천안 버스',
      debugShowCheckedModeBanner: false,
      theme: buildLightTheme(),
      themeMode: ThemeMode.light, // 폰이 다크 모드여도 밝은 화면
      // 폰 아래쪽 버튼 막대(뒤로·홈)가 화면 끝을 가리지 않게 모든 화면을 막대 위에서 끝낸다
      // 폰이 다크 모드여도 밝은 바탕 위의 버튼이 보이도록 어두운 색으로 그리게 한다
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(systemNavigationBarIconBrightness: Brightness.dark),
        child: ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: SafeArea(top: false, left: false, right: false, child: child!),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  final _api = TagoClient();
  late final TabController _tabs = TabController(length: 3, vsync: this)
    ..addListener(() {
      if (_tabs.index != _index) {
        setState(() {
          _index = _tabs.index;
          _built.add(_index);
        });
      }
    });
  int _index = 0;
  // 내 주변 탭은 처음 열 때 위치 권한을 묻도록 늦게 만든다
  final _built = <int>{0};
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    searchIndex.addListener(_repairFavorites);
    searchIndex.init(_api); // 검색 목록 (뒤에서)
    timetables.init(_api);
    // 앱을 끄지 않고 며칠씩 쓰는 폰에서도 목록과 시간표가 오래되지 않게 한다
    _lifecycle = AppLifecycleListener(onResume: () {
      searchIndex.refreshIfOld(_api);
      timetables.refreshIfOld(_api);
    });
  }

  void _repairFavorites() {
    if (searchIndex.ready) favorites.repairStops(searchIndex.repair);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    searchIndex.removeListener(_repairFavorites);
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      FavoritesScreen(api: _api, active: _index == 0),
      NearbyScreen(api: _api, active: _index == 1),
      NearbyScreen(api: _api, mapOnly: true, active: _index == 2),
    ];
    return Scaffold(
      appBar: AppBar(
        // 글자를 크게 쓰는 폰에서도 잘리지 않게 줄인다
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [
            Icon(Icons.directions_bus_filled),
            SizedBox(width: 8),
            Text('아산·천안 버스', style: TextStyle(fontWeight: FontWeight.bold)),
          ]),
        ),
        actions: [
          IconButton(tooltip: '설정', icon: const Icon(Icons.settings_outlined), onPressed: _openSettings),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52 + 46),
          child: Column(children: [
            SearchBarButton(api: _api),
            TabBar(
              controller: _tabs,
              tabs: const [
                _TabLabel(Icons.star_rounded, '즐겨찾기'),
                _TabLabel(Icons.near_me, '내 주변'),
                _TabLabel(Icons.map, '지도'),
              ],
            ),
          ]),
        ),
      ),
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < pages.length; i++) _built.contains(i) ? pages[i] : const SizedBox(),
        ],
      ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  const _TabLabel(this.icon, this.text);

  @override
  Widget build(BuildContext context) => Tab(
        height: 46,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 4), Text(text)]),
        ),
      );
}
