import 'package:material_ui/material_ui.dart';

import '../theme/section_banner.dart';
import 'package:provider/provider.dart';

import '../models/bank_review.dart';
import '../models/movement.dart';
import '../providers/bank_inbox_controller.dart';
import '../providers/finance_provider.dart';
import '../utils/money.dart';
import 'movement_screen.dart';

enum _ReviewAction { edit, link, ignore, duplicate }

class BankInboxScreen extends StatefulWidget {
  const BankInboxScreen({super.key});

  @override
  State<BankInboxScreen> createState() => _BankInboxScreenState();
}

class _BankInboxScreenState extends State<BankInboxScreen> {
  bool _showResolved = false;
  bool _updating = false;

  @override
  Widget build(BuildContext context) {
    final inbox = context.watch<BankInboxController>();
    final reviews = inbox.reviews.where(
      (review) => (review.status != BankReviewStatus.pending) == _showResolved,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bandeja bancaria'),
        actions: [
          IconButton(
            onPressed: inbox.refresh,
            tooltip: 'Actualizar bandeja',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: inbox.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            const SectionBanner(title: 'Revisión bancaria', subtitle: 'Confirma los movimientos detectados antes de incorporarlos.', icon: Icons.account_balance_outlined),
            const SizedBox(height: 14),
            if (inbox.captureSupported) _captureSettings(inbox),
            if (inbox.captureError case final error?)
              ListTile(
                leading: const Icon(Icons.warning_amber_outlined),
                title: Text(error),
              ),
            if (inbox.storeError case final error?)
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(error),
              ),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: const Text('Ver revisados'),
              value: _showResolved,
              onChanged: (value) => setState(() => _showResolved = value),
            ),
            if (inbox.loading)
              const LinearProgressIndicator()
            else if (reviews.isEmpty && inbox.storeError == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  _showResolved
                      ? 'Todavía no hay capturas revisadas.'
                      : 'No hay capturas pendientes.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final review in reviews) _reviewTile(review),
          ],
        ),
      ),
    );
  }

  Widget _captureSettings(BankInboxController inbox) => Card(
        child: ExpansionTile(
          leading: const Icon(Icons.notifications_none_outlined),
          title: const Text('Captura experimental'),
          subtitle: Text(switch (inbox.status) {
            final status when !status.permissionGranted => 'Acceso desactivado',
            final status when !status.listenerConnected =>
              'Servicio de Android sin conexión',
            final status when status.enabledBanks.isEmpty =>
              'Sin entidades autorizadas',
            _ => 'Revisión manual',
          }),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'La captura usa el acceso a notificaciones de Android para las '
                'entidades que autorices. Revisa cada propuesta antes de que '
                'afecte tus saldos. Los formatos requieren prueba física.',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Acceso a notificaciones de Android'),
              trailing: const Icon(Icons.open_in_new),
              onTap: inbox.openSettings,
            ),
            for (final bank in BankInstitution.values)
              SwitchListTile(
                title: Text(bank.label),
                value: inbox.status.enabledBanks.contains(bank),
                onChanged: inbox.changingSettings
                    ? null
                    : (enabled) => inbox.setBankEnabled(bank, enabled),
              ),
          ],
        ),
      );

  Widget _reviewTile(BankReview review) {
    final movement = review.reviewMovement;
    final status = switch (review.status) {
      BankReviewStatus.pending => 'Pendiente',
      BankReviewStatus.confirmed => 'Confirmado',
      BankReviewStatus.ignored => 'Ignorado',
      BankReviewStatus.duplicate => 'Duplicado',
      BankReviewStatus.linked => 'Vinculado',
    };
    return Card(
      child: ListTile(
        leading: Icon(
          movement.income ? Icons.south_west : Icons.north_east,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Text(movement.title),
        subtitle: Text(
          '${review.capture.bank.label} · ${money(movement.amount)}\n'
          '${_dateLabel(movement.date)} · $status',
        ),
        onTap: _showResolved || _updating
            ? null
            : () => _openEditor(review, confirm: true),
        trailing: _showResolved
            ? null
            : PopupMenuButton<_ReviewAction>(
                enabled: !_updating,
                tooltip: 'Opciones de revisión',
                onSelected: (action) => _handleReviewAction(review, action),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _ReviewAction.edit,
                    child: Text('Editar pendiente'),
                  ),
                  PopupMenuItem(
                    value: _ReviewAction.link,
                    child: Text('Vincular a un movimiento'),
                  ),
                  PopupMenuItem(
                    value: _ReviewAction.duplicate,
                    child: Text('Marcar duplicado'),
                  ),
                  PopupMenuItem(
                    value: _ReviewAction.ignore,
                    child: Text('Ignorar captura'),
                  ),
                ],
              ),
      ),
    );
  }

  String _dateLabel(DateTime date) => '${date.day}/${date.month}/${date.year}';

  Future<void> _openEditor(BankReview review, {required bool confirm}) async {
    final finance = context.read<FinanceProvider>();
    final inbox = context.read<BankInboxController>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MovementScreen(
          draft: review.reviewMovement,
          saveLabel: confirm ? 'Confirmar movimiento' : 'Guardar borrador',
          enableRulePreferences: confirm,
          onSave: (movement) async {
            if (confirm) {
              await inbox.confirm(review, movement);
              await finance.refreshMovementsAfterLocalWrite();
            } else {
              await inbox.saveDraft(review, movement);
            }
          },
        ),
      ),
    );
  }

  Future<void> _handleReviewAction(
    BankReview review,
    _ReviewAction action,
  ) async {
    if (_updating) return;
    if (action == _ReviewAction.edit) {
      await _openEditor(review, confirm: false);
      return;
    }
    final inbox = context.read<BankInboxController>();
    setState(() => _updating = true);
    try {
      if (action == _ReviewAction.link) {
        final selected = await _chooseMovement(review);
        if (selected != null && mounted) {
          await inbox.resolve(
            review,
            BankReviewStatus.linked,
            movementId: selected,
          );
        }
      } else {
        final duplicate = action == _ReviewAction.duplicate;
        final label = duplicate ? 'Marcar duplicado' : 'Ignorar captura';
        if (await _confirmResolution(label) && mounted) {
          await inbox.resolve(
            review,
            duplicate ? BankReviewStatus.duplicate : BankReviewStatus.ignored,
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo resolver la captura.')),
        );
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<bool> _confirmResolution(String label) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('$label?'),
          content: const Text('La captura pasará a la lista de revisados.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(label),
            ),
          ],
        ),
      ) ??
      false;

  Future<String?> _chooseMovement(BankReview review) {
    final movements = context.read<FinanceProvider>().movements;
    final candidates = <(String, String), List<Movement>>{};
    for (final movement in movements.where(review.matchesMovement)) {
      final label = (movement.title, _movementDetails(movement));
      (candidates[label] ??= []).add(movement);
    }
    return showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Vincular movimiento existente',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (candidates.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Sin coincidencias de fecha, tipo y valor.'),
              )
            else
              for (final entry in candidates.entries)
                ListTile(
                  title: Text(entry.key.$1),
                  subtitle: Text(
                    entry.value.length == 1
                        ? entry.key.$2
                        : 'Hay movimientos indistinguibles con estos datos.',
                  ),
                  enabled: entry.value.length == 1,
                  onTap: entry.value.length == 1
                      ? () => Navigator.pop(context, entry.value.single.id)
                      : null,
                ),
          ],
        ),
      ),
    );
  }

  String _movementDetails(Movement movement) => [
        movement.category,
        if (movement.reason.isNotEmpty) movement.reason,
        if (movement.description.isNotEmpty) movement.description,
      ].join(' · ');
}
