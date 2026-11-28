import 'package:financontrol/models/transfer.dart';
import 'package:financontrol/utils/transfer_balance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final transfer = Transfer(
    id: 'local-transfer',
    sourceAccountId: 'nequi',
    destinationAccountId: 'bancolombia',
    amount: 100000,
    fee: 1000,
    date: DateTime(2026, 11, 28),
  );

  test('changes two balances by principal while charging fee to source', () {
    expect(TransferBalance.accountDelta(transfer, 'nequi'), -101000);
    expect(TransferBalance.accountDelta(transfer, 'bancolombia'), 100000);
    expect(
      TransferBalance.accountDelta(transfer, 'nequi') +
          TransferBalance.accountDelta(transfer, 'bancolombia'),
      -1000,
    );
    expect(TransferBalance.netWorthDelta(transfer), -1000);
  });

  test('does not count the transfer principal as income or expense', () {
    final feeFree = Transfer(
      sourceAccountId: 'a',
      destinationAccountId: 'b',
      amount: 100000,
      date: DateTime(2026, 11, 28),
    );

    expect(TransferBalance.accountDelta(feeFree, 'a'), -100000);
    expect(TransferBalance.accountDelta(feeFree, 'b'), 100000);
    expect(TransferBalance.netWorthDelta(feeFree), 0);
  });

  test('reversed and unrelated transfers do not change balances', () {
    final reversed = Transfer(
      sourceAccountId: transfer.sourceAccountId,
      destinationAccountId: transfer.destinationAccountId,
      amount: transfer.amount,
      fee: transfer.fee,
      date: transfer.date,
      reversedAt: DateTime(2026, 11, 29),
    );

    expect(TransferBalance.accountDelta(reversed, 'nequi'), 0);
    expect(TransferBalance.accountDelta(transfer, 'cash'), 0);
    expect(TransferBalance.netWorthDelta(reversed), 0);
  });

  test('transfer serialization preserves amounts and reversal state', () {
    final restored = Transfer.fromMap({
      ...transfer.toMap(),
      'reversedAt': '2026-11-29T10:00:00.000Z',
    });

    expect(restored.amount, transfer.amount);
    expect(restored.fee, transfer.fee);
    expect(restored.sourceAccountId, transfer.sourceAccountId);
    expect(restored.destinationAccountId, transfer.destinationAccountId);
    expect(restored.isActive, isFalse);
  });
}
