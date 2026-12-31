/// BCB interest rates: Olinda `taxaJuros` v2 (`bcbRates.R1` to `R11`).
///
/// Rates are historical weighted-average effective rates per institution,
/// not a credit offer to a customer. Network host: `olinda.bcb.gov.br`.
///
/// Import with a prefix:
/// `import 'package:brasil_interface_apis/bcb_rates.dart' as bcb_rates;`
library;

import 'dart:convert';

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/iso_date.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// Query parameters for [listHomeLoanRates] (`bcbRates.R1` to `R3`).
final class HomeLoanRatesQuery {
  /// Creates a query.
  const new({required this.yearMonth, this.modality, this.page});

  /// Reference month in `YYYY-MM` format (`01` to `12`).
  final String yearMonth;

  /// Optional exact credit modality filter.
  final String? modality;

  /// Optional 1-based page number (`1` to `10000000`, default `1`).
  final int? page;
}

/// One monthly home-loan average rate row (`tipoModalidade = 'M'`).
final class HomeLoanRate {
  /// Creates a row.
  const new({
    required this.yearMonth,
    required this.monthLabel,
    required this.modality,
    required this.position,
    required this.institution,
    required this.cnpj8,
    required this.ratePerMonth,
    required this.ratePerYear,
  });

  /// Reference month in `YYYY-MM` format.
  final String yearMonth;

  /// Month label (e.g. `Out-2026`).
  final String monthLabel;

  /// Credit modality name.
  final String modality;

  /// Ranking position within the modality.
  final int position;

  /// Financial institution name.
  final String institution;

  /// 8-digit institution CNPJ root.
  final String cnpj8;

  /// Monthly interest rate as exact plain decimal text.
  final String ratePerMonth;

  /// Annual interest rate as exact plain decimal text.
  final String ratePerYear;
}

/// One page of up to 100 monthly home-loan interest rates (`bcbRates.R5`).
final class HomeLoanRatePage {
  /// Creates a page.
  const new({required this.items, required this.hasMore});

  /// Rows returned for this page (at most 100).
  final List<HomeLoanRate> items;

  /// Whether more rows exist (`$top=101` returned more than 100 rows).
  final bool hasMore;
}

/// Query parameters for [listDailyRates] (`bcbRates.R2`, `R3`, `R9`).
final class DailyRatesQuery {
  /// Creates a query.
  const new({required this.startDate, this.segment, this.modality, this.page});

  /// Period start date in ISO format `YYYY-MM-DD`.
  final String startDate;

  /// Optional exact segment filter (uppercase live values).
  final String? segment;

  /// Optional exact credit modality filter.
  final String? modality;

  /// Optional 1-based page number (`1` to `10000000`, default `1`).
  final int? page;
}

/// One daily average interest rate row (`tipoModalidade = 'D'`).
final class DailyRate {
  /// Creates a row.
  const new({
    required this.startDate,
    required this.endDate,
    required this.segment,
    required this.modality,
    required this.position,
    required this.institution,
    required this.cnpj8,
    required this.ratePerMonth,
    required this.ratePerYear,
  });

  /// Period start date (`YYYY-MM-DD`).
  final String startDate;

  /// Period end date (`YYYY-MM-DD`).
  final String endDate;

  /// Segment (`PESSOA FÍSICA` or `PESSOA JURÍDICA`).
  final String segment;

  /// Credit modality name.
  final String modality;

  /// Ranking position within segment and modality.
  final int position;

  /// Financial institution name.
  final String institution;

  /// 8-digit institution CNPJ root.
  final String cnpj8;

  /// Monthly interest rate as exact plain decimal text.
  final String ratePerMonth;

  /// Annual interest rate as exact plain decimal text.
  final String ratePerYear;
}

/// One page of up to 100 daily interest rates (`bcbRates.R10`).
final class DailyRatePage {
  /// Creates a page.
  const new({required this.items, required this.hasMore});

  /// Rows returned for this page (at most 100).
  final List<DailyRate> items;

  /// Whether more rows exist (`$top=101` returned more than 100 rows).
  final bool hasMore;
}

/// One available daily period from `ConsultaDatas` (`bcbRates.R11`).
final class DailyPeriod {
  /// Creates a period.
  const new({required this.startDate, required this.endDate});

  /// Period start date (`YYYY-MM-DD`).
  final String startDate;

  /// Period end date (`YYYY-MM-DD`).
  final String endDate;
}

const String _fnHome = 'bcbRates.listHomeLoanRates';
const String _fnDaily = 'bcbRates.listDailyRates';
const String _fnPeriods = 'bcbRates.listDailyPeriods';
const String _baseUrl = 'https://olinda.bcb.gov.br';
const String _homePath =
    '/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes';
const String _dailyPath =
    '/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo';
const String _periodsPath =
    '/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas';
const int _pageSize = 100;
const int _maxPage = 10000000;
final RegExp _yearMonthRe = RegExp(r'^[0-9]{4}-(0[1-9]|1[0-2])$');
const String _unreserved =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

String _checkText(String fn, String field, String rule, String value) {
  final text = trim(underCap(fn, field, value, rule: rule));
  if (text.isEmpty) {
    throw badArgument(fn, field, rule, '$field is empty');
  }
  return text;
}

int _checkPage(String fn, int? raw) {
  final page = raw ?? 1;
  if (page < 1 || page > _maxPage) {
    throw badArgument(
      fn,
      'page',
      'bcbRates.R3',
      'page must be between 1 and $_maxPage',
    );
  }
  return page;
}

