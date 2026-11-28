import 'movement.dart';

enum BankInstitution {
  nequi('Nequi'),
  bancolombia('Bancolombia'),
  nu('Nu');

  const BankInstitution(this.label);
  final String label;

  static BankInstitution? fromName(Object? value) =>
      values.where((bank) => bank.name == value).firstOrNull;
}

enum BankReviewStatus { pending, confirmed, ignored, duplicate, linked }

class BankCapture {
  const BankCapture._({
    required this.id,
    required this.bank,
    required this.amount,
    required this.income,
    required this.capturedAt,
  });

  final String id;
  final BankInstitution bank;
  final int amount;
  final bool income;
  final DateTime capturedAt;

  static final _idPattern = RegExp(r'^[a-f0-9]{64}$');
  static final _earliest = DateTime.utc(2000).millisecondsSinceEpoch;
  static final _latest = DateTime.utc(2101).millisecondsSinceEpoch;

  static BankCapture? fromMap(Object? payload) {
    if (payload is! Map) return null;
    final id = payload['captureId'];
    final bank = BankInstitution.fromName(payload['bank']);
    final amount = payload['amount'];
    final type = payload['type'];
    final date = payload['dateMs'];
    if (id is! String ||
        !_idPattern.hasMatch(id) ||
        bank == null ||
        amount is! int ||
        amount <= 0 ||
        amount > 1000000000000 ||
        (type != 'income' && type != 'expense') ||
        date is! int ||
        date < _earliest ||
        date >= _latest) {
      return null;
    }
    return BankCapture._(
      id: id,
      bank: bank,
      amount: amount,
      income: type == 'income',
      capturedAt: DateTime.fromMillisecondsSinceEpoch(date, isUtc: true),
    );
  }

  Map<String, Object?> toMap() => {
        'captureId': id,
        'bank': bank.name,
        'amount': amount,
        'type': income ? 'income' : 'expense',
        'dateMs': capturedAt.millisecondsSinceEpoch,
      };
}

class BankReview {
  const BankReview({
    required this.capture,
    this.status = BankReviewStatus.pending,
    this.draft,
    this.movementId,
  });

  final BankCapture capture;
  final BankReviewStatus status;
  final Movement? draft;
  final String? movementId;

  Movement get reviewMovement =>
      draft ??
      Movement(
        title:
            '${capture.income ? 'Ingreso' : 'Gasto'} · ${capture.bank.label}',
        category: '',
        amount: capture.amount,
        income: capture.income,
        date: capture.capturedAt.toLocal(),
      );

  factory BankReview.fromMap(Map<String, Object?> map) {
    final capture = BankCapture.fromMap(map['capture']);
    if (capture == null) {
      throw const FormatException('Captura bancaria inválida.');
    }
    final draft = map['draft'];
    return BankReview(
      capture: capture,
      status: BankReviewStatus.values.byName(map['status'] as String),
      draft:
          draft is Map ? Movement.fromMap(draft.cast<String, Object?>()) : null,
      movementId: map['movementId'] as String?,
    );
  }

  Map<String, Object?> toMap() => {
        'capture': capture.toMap(),
        'status': status.name,
        'draft': draft?.toMap(),
        'movementId': movementId,
      };

  bool matchesMovement(Movement movement) {
    final candidate = reviewMovement;
    final date = candidate.date;
    return movement.id != null &&
        movement.income == candidate.income &&
        movement.amount == candidate.amount &&
        movement.date.year == date.year &&
        movement.date.month == date.month &&
        movement.date.day == date.day;
  }
}
