void validateGoalReservation({
  required int amount,
  required int calculatedAccountBalance,
  required int reservedForOtherGoals,
  required int goalRemaining,
  required int reservedFromOtherAccounts,
}) {
  if (amount <= 0 || amount > 1000000000000) {
    throw ArgumentError('Valor de reserva inválido.');
  }
  if (amount > calculatedAccountBalance - reservedForOtherGoals) {
    throw StateError(
      'El saldo disponible de la cuenta no alcanza después de otras reservas.',
    );
  }
  if (amount + reservedFromOtherAccounts > goalRemaining) {
    throw StateError('La reserva supera el valor pendiente de la meta.');
  }
}
