import 'package:material_ui/material_ui.dart';

import '../config.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('정보')),
      body: ListView(padding: const EdgeInsets.all(16), children: const [
        Text(
          '앱 버전: $buildNumber\n\n'
          '버스 정보: 국토교통부 TAGO (공공데이터포털)\n'
          '지도: © OpenStreetMap contributors\n\n'
          '같은 정류장이 아산·천안 데이터에 따로 등록된 경우 위치로 묶어서 두 도시 버스를 함께 보여줘요.',
          style: TextStyle(fontSize: 14),
        ),
      ]),
    );
  }
}
