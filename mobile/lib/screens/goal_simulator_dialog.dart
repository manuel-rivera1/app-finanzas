import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/goal_projection.dart';
import '../utils/money.dart';

class GoalSimulatorDialog extends StatefulWidget {
  const GoalSimulatorDialog({
    required this.targetAmount,
    required this.savedAmount,
    required this.estimatedMonthlyNet,
    this.targetDate,
    super.key,
  });

  final int targetAmount;
  final int savedAmount;
  final int estimatedMonthlyNet;
  final DateTime? targetDate;

  @override
  State<GoalSimulatorDialog> createState() => _GoalSimulatorDialogState();
}

class _GoalSimulatorDialogState extends State<GoalSimulatorDialog> {
  late DateTime _targetDate;
  late final TextEditingController _monthlyContribution;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _targetDate = widget.targetDate ??
        DateTime(now.year, now.month + 3, now.day.clamp(1, 28).toInt());
    _monthlyContribution = TextEditingController(
      text: widget.estimatedMonthlyNet > 0
          ? widget.estimatedMonthlyNet.toString()
          : '',
    );
  }

  @override
  void dispose() {
    _monthlyContribution.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final projection = GoalProjection(
      targetAmount: widget.targetAmount,
      savedAmount: widget.savedAmount,
      today: DateTime.now(),
      targetDate: _targetDate,
    );
    final contribution = int.tryParse(_monthlyContribution.text) ?? 0;
    final completionDate = projection.estimatedCompletionDate(contribution);
    final exceedsObservedNet = widget.estimatedMonthlyNet > 0 &&
        contribution > widget.estimatedMonthlyNet;

    return AlertDialog(
      title: const Text('Simulador de ahorro'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Meta: ${money(widget.targetAmount)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text('Ahorrado: ${money(widget.savedAmount)}'),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: projection.progress),
              const SizedBox(height: 4),
              Text(
                projection.remaining == 0
                    ? 'Meta completada'
                    : 'Faltan ${money(projection.remaining)} '
                        '(${(projection.progress * 100).round()}% completado)',
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fecha límite'),
                subtitle: Text(_formatDate(_targetDate)),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: _selectTargetDate,
              ),
              TextField(
                controller: _monthlyContribution,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Aporte mensual para simular (COP)',
                  helperText: 'Este valor no se guarda ni crea movimientos.',
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (projection.deadlinePassed)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'La fecha límite ya pasó. Elige una fecha futura para '
                    'calcular los aportes requeridos.',
                  ),
                )
              else if (projection.remaining > 0) ...[
                const SizedBox(height: 16),
                Text(
                  'Aporte aproximado para llegar a tiempo',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                _contributionLine('Diario', projection.dailyContribution),
                _contributionLine('Semanal', projection.weeklyContribution),
                _contributionLine(
                  'Quincenal',
                  projection.fortnightlyContribution,
                ),
                _contributionLine('Mensual', projection.monthlyContribution),
              ],
              const SizedBox(height: 12),
              if (completionDate != null)
                Text(
                  'Con ese aporte mensual, la fecha estimada sería '
                  '${_formatDate(completionDate)}.',
                )
              else if (contribution > 0 && projection.remaining > 0)
                const Text(
                  'Con ese aporte, la meta tardaría más de 100 años. '
                  'Aumenta el aporte o revisa el objetivo.',
                )
              else
                const Text(
                  'Ingresa un aporte mensual positivo para estimar la fecha '
                  'de cumplimiento.',
                ),
              if (widget.estimatedMonthlyNet != 0) ...[
                const SizedBox(height: 12),
                Text(
                  'Flujo neto promedio registrado en los últimos tres meses '
                  'completos: ${money(widget.estimatedMonthlyNet)} al mes.',
                ),
                if (exceedsObservedNet)
                  Text(
                    'El aporte supera ese promedio registrado; verifica que '
                    'sea viable con tus gastos no registrados.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              Text(
                'Proyección simple: no incluye intereses, rendimientos ni '
                'movimientos que no hayas registrado. Simular no reserva '
                'dinero ni modifica tu saldo.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }

  Widget _contributionLine(String label, int? amount) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(amount == null ? '—' : money(amount)),
          ],
        ),
      );

  Future<void> _selectTargetDate() async {
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _targetDate.isBefore(today) ? today : _targetDate,
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: DateTime(2100),
    );
    if (selected != null && mounted) {
      setState(() => _targetDate = selected);
    }
  }

  String _formatDate(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
