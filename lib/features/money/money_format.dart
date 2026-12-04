import 'package:intl/intl.dart';

final _inr = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Whole rupees with Indian grouping: "₹2,08,345", "-₹1,200".
String inr(num v) => _inr.format(v.round());
