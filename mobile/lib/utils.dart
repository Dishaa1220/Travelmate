String feeText(num? fee) {
  if (fee == null) return 'N/A';
  if (fee == 0) return 'Free';
  return '₹${fee.toInt()}';
}

String ratingText(num? r) => r == null ? 'N/A' : r.toStringAsFixed(1);

String isoDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];

String prettyDate(String? iso) {
  if (iso == null) return '';
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

String dateRange(String? start, String? end) {
  if (start == null && end == null) return 'Dates not set';
  if (start != null && end != null) {
    return '${prettyDate(start)} – ${prettyDate(end)}';
  }
  return prettyDate(start ?? end);
}