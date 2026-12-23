import 'package:asan_bus/main.dart';
import 'package:asan_bus/models/models.dart';
import 'package:asan_bus/screens/favorites_screen.dart';
import 'package:asan_bus/screens/privacy_screen.dart';
import 'package:asan_bus/screens/settings_screen.dart';
import 'package:asan_bus/services/favorites.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('폰 아래쪽 버튼 막대가 화면 끝을 가리지 않는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    const bar = FakeViewPadding(bottom: 48 * 3);
    tester.view.padding = bar;
    tester.view.viewPadding = bar;
    addTearDown(tester.view.reset);
    const barTop = 2340 / 3 - 48;

    await tester.pumpWidget(const AsanBusApp());
    await tester.pump();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    expect(tester.getBottomLeft(find.byType(HomeScreen)).dy, barTop);

    nav.push(MaterialPageRoute(builder: (_) => const PrivacyScreen()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final last = find.textContaining('시행일:');
    await tester.scrollUntilVisible(last, 400,
        scrollable: find.descendant(of: find.byType(PrivacyScreen), matching: find.byType(Scrollable)).first);
    await tester.drag(find.byType(PrivacyScreen), const Offset(0, -2000));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getBottomLeft(last).dy, lessThan(barTop));

    nav.push(MaterialPageRoute(builder: (_) => const OpenSourceLicensesScreen()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getBottomLeft(find.byType(LicensePage)).dy, barTop);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('즐겨찾기가 많아도 마지막 카드가 버튼 막대 위에서 끝난다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    const bar = FakeViewPadding(bottom: 48 * 3);
    tester.view.padding = bar;
    tester.view.viewPadding = bar;
    addTearDown(tester.view.reset);

    await favorites.load();
    for (var i = 1; i <= 20; i++) {
      await favorites.toggleRoute(BusRoute(cityCode: '34040', routeId: 'R$i', routeNo: '${100 + i}'));
    }
    await tester.pumpWidget(const AsanBusApp());
    await tester.pump();
    final list = find.descendant(of: find.byType(FavoritesScreen), matching: find.byType(ListView));
    for (var i = 0; i < 5; i++) {
      await tester.drag(list, const Offset(0, -1500));
      await tester.pump(const Duration(seconds: 1));
    }
    final lastCard = find.ancestor(of: find.text('120'), matching: find.byType(Card));
    expect(tester.getBottomLeft(lastCard).dy, lessThan(2340 / 3 - 48));
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues({});
    await favorites.load();
  });
}
