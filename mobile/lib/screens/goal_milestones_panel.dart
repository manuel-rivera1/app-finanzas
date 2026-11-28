import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/goal_milestone.dart';
import '../utils/money.dart';

class GoalMilestonesPanel extends StatefulWidget {
  const GoalMilestonesPanel({
    required this.items,
    required this.target,
    required this.saved,
    required this.onChanged,
    super.key,
  });

  final List<GoalMilestone> items;
  final int target;
  final int saved;
  final Future<void> Function(List<GoalMilestone>) onChanged;

  @override
  State<GoalMilestonesPanel> createState() => _GoalMilestonesPanelState();
}

class _GoalMilestonesPanelState extends State<GoalMilestonesPanel> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Card(
        child: Column(
          children: [
            ListTile(
              title: Text('Hitos de ahorro',
                  style: Theme.of(context).textTheme.titleMedium),
              subtitle: widget.items.isEmpty
                  ? const Text('Añade un objetivo intermedio.')
                  : null,
              trailing: IconButton(
                tooltip: 'Agregar hito',
                onPressed: _busy ||
                        widget.target < 1 ||
                        widget.items.length == GoalMilestone.limit
                    ? null
                    : () => _edit(),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            for (final item in widget.items)
              ListTile(
                leading: Icon(
                  widget.saved >= item.amount
                      ? Icons.check_circle_outline
                      : Icons.flag_outlined,
                ),
                title: Text(item.label),
                subtitle: Text(
                  '${money(item.amount)} · ${_progressLabel(item)}',
                ),
                trailing: PopupMenuButton<bool>(
                  tooltip: 'Acciones del hito',
                  enabled: !_busy,
                  onSelected: (remove) => remove ? _delete(item) : _edit(item),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: false, child: Text('Editar hito')),
                    PopupMenuItem(value: true, child: Text('Eliminar hito')),
                  ],
                ),
              ),
          ],
        ),
      );

  String _progressLabel(GoalMilestone milestone) {
    if (widget.saved >= milestone.amount) return 'Alcanzado';
    if (milestone.amount > widget.target) return 'Supera el objetivo actual';
    return 'Faltan ${money(milestone.amount - widget.saved)}';
  }

  Future<void> _edit([GoalMilestone? existing]) async {
    final label = TextEditingController(text: existing?.label);
    final amount = TextEditingController(text: existing?.amount.toString());
    final form = GlobalKey<FormState>();
    final replacement = await showDialog<GoalMilestone>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'Agregar hito' : 'Editar hito'),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: label,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Escribe un nombre'
                      : null,
                ),
                TextFormField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration:
                      const InputDecoration(labelText: 'Ahorro objetivo (COP)'),
                  validator: (value) {
                    final parsed = int.tryParse(value ?? '');
                    if (parsed == null ||
                        parsed < 1 ||
                        parsed > widget.target) {
                      return 'Ingresa un valor hasta ${money(widget.target)}';
                    }
                    if (widget.items.any(
                      (item) =>
                          item.amount == parsed &&
                          item.amount != existing?.amount,
                    )) {
                      return 'Ya existe un hito con ese valor';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(
                  context,
                  GoalMilestone(
                    label: label.text.trim(),
                    amount: int.parse(amount.text),
                  ),
                );
              }
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    label.dispose();
    amount.dispose();
    if (replacement == null || !mounted) return;
    await _save([
      ...widget.items.where((item) => item.amount != existing?.amount),
      replacement,
    ]);
  }

  Future<void> _delete(GoalMilestone milestone) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar hito?'),
        content: Text(milestone.label),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _save(
        widget.items.where((item) => item.amount != milestone.amount).toList());
  }

  Future<void> _save(List<GoalMilestone> items) async {
    setState(() => _busy = true);
    try {
      await widget.onChanged(items);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se actualizaron los hitos: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
