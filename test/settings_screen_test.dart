import 'dart:io';

import 'package:asan_bus/config.dart';
import 'package:asan_bus/screens/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('앱 버전을 1.0.0 (번호) 모양으로 보여준다', (tester) async {
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $appVersion+'));
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    expect(find.text('$appVersion ($buildNumber)'), findsOneWidget);
  });

  testWidgets('정보 출처와 정부 기관 앱이 아니라는 안내를 보여준다 (구글 플레이 규칙)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    expect(find.textContaining('data.go.kr'), findsOneWidget);
    expect(find.textContaining('정부 기관이 만들거나 운영하는 앱이 아니에요'), findsOneWidget);
  });

  testWidgets('설정에서 개인정보처리방침을 연다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.tap(find.text('개인정보처리방침'));
    await tester.pumpAndSettle();
    expect(find.text('아산·천안 버스 개인정보처리방침'), findsOneWidget);
    expect(find.text('1. 위치'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('7. 운영자와 문의'), 300, scrollable: find.byType(Scrollable).first);
  });

  testWidgets('설정에서 오픈소스 라이선스를 연다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.tap(find.text('오픈소스 라이선스'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('오픈소스 라이선스'), findsOneWidget);
    expect(find.text('아산·천안 버스'), findsOneWidget);
  });
}
