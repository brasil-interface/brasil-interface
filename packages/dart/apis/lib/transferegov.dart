/// TransfereGov special transfer action plans without bank data
/// (transferegov.R1 to R8). Network: the default host is
/// `api.transferegov.gestao.gov.br`.
///
/// Import with a prefix:
/// `import 'package:brasil_interface_apis/transferegov.dart' as transferegov;`
library;

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// Filter and paging options for [listActionPlans] (DEC-666).
final class ActionPlanQuery {
  /// Creates a query.
  const new({this.year, this.beneficiaryCnpj, this.page});

  /// Optional action plan year (2020..9999).
  final int? year;

  /// Optional beneficiary CNPJ (numeric or alphanumeric shape, DEC-668).
  final String? beneficiaryCnpj;

  /// Optional 1-based page number (1..1000000, default 1).
  final int? page;
}

/// One special transfer action plan without bank, branch or account fields
/// (DEC-665).
final class ActionPlan {
  /// Creates an action plan.
  const new({
    required this.id,
    required this.code,
    required this.year,
    required this.modality,
    required this.status,
    required this.beneficiaryCnpj,
    required this.beneficiaryName,
    required this.beneficiaryUf,
    required this.parliamentarianName,
    required this.amendmentYear,
    required this.parliamentarianCode,
    required this.amendmentSequence,
    required this.amendmentNumber,
    required this.amendmentFormattedCode,
    required this.policyAreas,
    required this.budgetDescription,
    required this.impedimentReason,
    required this.currentExpenseAmount,
    required this.investmentAmount,
    required this.programId,
  });

  /// Unique identifier of the action plan.
  final int id;

  /// Formatted code of the action plan.
  final String code;

  /// Creation year of the action plan.
  final int year;

  /// Transfer modality.
  final String modality;

  /// Current status.
  final String status;

  /// Beneficiary CNPJ (unmasked).
  final String beneficiaryCnpj;

  /// Beneficiary name.
  final String beneficiaryName;

  /// Beneficiary state code (UF).
  final String beneficiaryUf;

  /// Parliamentarian name.
  final String parliamentarianName;

  /// Amendment year text.
  final String amendmentYear;

  /// Parliamentarian code.
  final String parliamentarianCode;

  /// Amendment sequence number.
  final int amendmentSequence;

  /// Amendment number.
  final String amendmentNumber;

  /// Formatted amendment code.
  final String amendmentFormattedCode;

  /// Public policy areas description, or null.
  final String? policyAreas;

  /// Budget description, or null.
  final String? budgetDescription;

  /// Impediment reason, or null.
  final String? impedimentReason;

  /// Current expense amount as decimal string.
  final String currentExpenseAmount;

  /// Investment amount as decimal string.
  final String investmentAmount;

  /// Program identifier.
  final int programId;
}

/// One page of action plans with lookahead [hasMore] (DEC-667).
final class ActionPlanPage {
  /// Creates a page.
  const new({required this.items, required this.hasMore});

  /// Returned items (at most 100).
  final List<ActionPlan> items;

  /// True when upstream returned more than 100 rows.
  final bool hasMore;
}

const String _baseUrl = 'https://api.transferegov.gestao.gov.br';
const String _path = '/transferenciasespeciais/plano_acao_especial';
const int _pageSize = 100;
const int _yearMin = 2020;
const int _yearMax = 9999;
const int _pageMax = 1000000;
final RegExp _cnpjRe = RegExp(r'^[0-9A-Za-z]{12}[0-9]{2}$');
final RegExp _separatorsRe = RegExp(r'[./\- ]');
const String _select =
    'id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao,'
    'situacao_plano_acao,cnpj_beneficiario_plano_acao,'
    'nome_beneficiario_plano_acao,uf_beneficiario_plano_acao,'
    'nome_parlamentar_emenda_plano_acao,ano_emenda_parlamentar_plano_acao,'
    'codigo_parlamentar_emenda_plano_acao,'
    'sequencial_emenda_parlamentar_plano_acao,'
    'numero_emenda_parlamentar_plano_acao,'
    'codigo_emenda_parlamentar_formatado_plano_acao,'
    'codigo_descricao_areas_politicas_publicas_plano_acao,'
    'descricao_programacao_orcamentaria_plano_acao,'
    'motivo_impedimento_plano_acao,valor_custeio_plano_acao,'
    'valor_investimento_plano_acao,id_programa';

