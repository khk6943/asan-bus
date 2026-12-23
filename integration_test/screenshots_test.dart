// 스토어에 올릴 화면 사진을 찍는다. take_screenshots.sh가 이 파일을 실행하고 "SHOT 이름"마다 화면을 찍는다.
import 'package:asan_bus/main.dart' as app;
import 'package:asan_bus/screens/favorites_screen.dart';
import 'package:asan_bus/screens/nearby_screen.dart';
import 'package:asan_bus/screens/route_screen.dart';
import 'package:asan_bus/screens/search_screen.dart';
import 'package:asan_bus/services/favorites.dart';
import 'package:asan_bus/services/search_index.dart';
import 'package:asan_bus/widgets/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('화면 사진', (tester) async {
    Future<void> wait(int seconds) async {
      for (var i = 0; i < seconds * 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> shot(String name) async {
      // ignore: avoid_print
      print('SHOT $name');
      await wait(5);
    }

    Future<void> search(String text) async {
      await tester.tap(find.byType(SearchBarButton).first);
      await wait(2);
      await tester.enterText(find.byType(TextField), text);
      await wait(5);
      FocusManager.instance.primaryFocus?.unfocus();
      await wait(1);
    }

    Future<void> home() async {
      tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
      await wait(2);
    }

    await app.main();
    for (var i = 0; i < 90 && searchIndex.searchStops('온양온천역').isEmpty; i++) {
      await wait(1);
    }

    await search('천안아산역');
    await shot('search');
    final station = searchIndex.searchStops('천안아산역').firstWhere((s) => s.members.length > 1,
        orElse: () => searchIndex.searchStops('천안아산역').first);
    await home();

    await favorites.toggleStop(station);
    await favorites.toggleStop(searchIndex.searchStops('온양온천역').first);
    final route = searchIndex.searchRoutes('900').first;
    await favorites.toggleRoute(route);
    await wait(40);
    await shot('favorites');

    await tester.tap(find.text(station.name).first);
    await wait(20);
    await shot('stop');
    await home();

    final routeCard = find.descendant(of: find.byType(FavoritesScreen), matching: find.byType(RouteNoBadge));
    await tester.scrollUntilVisible(routeCard, 200,
        scrollable: find.descendant(of: find.byType(FavoritesScreen), matching: find.byType(Scrollable)).first);
    await tester.ensureVisible(routeCard);
    await wait(2);
    await tester.tap(routeCard);
    await wait(25);
    expect(find.byType(RouteScreen), findsOneWidget);
    await shot('route');
    await tester.tap(find.text('운행시간표'));
    await wait(4);
    await shot('timetable');
    await home();

    await tester.tap(find.text('내 주변'));
    await wait(25);
    await shot('nearby');
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('지도')));
    await wait(25);
    expect(find.byType(NearbyScreen), findsWidgets);
    await shot('map');
  }, timeout: const Timeout(Duration(minutes: 12)));
}
