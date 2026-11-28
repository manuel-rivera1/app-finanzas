import 'package:intl/intl.dart';
String money(int value) => NumberFormat.currency(locale: 'es_CO', symbol: '\$', decimalDigits: 0).format(value);
