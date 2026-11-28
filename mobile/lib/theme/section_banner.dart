import 'package:material_ui/material_ui.dart';

/// Shared editorial header with readable contrast in either theme.
class SectionBanner extends StatelessWidget {
  const SectionBanner({super.key, required this.title, required this.subtitle,
    required this.icon});
  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(colors: [Color(0xFF101010), Color(0xFF343023)]),
    ),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('FINANCONTROL', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: const Color(0xFFFFD60A), letterSpacing: 2, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white)),
        const SizedBox(height: 6),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: const Color(0xFFE0E0E0))),
      ])),
      const SizedBox(width: 12),
      Container(width: 52, height: 52, decoration: BoxDecoration(color: const Color(0xFFFFD60A), borderRadius: BorderRadius.circular(17)), child: Icon(icon, color: const Color(0xFF101010), size: 28)),
    ]),
  );
}
