import 'package:material_ui/material_ui.dart';

import '../utils/money.dart';

const goalIconKeys = <String>[
  'general', 'laptop', 'phone', 'motorcycle', 'travel', 'home',
  'education', 'emergency', 'investment', 'debt',
];

String goalIconLabel(String value) => switch (value) {
  'laptop' => 'Computador',
  'phone' => 'Celular',
  'motorcycle' => 'Moto',
  'travel' => 'Viaje',
  'home' => 'Vivienda',
  'education' => 'Estudios',
  'emergency' => 'Fondo de emergencia',
  'investment' => 'Inversión',
  'debt' => 'Pago de deuda',
  _ => 'Personalizada',
};

IconData goalIcon(String? value) => switch (value) {
  'laptop' => Icons.laptop_mac_rounded,
  'phone' => Icons.smartphone_rounded,
  'motorcycle' => Icons.two_wheeler_rounded,
  'travel' => Icons.flight_takeoff_rounded,
  'home' => Icons.home_outlined,
  'education' => Icons.school_outlined,
  'emergency' => Icons.health_and_safety_outlined,
  'investment' => Icons.trending_up_rounded,
  'debt' => Icons.receipt_long_outlined,
  _ => Icons.flag_rounded,
};

String goalPriorityLabel(String? value) => switch (value) {
  'high' => 'Alta',
  'low' => 'Baja',
  _ => 'Normal',
};

String goalStatusLabel(String value) => switch (value) {
  'paused' => 'Pausada',
  'archived' => 'Archivada',
  'completed' => 'Alcanzada',
  'overdue' => 'Vencida',
  _ => 'Activa',
};

/// Completion is derived from the ledger. A withdrawal may reopen a goal.
String goalDisplayStatus(Map data, DateTime now) {
  if (data['status'] == 'archived') return 'archived';
  final target = (data['targetAmount'] as num?)?.toInt() ?? 0;
  final saved = (data['savedAmount'] as num?)?.toInt() ?? 0;
  if (target > 0 && saved >= target) return 'completed';
  if (data['status'] == 'paused') return 'paused';
  final deadline = DateTime.tryParse(data['targetDate'] as String? ?? '');
  if (deadline != null && DateTime(now.year, now.month, now.day)
      .isAfter(DateTime(deadline.year, deadline.month, deadline.day))) {
    return 'overdue';
  }
  return 'active';
}

class GoalOverviewCard extends StatelessWidget {
  const GoalOverviewCard({super.key, required this.record,
    required this.onOpen, required this.onEdit, required this.onSimulate,
    this.onDeleteDraft});

  final Map<String, Object?> record;
  final VoidCallback? onOpen;
  final VoidCallback onEdit;
  final VoidCallback onSimulate;
  final VoidCallback? onDeleteDraft;

  @override
  Widget build(BuildContext context) {
    final data = record['data'] as Map;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = goalDisplayStatus(data, DateTime.now());
    final target = (data['targetAmount'] as num?)?.toInt() ?? 0;
    final saved = (data['savedAmount'] as num?)?.toInt() ?? 0;
    final progress = target <= 0 ? 0.0 : (saved / target).clamp(0.0, 1.0).toDouble();
    final remaining = (target - saved).clamp(0, target > 0 ? target : 0).toInt();
    final pending = record['localPending'] == true;
    final review = record['localReview'] == true;
    final targetDate = data['targetDate'] as String? ?? '';
    final deadline = DateTime.tryParse(targetDate);
    final today = DateTime.now();
    final days = deadline == null ? null : DateTime(deadline.year, deadline.month, deadline.day)
        .difference(DateTime(today.year, today.month, today.day)).inDays;
    final iconKey = data['icon'] as String?;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: onOpen,
          child: Container(
            decoration: const BoxDecoration(color: Color(0xFF171717)),
            child: Stack(children: [
              Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _GoalArtwork()))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 8, 18),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(goalIconLabel(iconKey ?? 'general').toUpperCase(), style: const TextStyle(
                      color: Color(0xFFFFD60A), fontWeight: FontWeight.w700, fontSize: 11, letterSpacing: 1.4)),
                    const SizedBox(height: 9),
                    Text(data['name'] as String? ?? 'Meta', style: theme.textTheme.titleLarge?.copyWith(color: const Color(0xFFF5F5F5), fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text('${goalStatusLabel(status)} · Prioridad ${goalPriorityLabel(data['priority'] as String?).toLowerCase()}', style: const TextStyle(color: Color(0xFFD1D1D1), fontSize: 12)),
                  ])),
                  const SizedBox(width: 8),
                  Container(
                    width: 58, height: 58,
                    decoration: BoxDecoration(color: const Color(0xFFFFD60A), borderRadius: BorderRadius.circular(20)),
                    child: Icon(goalIcon(iconKey), size: 31, color: const Color(0xFF101010)),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Opciones de la meta',
                    icon: const Icon(Icons.more_vert, color: Colors.white),
                    onSelected: (value) { if (value == 'edit') onEdit(); if (value == 'delete') onDeleteDraft?.call(); },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Editar o cambiar estado')),
                      if (onDeleteDraft != null) const PopupMenuItem(value: 'delete', child: Text('Eliminar borrador')),
                    ],
                  ),
                ]),
              ),
            ]),
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(18, 18, 18, 12), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pending) ...[
              Row(children: [Icon(review ? Icons.sync_problem : Icons.cloud_upload_outlined, size: 17, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8), Expanded(child: Text(review ? 'Requiere revisión' : 'Pendiente de sincronizar', style: theme.textTheme.bodySmall))]),
              const SizedBox(height: 12),
            ],
            Text('ACUMULADO', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.0, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 3),
            Text(money(saved), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            Text('Objetivo: ${money(target)}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 18),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: progress),
              duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 450),
              builder: (_, value, __) => ClipRRect(borderRadius: BorderRadius.circular(12), child: LinearProgressIndicator(
                value: value, minHeight: 8, color: const Color(0xFFFFD60A),
                backgroundColor: scheme.surfaceContainerHighest,
              )),
            ),
            const SizedBox(height: 9),
            Row(children: [Expanded(child: Text('Faltan ${money(remaining)}', style: theme.textTheme.bodySmall)),
              Text('${(progress * 100).round()}%', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))]),
            if (days != null) ...[const SizedBox(height: 8), Text(days < 0 ? 'Fecha objetivo: $targetDate' : '$days días hasta el objetivo', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant))],
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (onOpen != null) FilledButton.icon(onPressed: onOpen, icon: const Icon(Icons.arrow_forward_rounded, size: 18), label: const Text('Ver meta')),
              OutlinedButton.icon(onPressed: onSimulate, icon: const Icon(Icons.calculate_outlined, size: 18), label: const Text('Simular')),
            ]),
            if (onOpen == null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Sincroniza los cambios de la meta antes de abrir su historial.', style: theme.textTheme.bodySmall)),
          ],
        )),
      ]),
    );
  }
}

class _GoalArtwork extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0x18FFD60A)..style = PaintingStyle.stroke..strokeWidth = 1.2;
    final center = Offset(size.width * .88, size.height * .28);
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(center, 36.0 + i * 19, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GoalArtwork oldDelegate) => false;
}
