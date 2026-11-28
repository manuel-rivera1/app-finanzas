class GoalProjection {
  GoalProjection({
    required this.targetAmount,
    required this.savedAmount,
    required DateTime today,
    required DateTime targetDate,
  })  : today = DateTime(today.year, today.month, today.day),
        targetDate =
            DateTime(targetDate.year, targetDate.month, targetDate.day);

  final int targetAmount;
  final int savedAmount;
  final DateTime today;
  final DateTime targetDate;

  int get remaining => (targetAmount - savedAmount).clamp(0, targetAmount);

  double get progress =>
      targetAmount <= 0 ? 0 : (savedAmount / targetAmount).clamp(0, 1);

  int get daysRemaining => targetDate.difference(today).inDays;

  bool get deadlinePassed => remaining > 0 && daysRemaining <= 0;

  int? get dailyContribution => _requiredPerPeriod(daysRemaining);

  int? get weeklyContribution =>
      _requiredPerPeriod(_periodCount(daysRemaining, 7));

  int? get fortnightlyContribution =>
      _requiredPerPeriod(_periodCount(daysRemaining, 14));

  int? get monthlyContribution => _requiredPerPeriod(_monthsUntilTarget());

  DateTime? estimatedCompletionDate(int monthlyContributionAmount) {
    if (remaining == 0) return today;
    if (monthlyContributionAmount <= 0) return null;
    final months = (remaining + monthlyContributionAmount - 1) ~/
        monthlyContributionAmount;
    if (months > 1200) return null;
    return _addMonthsClamped(today, months);
  }

  int? _requiredPerPeriod(int periods) {
    if (remaining == 0) return 0;
    if (periods <= 0) return null;
    return (remaining + periods - 1) ~/ periods;
  }

  int _monthsUntilTarget() {
    if (daysRemaining <= 0) return 0;
    var months =
        (targetDate.year - today.year) * 12 + targetDate.month - today.month;
    if (_addMonthsClamped(today, months).isBefore(targetDate)) months++;
    return months.clamp(1, 1200);
  }

  static int _periodCount(int days, int periodLength) =>
      days <= 0 ? 0 : (days + periodLength - 1) ~/ periodLength;

  static DateTime _addMonthsClamped(DateTime date, int months) {
    final firstOfTarget = DateTime(date.year, date.month + months, 1);
    final lastDay =
        DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
    return DateTime(
      firstOfTarget.year,
      firstOfTarget.month,
      date.day.clamp(1, lastDay).toInt(),
    );
  }
}
