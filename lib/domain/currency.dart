/// The workspace currency: an ISO 4217 code on `tenants/{id}.currency`.
/// Rates and amounts are stored as plain cents; the code is only a label,
/// so changing it never touches a number.
library;

import 'package:bearabletimesheet/domain/money.dart';

/// One pickable currency.
typedef Currency = ({String code, String symbol, String name});

/// The usual suspects first, then the rest alphabetically by code.
const kCurrencies = <Currency>[
  (code: 'USD', symbol: r'$', name: 'US dollar'),
  (code: 'GBP', symbol: '£', name: 'Pound sterling'),
  (code: 'EUR', symbol: '€', name: 'Euro'),
  (code: 'PHP', symbol: '₱', name: 'Philippine peso'),
  (code: 'AUD', symbol: r'A$', name: 'Australian dollar'),
  (code: 'CAD', symbol: r'C$', name: 'Canadian dollar'),
  (code: 'SGD', symbol: r'S$', name: 'Singapore dollar'),
  (code: 'JPY', symbol: '¥', name: 'Japanese yen'),
  (code: 'INR', symbol: '₹', name: 'Indian rupee'),
  (code: 'AED', symbol: 'AED', name: 'UAE dirham'),
  (code: 'BRL', symbol: r'R$', name: 'Brazilian real'),
  (code: 'CHF', symbol: 'CHF', name: 'Swiss franc'),
  (code: 'CNY', symbol: 'CN¥', name: 'Chinese yuan'),
  (code: 'CZK', symbol: 'Kč', name: 'Czech koruna'),
  (code: 'DKK', symbol: 'kr', name: 'Danish krone'),
  (code: 'HKD', symbol: r'HK$', name: 'Hong Kong dollar'),
  (code: 'HUF', symbol: 'Ft', name: 'Hungarian forint'),
  (code: 'IDR', symbol: 'Rp', name: 'Indonesian rupiah'),
  (code: 'ILS', symbol: '₪', name: 'Israeli shekel'),
  (code: 'KRW', symbol: '₩', name: 'South Korean won'),
  (code: 'MXN', symbol: r'MX$', name: 'Mexican peso'),
  (code: 'MYR', symbol: 'RM', name: 'Malaysian ringgit'),
  (code: 'NGN', symbol: '₦', name: 'Nigerian naira'),
  (code: 'NOK', symbol: 'kr', name: 'Norwegian krone'),
  (code: 'NZD', symbol: r'NZ$', name: 'New Zealand dollar'),
  (code: 'PKR', symbol: '₨', name: 'Pakistani rupee'),
  (code: 'PLN', symbol: 'zł', name: 'Polish złoty'),
  (code: 'SAR', symbol: 'SAR', name: 'Saudi riyal'),
  (code: 'SEK', symbol: 'kr', name: 'Swedish krona'),
  (code: 'THB', symbol: '฿', name: 'Thai baht'),
  (code: 'TRY', symbol: '₺', name: 'Turkish lira'),
  (code: 'TWD', symbol: r'NT$', name: 'New Taiwan dollar'),
  (code: 'UAH', symbol: '₴', name: 'Ukrainian hryvnia'),
  (code: 'VND', symbol: '₫', name: 'Vietnamese dong'),
  (code: 'ZAR', symbol: 'R', name: 'South African rand'),
];

final _codeShape = RegExp(r'^[A-Z]{3}$');

/// True for a three-letter uppercase code, the shape the rules accept.
bool isCurrencyCode(Object? code) =>
    code is String && _codeShape.hasMatch(code);

Currency? currencyFor(String? code) {
  if (code == null) return null;
  for (final c in kCurrencies) {
    if (c.code == code) return c;
  }
  return null;
}

/// Symbol for [code]: '$' for USD. Null when no currency is set; an
/// unlisted but well-formed code stands in for its own symbol.
String? currencySymbol(String? code) {
  if (!isCurrencyCode(code)) return null;
  return currencyFor(code)?.symbol ?? code;
}

/// Picker label: 'USD $ · US dollar'. Letters-only symbols skip the echo.
String currencyLabel(Currency c) => c.symbol == c.code
    ? '${c.code} · ${c.name}'
    : '${c.code} ${c.symbol} · ${c.name}';

/// Letter symbols (CHF, kr, Rp) want a space before the number.
bool _spaced(String symbol) =>
    RegExp(r'[A-Za-z]$', unicode: true).hasMatch(symbol);

/// Cents with the symbol: $1,234.50, -£5.00, CHF 12.00. No symbol, no
/// change: 1,234.50.
String formatMoneyIn(int cents, String? symbol) {
  final plain = formatMoney(cents.abs());
  if (symbol == null || symbol.isEmpty) return formatMoney(cents);
  final sign = cents < 0 ? '-' : '';
  return _spaced(symbol) ? '$sign$symbol $plain' : '$sign$symbol$plain';
}

/// A rate as typed in the field (95, 95.50), with the symbol.
String formatRateIn(int cents, String? symbol) {
  final plain = rateFieldText(cents);
  if (symbol == null || symbol.isEmpty) return plain;
  return _spaced(symbol) ? '$symbol $plain' : '$symbol$plain';
}

/// CSV header suffix: billing_amount becomes billing_amount_usd. Numbers
/// in the column stay plain.
String csvMoneyHeader(String base, String? code) =>
    isCurrencyCode(code) ? '${base}_${code!.toLowerCase()}' : base;
