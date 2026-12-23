import 'package:flutter/widgets.dart';

/// 사용자가 이 화면을 지금 보고 있는지. 앱을 내려 두었거나 다른 화면에 가려져 있으면 false.
/// 안 보는 동안에는 도착 정보를 묻지 않는다 (공공데이터 하루 한도와 폰 배터리를 아낀다).
bool isBeingViewed(BuildContext context) {
  final state = WidgetsBinding.instance.lifecycleState;
  final open = state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
  return open && (ModalRoute.of(context)?.isCurrent ?? true);
}
