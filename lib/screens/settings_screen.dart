import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'privacy_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(title: const Text('정보')),
      body: ListView(children: [
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('앱 버전'),
          trailing: Text(appVersionLabel, style: TextStyle(fontSize: 14)),
        ),
        const Divider(height: 1),
        const ListTile(
          leading: Icon(Icons.source_outlined),
          title: Text('정보 제공처'),
          subtitle: Text(
            '도착 정보: 국토교통부 TAGO (공공데이터포털 data.go.kr)\n'
            '시간표: 아산시 버스정보시스템, 천안교통정보센터\n'
            '지도: © OpenStreetMap contributors\n\n'
            '이 앱은 개인이 만든 앱이에요. 아산시, 천안시, 국토교통부 같은 정부 기관이 만들거나 운영하는 앱이 아니에요.\n\n'
            '같은 정류장이 아산·천안 데이터에 따로 등록된 경우 위치로 묶어서 두 도시 버스를 함께 보여줘요.',
          ),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: const Text('개인정보처리방침'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(const PrivacyScreen()),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text('오픈소스 라이선스'),
          subtitle: const Text('앱을 만드는 데 쓴 무료 프로그램들의 저작권 안내'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(const OpenSourceLicensesScreen()),
        ),
      ]),
    );
  }
}

/// Flutter가 앱에 들어간 라이브러리의 라이선스를 자동으로 모아 보여주는 화면. 제목만 한국어로 바꾼다.
class OpenSourceLicensesScreen extends StatelessWidget {
  const OpenSourceLicensesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Localizations.override(
      context: context,
      delegates: const [_LicenseTextDelegate()],
      child: const LicensePage(
        applicationName: '아산·천안 버스',
        applicationVersion: '버전 $appVersionLabel',
      ),
    );
  }
}

class _LicenseTexts extends DefaultMaterialLocalizations {
  const _LicenseTexts();

  @override
  String get licensesPageTitle => '오픈소스 라이선스';

  @override
  String licensesPackageDetailText(int licenseCount) => '라이선스 $licenseCount개';
}

class _LicenseTextDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _LicenseTextDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) async => const _LicenseTexts();

  @override
  bool shouldReload(_LicenseTextDelegate old) => false;
}