String _literalOf(String text) {
  final out = StringBuffer();
  for (final b in utf8.encode(text.replaceAll("'", "''"))) {
    final c = String.fromCharCode(b);
    if (b < 0x80 && _unreserved.contains(c)) {
      out.write(c);
    } else {
      out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

/// Lists one page of up to 100 monthly home-loan average rates.
Future<HomeLoanRatePage> listHomeLoanRates(
  HomeLoanRatesQuery query, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  final client = clientOf(
    _fnHome,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final yearMonth = _checkText(
    _fnHome,
    'yearMonth',
    'bcbRates.R1',
    query.yearMonth,
  );
  if (!_yearMonthRe.hasMatch(yearMonth)) {
    throw badArgument(
      _fnHome,
      'yearMonth',
      'bcbRates.R1',
      'yearMonth must match YYYY-MM',
    );
  }
  final modality = query.modality == null
      ? null
      : _checkText(_fnHome, 'modality', 'bcbRates.R2', query.modality!);
  final page = _checkPage(_fnHome, query.page);
  var filter = 'anoMes%20eq%20%27${_literalOf(yearMonth)}%27';
  if (modality != null) {
    filter += '%20and%20Modalidade%20eq%20%27${_literalOf(modality)}%27';
  }
  final path =
      '$_homePath?\$filter=$filter&\$top=${_pageSize + 1}'
      '&\$skip=${(page - 1) * _pageSize}&\$format=json';
  final body = await getJson(
    client,
    path,
    keepNumbers: true,
    notFoundRule: 'bcbRates.R6',
  );
  final rows = [
    for (final raw in Item(_fnHome, body, client.numberKey).array('value'))
      _homeLoanRateOf(raw, client.numberKey),
  ];
  final hasMore = rows.length > _pageSize;
  return HomeLoanRatePage(
    items: hasMore ? rows.sublist(0, _pageSize) : rows,
    hasMore: hasMore,
  );
}

HomeLoanRate _homeLoanRateOf(Object? raw, String numberKey) {
  final row = Item(_fnHome, raw, numberKey);
  return HomeLoanRate(
    yearMonth: row.text('anoMes'),
    monthLabel: row.text('Mes'),
    modality: row.text('Modalidade'),
    position: row.whole('Posicao'),
    institution: row.text('InstituicaoFinanceira'),
    cnpj8: row.text('cnpj8'),
    ratePerMonth: row.decimal('TaxaJurosAoMes'),
    ratePerYear: row.decimal('TaxaJurosAoAno'),
  );
}

/// Lists one page of up to 100 daily average interest rates.
Future<DailyRatePage> listDailyRates(
  DailyRatesQuery query, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  final client = clientOf(
    _fnDaily,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final startDate = _checkText(
    _fnDaily,
    'startDate',
    'bcbRates.R9',
    query.startDate,
  );
  if (parseDay(startDate) == null) {
    throw badArgument(
      _fnDaily,
      'startDate',
      'bcbRates.R9',
      'startDate must be a real YYYY-MM-DD',
    );
  }
  final segment = query.segment == null
      ? null
      : _checkText(_fnDaily, 'segment', 'bcbRates.R9', query.segment!);
  final modality = query.modality == null
      ? null
      : _checkText(_fnDaily, 'modality', 'bcbRates.R2', query.modality!);
  final page = _checkPage(_fnDaily, query.page);
  var filter = 'InicioPeriodo%20eq%20%27${_literalOf(startDate)}%27';
  if (segment != null) {
    filter += '%20and%20Segmento%20eq%20%27${_literalOf(segment)}%27';
  }
  if (modality != null) {
    filter += '%20and%20Modalidade%20eq%20%27${_literalOf(modality)}%27';
  }
  final path =
      '$_dailyPath?\$filter=$filter&\$top=${_pageSize + 1}'
      '&\$skip=${(page - 1) * _pageSize}&\$format=json';
  final body = await getJson(
    client,
    path,
    keepNumbers: true,
    notFoundRule: 'bcbRates.R6',
  );
  final rows = [
    for (final raw in Item(_fnDaily, body, client.numberKey).array('value'))
      _dailyRateOf(raw, client.numberKey),
  ];
  final hasMore = rows.length > _pageSize;
  return DailyRatePage(
    items: hasMore ? rows.sublist(0, _pageSize) : rows,
    hasMore: hasMore,
  );
}

DailyRate _dailyRateOf(Object? raw, String numberKey) {
  final row = Item(_fnDaily, raw, numberKey);
  return DailyRate(
    startDate: row.text('InicioPeriodo'),
    endDate: row.text('FimPeriodo'),
    segment: row.text('Segmento'),
    modality: row.text('Modalidade'),
    position: row.whole('Posicao'),
    institution: row.text('InstituicaoFinanceira'),
    cnpj8: row.text('cnpj8'),
    ratePerMonth: row.decimal('TaxaJurosAoMes'),
    ratePerYear: row.decimal('TaxaJurosAoAno'),
  );
}

/// Lists available daily periods from `ConsultaDatas` (newest first).
Future<List<DailyPeriod>> listDailyPeriods({
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  final client = clientOf(
    _fnPeriods,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final body = await getJson(
    client,
    '$_periodsPath'
    r'?$filter=tipoModalidade%20eq%20%27D%27'
    r'&$orderby=inicioPeriodo%20desc&$format=json',
    keepNumbers: true,
    notFoundRule: 'bcbRates.R6',
  );
  return [
    for (final raw in Item(_fnPeriods, body, client.numberKey).array('value'))
      DailyPeriod(
        startDate: Item(
          _fnPeriods,
          raw,
          client.numberKey,
        ).text('inicioPeriodo'),
        endDate: Item(_fnPeriods, raw, client.numberKey).text('fimPeriodo'),
      ),
  ];
}
