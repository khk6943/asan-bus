import 'package:material_ui/material_ui.dart';

import '../services/alarms.dart';

/// 켜져 있는 도착·하차 알림을 화면 위에 보여주고 끌 수 있게 한다.
class AlarmBanner extends StatelessWidget {
  const AlarmBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: alarms,
      builder: (context, _) {
        if (!alarms.isActive) return const SizedBox.shrink();
        final a = alarms.alight;
        return Container(
          width: double.infinity,
          color: const Color(0xFFE3F2FD),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(children: [
            for (final x in alarms.arrival)
              _row(Icons.notifications_active, '${x.label} 알림', () => alarms.removeArrival(x)),
            if (a != null)
              _row(
                Icons.hail,
                '${a.label} 알림${a.lastDistance == null ? '' : ' · ${_dist(a.lastDistance!)} 남음'}',
                alarms.clearAlight,
              ),
          ]),
        );
      },
    );
  }

  static String _dist(double m) => m >= 1000 ? '${(m / 1000).toStringAsFixed(1)}km' : '${m.round()}m';

  Widget _row(IconData icon, String text, VoidCallback onCancel) => Row(children: [
        const SizedBox(width: 12),
        Icon(icon, size: 18, color: const Color(0xFF1565C0)),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        TextButton(onPressed: onCancel, child: const Text('끄기')),
      ]);
}
