import 'package:material_ui/material_ui.dart';

/// "경유 정류장 57 | 21 / 30초 | 0대 운행중" 같은 상태 줄과 남은 시간 막대
class RefreshStrip extends StatelessWidget {
  final String left;
  final String right;
  final int elapsed;
  final int period;
  final bool loading;
  final Color color;
  const RefreshStrip({
    required this.left,
    required this.right,
    required this.elapsed,
    required this.period,
    required this.loading,
    required this.color,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Row(children: [
            Expanded(child: Text(left, style: const TextStyle(fontSize: 13))),
            Text(loading ? '불러오는 중…' : '$elapsed / $period초',
                style: const TextStyle(fontSize: 13, color: Colors.grey)),
            Expanded(
                child: Text(right,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600))),
          ]),
        ),
        LinearProgressIndicator(
          value: loading ? null : (elapsed / period).clamp(0, 1).toDouble(),
          minHeight: 3,
          color: color,
          backgroundColor: color.withValues(alpha: 0.15),
        ),
      ]),
    );
  }
}

/// 헤더 아래 버튼 (소요시간·운행경로 같은 모양)
class HeaderButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool selected;
  const HeaderButton(this.label, this.icon, this.onPressed, {this.selected = false, super.key});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: selected ? Colors.white : c,
            backgroundColor: selected ? c : Colors.white,
            side: BorderSide(color: c.withValues(alpha: 0.5)),
            padding: const EdgeInsets.symmetric(vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(label, style: const TextStyle(fontSize: 14)),
        ),
      ),
    );
  }
}
