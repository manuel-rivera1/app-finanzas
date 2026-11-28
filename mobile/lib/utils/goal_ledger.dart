int goalBalanceAfterEntry({
  required int savedAmount,
  required String operation,
  required int amount,
}) {
  return goalBalanceAfterDelta(
    savedAmount: savedAmount,
    delta: goalEntryDelta(operation: operation, amount: amount),
  );
}

int goalEntryDelta({required String operation, required int amount}) {
  if (amount <= 0) throw ArgumentError('El valor debe ser positivo.');
  if (operation == 'contribution') return amount;
  if (operation == 'withdrawal') return -amount;
  throw ArgumentError('Tipo de operación de meta inválido.');
}

int goalBalanceAfterDelta({required int savedAmount, required int delta}) {
  if (savedAmount < 0) {
    throw ArgumentError('El saldo no puede ser negativo.');
  }
  final updated = savedAmount + delta;
  if (updated < 0) {
    throw StateError('El saldo disponible en la meta es insuficiente.');
  }
  return updated;
}
