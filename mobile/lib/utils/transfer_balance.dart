import '../models/transfer.dart';

class TransferBalance {
  const TransferBalance._();

  static int accountDelta(Transfer transfer, String accountId) {
    if (!transfer.isActive ||
        transfer.sourceAccountId == transfer.destinationAccountId) {
      return 0;
    }
    if (transfer.sourceAccountId == accountId) {
      return -(transfer.amount + transfer.fee);
    }
    if (transfer.destinationAccountId == accountId) return transfer.amount;
    return 0;
  }

  static int netWorthDelta(Transfer transfer) =>
      transfer.isActive ? -transfer.fee : 0;
}
