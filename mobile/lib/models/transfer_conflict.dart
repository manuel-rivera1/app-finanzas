import 'transfer.dart';

class TransferConflict {
  const TransferConflict({
    required this.localId,
    required this.local,
    required this.remote,
    required this.createdAt,
  });

  final String localId;
  final Transfer local;
  final Transfer remote;
  final DateTime createdAt;
}
