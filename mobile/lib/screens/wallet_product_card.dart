import 'package:material_ui/material_ui.dart';

import '../utils/money.dart';

/// A visual representation of records in FinanControl, not a live bank card.
class WalletProductCard extends StatelessWidget {
  const WalletProductCard({super.key, required this.record, required this.isCard,
    required this.title, required this.institutionLabel, required this.balance,
    required this.spending, required this.onEdit, required this.onArchive,
    this.onOpen, this.onDeleteDraft});

  final Map<String, Object?> record;
  final bool isCard;
  final String title;
  final String institutionLabel;
  final int balance;
  final int spending;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback? onOpen;
  final VoidCallback? onDeleteDraft;

  @override
  Widget build(BuildContext context) {
    final data = record['data'] as Map;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pending = record['localPending'] == true;
    final archived = data['archived'] == true;
    final limit = (data['creditLimit'] as num?)?.toInt() ?? 0;
    final last4 = data['last4'] as String? ?? '';
    final accent = switch (data['institution']) {
      'nequi' => const Color(0xFFE6AEFC),
      'nu' => const Color(0xFFC8AAFF),
      _ => const Color(0xFFFFD60A),
    };
    final base = switch (data['institution']) {
      'nequi' => const Color(0xFF301A36),
      'nu' => const Color(0xFF251644),
      _ => const Color(0xFF191919),
    };
    return Card(clipBehavior: Clip.antiAlias, child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(onTap: onOpen, child: Container(
          decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [base, const Color(0xFF101010)],
          )),
          padding: const EdgeInsets.fromLTRB(20, 16, 10, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(isCard ? Icons.credit_card_rounded : Icons.account_balance_wallet_outlined, color: accent, size: 23),
              const SizedBox(width: 10),
              Expanded(child: Text(institutionLabel.toUpperCase(), style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1.3))),
              PopupMenuButton<String>(
                tooltip: 'Administrar producto',
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: (value) { if (value == 'edit') onEdit(); if (value == 'archive') onArchive(); if (value == 'delete') onDeleteDraft?.call(); },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Editar')),
                  PopupMenuItem(value: 'archive', child: Text(archived ? 'Reactivar' : 'Archivar')),
                  if (onDeleteDraft != null) const PopupMenuItem(value: 'delete', child: Text('Eliminar borrador')),
                ],
              ),
            ]),
            Text(title, style: theme.textTheme.titleMedium?.copyWith(color: Colors.white)),
            const SizedBox(height: 6),
            Text(last4.isEmpty ? (isCard ? 'Tarjeta de crédito' : 'Cuenta financiera') : '•••• $last4', style: const TextStyle(color: Color(0xFFCECECE))),
            const SizedBox(height: 22),
            Text(pending ? 'Estimación con cambios locales' : isCard ? 'Cupo disponible estimado' : 'Saldo calculado', style: const TextStyle(color: Color(0xFFCECECE), fontSize: 12)),
            const SizedBox(height: 5),
            Text(money(balance), style: theme.textTheme.headlineSmall?.copyWith(color: accent, fontWeight: FontWeight.w800)),
            if (isCard) ...[
              const SizedBox(height: 13),
              ClipRRect(borderRadius: BorderRadius.circular(12), child: LinearProgressIndicator(
                value: limit <= 0 ? 0.0 : (spending / limit).clamp(0.0, 1.0).toDouble(),
                color: accent, backgroundColor: const Color(0xFF484848), minHeight: 5,
              )),
              const SizedBox(height: 8),
              Text('Consumos registrados: ${money(spending)}', style: const TextStyle(color: Color(0xFFCECECE), fontSize: 12)),
            ],
          ]),
        )),
        Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 12), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (pending || archived) ...[
              Row(children: [Icon(record['localReview'] == true ? Icons.sync_problem : pending ? Icons.cloud_upload_outlined : Icons.archive_outlined, size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8), Expanded(child: Text(record['localReview'] == true ? 'Requiere revisión' : pending ? 'Pendiente de sincronización' : 'Archivada'))]),
              const SizedBox(height: 12),
            ],
            if (isCard) ...[
              Text('Cupo total: ${money(limit)}', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Text('Corte: día ${data['closingDay']} · Pago: día ${data['dueDay']}', style: theme.textTheme.bodySmall),
            ] else ...[
              Text('Saldo inicial: ${money((data['initialBalance'] as num?)?.toInt() ?? 0)}', style: theme.textTheme.bodySmall),
              if (data['verifiedBalance'] is num) ...[
                const SizedBox(height: 6),
                Text('Verificado manualmente: ${money((data['verifiedBalance'] as num).toInt())}', style: theme.textTheme.titleSmall),
                Text('Fecha: ${data['verifiedOn'] ?? '—'} · Diferencia: ${money((data['verifiedBalance'] as num).toInt() - balance)}', style: theme.textTheme.bodySmall),
              ] else Text('Sin verificación manual del saldo bancario.', style: theme.textTheme.bodySmall),
            ],
            if (onOpen != null) Align(alignment: Alignment.centerRight, child: TextButton.icon(
              onPressed: onOpen, icon: const Icon(Icons.arrow_forward_rounded, size: 17), label: const Text('Ver movimientos'),
            )) else const Padding(padding: EdgeInsets.only(top: 8), child: Text('Sincroniza para vincular movimientos a este producto.')),
          ],
        )),
      ],
    ));
  }
}
