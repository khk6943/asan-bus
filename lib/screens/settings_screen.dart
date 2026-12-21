import 'package:material_ui/material_ui.dart';

import '../config.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final builtIn = ApiKeyStore.buildTimeKey.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('공공데이터포털 API 키', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        Text(
          ApiKeyStore.hasKey
              ? (builtIn ? '앱에 키가 들어 있어요. 다른 키를 쓰려면 아래에 입력하세요.' : '키가 저장되어 있어요.')
              : '키가 없어요. data.go.kr 마이페이지의 "일반 인증키(Decoding)"를 붙여 넣으세요.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          obscureText: _obscure,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: '인증키',
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          FilledButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await ApiKeyStore.save(_controller.text);
              _controller.clear();
              if (!mounted) return;
              setState(() {});
              messenger.showSnackBar(const SnackBar(content: Text('저장했어요')));
            },
            child: const Text('저장'),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () async {
              await ApiKeyStore.save('');
              if (mounted) setState(() {});
            },
            child: const Text('입력한 키 지우기'),
          ),
        ]),
        const Divider(height: 40),
        const Text('정보', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        const Text(
          '버스 정보: 국토교통부 TAGO (공공데이터포털)\n'
          '지도: © OpenStreetMap contributors\n\n'
          '같은 정류장이 아산·천안 데이터에 따로 등록된 경우 위치로 묶어서 두 도시 버스를 함께 보여줘요.',
          style: TextStyle(fontSize: 13),
        ),
      ]),
    );
  }
}
