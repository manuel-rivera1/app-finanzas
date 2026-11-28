int goalBalanceAfterEntry({
  required int savedAmount,
  required String operation,
  required int amount,
}) {
  if (savedAmount < 0 || amount <= 0) {
    throw ArgumentError('El saldo y el valor deben ser positivos.');
  }
  if (operation == 'contribution') return savedAmount + amount;
  if (operation == 'withdrawal') {
    if (amount > savedAmount) {
      throw StateError('El saldo disponible en la meta es insuficiente.');
    }
    return savedAmount - amount;
  }
  throw ArgumentError('Tipo de operación de meta inválido.');
}