int _checkRange(String fn, String field, int value, int min, int max) {
  if (value < min || value > max) {
    throw badArgument(
      fn,
      field,
      'transferegov.R1',
      '$field must be between $min and $max',
    );
  }
  return value;
}

String _normalizeCnpj(String fn, String value) {
  if (!wellFormed(value)) {
    throw badArgument(
      fn,
      'beneficiaryCnpj',
      'transferegov.R1',
      'beneficiaryCnpj is not valid text',
    );
  }
  if (value.runes.length > 256) {
    throw badArgument(
      fn,
      'beneficiaryCnpj',
      'transferegov.R1',
      'beneficiaryCnpj is over 256 code points',
    );
  }
  final cleaned = trim(value).replaceAll(_separatorsRe, '');
  if (!_cnpjRe.hasMatch(cleaned)) {
    throw badArgument(
      fn,
      'beneficiaryCnpj',
      'transferegov.R1',
      'beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits',
    );
  }
  return cleaned.toUpperCase();
}

ActionPlan _rowOf(String fn, Object? raw, String numberKey) {
  final row = Item(fn, raw, numberKey);
  return ActionPlan(
    id: row.whole('id_plano_acao'),
    code: row.text('codigo_plano_acao'),
    year: row.whole('ano_plano_acao'),
    modality: row.text('modalidade_plano_acao'),
    status: row.text('situacao_plano_acao'),
    beneficiaryCnpj: row.text('cnpj_beneficiario_plano_acao'),
    beneficiaryName: row.text('nome_beneficiario_plano_acao'),
    beneficiaryUf: row.text('uf_beneficiario_plano_acao'),
    parliamentarianName: row.text('nome_parlamentar_emenda_plano_acao'),
    amendmentYear: row.text('ano_emenda_parlamentar_plano_acao'),
    parliamentarianCode: row.text('codigo_parlamentar_emenda_plano_acao'),
    amendmentSequence: row.whole('sequencial_emenda_parlamentar_plano_acao'),
    amendmentNumber: row.text('numero_emenda_parlamentar_plano_acao'),
    amendmentFormattedCode: row.text(
      'codigo_emenda_parlamentar_formatado_plano_acao',
    ),
    policyAreas: row.textOrNull(
      'codigo_descricao_areas_politicas_publicas_plano_acao',
    ),
    budgetDescription: row.textOrNull(
      'descricao_programacao_orcamentaria_plano_acao',
    ),
    impedimentReason: row.textOrNull('motivo_impedimento_plano_acao'),
    currentExpenseAmount: row.decimal('valor_custeio_plano_acao'),
    investmentAmount: row.decimal('valor_investimento_plano_acao'),
    programId: row.whole('id_programa'),
  );
}

/// Lists special transfer action plans (*Emendas PIX*) without bank, branch or
/// account fields (DEC-665). Uses fixed `id_plano_acao.asc` order and lookahead
/// `limit=101` paging (DEC-667).
Future<ActionPlanPage> listActionPlans(
  ActionPlanQuery query, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'transferegov.listActionPlans';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final year = query.year == null
      ? null
      : _checkRange(fn, 'year', query.year!, _yearMin, _yearMax);
  final cnpj = query.beneficiaryCnpj == null
      ? null
      : _normalizeCnpj(fn, query.beneficiaryCnpj!);
  final page = query.page == null
      ? 1
      : _checkRange(fn, 'page', query.page!, 1, _pageMax);
  final params = <String>['select=$_select'];
  if (year != null) params.add('ano_plano_acao=eq.$year');
  if (cnpj != null) params.add('cnpj_beneficiario_plano_acao=eq.$cnpj');
  params
    ..add('order=id_plano_acao.asc')
    ..add('limit=${_pageSize + 1}')
    ..add('offset=${(page - 1) * _pageSize}');
  final body = await getJson(
    client,
    '$_path?${params.join('&')}',
    keepNumbers: true,
    notFoundRule: 'transferegov.R6',
  );
  if (body is! List<Object?>) throw mismatch(fn);
  final rows = [for (final raw in body) _rowOf(fn, raw, client.numberKey)];
  final hasMore = rows.length > _pageSize;
  return ActionPlanPage(
    items: hasMore ? rows.sublist(0, _pageSize) : rows,
    hasMore: hasMore,
  );
}
