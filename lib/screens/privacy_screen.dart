import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 개인정보처리방침. 글은 assets/privacy.txt 한 곳에만 있고, 서버의 /privacy 페이지도 같은 글을 쓴다.
class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key});

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  final _text = rootBundle.loadString('assets/privacy.txt');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('개인정보처리방침')),
      body: FutureBuilder(
        future: _text,
        builder: (context, snapshot) {
          final text = snapshot.data;
          if (text == null) return const Center(child: CircularProgressIndicator());
          return SelectionArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                for (final line in text.split('\n'))
                  if (line.trim().isNotEmpty) _line(line.trim()),
              ],
            ),
          );
        },
      ),
    );
  }

  /// "# 제목", "## 소제목", "- 항목", 나머지는 문단
  Widget _line(String line) {
    const body = TextStyle(fontSize: 15, height: 1.5);
    if (line.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 6),
        child: Text(line.substring(3), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      );
    }
    if (line.startsWith('# ')) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(line.substring(2), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      );
    }
    if (line.startsWith('- ')) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('•  ', style: body),
          Expanded(child: Text(line.substring(2), style: body)),
        ]),
      );
    }
    return Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(line, style: body));
  }
}
