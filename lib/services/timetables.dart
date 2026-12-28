import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../api/tago_client.dart';
import '../config.dart';
import '../models/models.dart';
import 'arrival_loader.dart' show sharedRouteId;

/// 기점 출발 시간표. 서버에서 하루에 한 번 받아 폰에 저장해 둔다.
class Timetables extends ChangeNotifier {
  Map<String, Timetable> _byRoute = {};
  Set<String> holidays = {};
  DateTime? _updatedAt;
  bool _loading = false;

  Timetable? of(BusRoute r) => _byRoute[sharedRouteId(r.routeId)];

  // v1은 노선 네 개, v2는 아산만 있던 때의 파일
  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/timetables_v3.json');

  Future<void> init(TagoClient api) async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _set(
          [for (final t in j['items'] as List) Timetable.fromJson(Map<String, dynamic>.from(t as Map))],
          (j['holidays'] as List).cast<String>(),
          DateTime.parse(j['updatedAt'] as String),
        );
      }
    } catch (_) {
      // 깨진 파일이면 새로 받는다
    }
    await refreshIfOld(api);
  }

  Future<void> refreshIfOld(TagoClient api) async {
    final at = _updatedAt;
    // 날짜가 바뀌면 다시 받는다. 방학이 시작하거나 끝나는 날 아침에 어제 시간표를 보여주지 않기 위해서다
    if (_loading || at != null && _koreaDay(at) == _koreaDay(DateTime.now())) return;
    _loading = true;
    try {
      final both = await Future.wait([for (final c in [City.asan, City.cheonan]) api.timetables(c.code)]);
      final items = [for (final r in both) ...r.items];
      final days = both.first.holidays;
      final now = DateTime.now();
      _set(items, days, now);
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'updatedAt': now.toIso8601String(),
        'holidays': days,
        'items': [for (final t in items) t.toJson()],
      }));
    } catch (_) {
      // 못 받으면 저장된 시간표를 쓰고, 다음에 화면을 열 때 다시 받는다
    } finally {
      _loading = false;
    }
  }

  void _set(List<Timetable> items, List<String> days, DateTime at) {
    _byRoute = {for (final t in items) sharedRouteId(t.routeId): t};
    holidays = days.toSet();
    _updatedAt = at;
    notifyListeners();
  }

  @visibleForTesting
  void setForTest(List<Timetable> items, [List<String> holidays = const []]) =>
      _set(items, holidays, DateTime.now());
}

final timetables = Timetables();

String _koreaDay(DateTime t) => t.toUtc().add(const Duration(hours: 9)).toIso8601String().substring(0, 10);

/// 폰의 시간대와 상관없이 한국 시각
DateTime realKoreaNow() => DateTime.now().toUtc().add(const Duration(hours: 9));

/// 시험에서 바꿀 수 있다
DateTime Function() koreaNow = realKoreaNow;

/// `2026-12-22` → `12월 22일`
String formatChecked(String ymd) {
  final d = DateTime.tryParse(ymd);
  return d == null ? ymd : '${d.month}월 ${d.day}일';
}
