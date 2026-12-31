const minus = '−';

/// Groups digits: 1234567.8 -> 1,234,568 (or with [decimals]).
String formatNumber(num value, {int decimals = 0}) {
  final fixed = value.abs().toStringAsFixed(decimals);
  final dot = fixed.indexOf('.');
  final whole = dot < 0 ? fixed : fixed.substring(0, dot);
  final fraction = dot < 0 ? '' : fixed.substring(dot);
  final grouped = whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${value < 0 ? minus : ''}$grouped$fraction';
}

String formatMoney(num value, {String currency = 'USD', bool cents = false}) {
  final prefix = currency == 'USD' ? r'$' : '$currency ';
  return '${value < 0 ? minus : ''}$prefix${formatNumber(value.abs(), decimals: cents ? 2 : 0)}';
}

/// Short form for tiles and charts: $2.84M, $612K, $4.2K.
String formatCompactMoney(num value, {String currency = 'USD'}) {
  final prefix = currency == 'USD' ? r'$' : '$currency ';
  final amount = value.abs();
  final text = amount >= 1e6
      ? '${(amount / 1e6).toStringAsFixed(2)}M'
      : amount >= 1e4
          ? '${(amount / 1e3).round()}K'
          : amount >= 1e3
              ? '${(amount / 1e3).toStringAsFixed(1)}K'
              : amount.toStringAsFixed(0);
  return '${value < 0 ? minus : ''}$prefix$text';
}

String formatPercentChange(num value) => '${value >= 0 ? '+' : minus}${value.abs().toStringAsFixed(1)}%';

String formatSigned(num value) => '${value > 0 ? '+' : minus}${formatNumber(value.abs())}';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatShortDate(DateTime date) => '${_weekdays[date.weekday - 1]}, ${_months[date.month - 1]} ${date.day}';
