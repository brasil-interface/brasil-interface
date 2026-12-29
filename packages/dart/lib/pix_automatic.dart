/// Pix Automatic: the JSON bodies that create a recurrence, ask the payer to
/// confirm it and charge each cycle, and the notifications the PSP sends about
/// them (pixAutomatic.R1 to R16). Nothing is sent or received: the caller's
/// HTTP client and server do that.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/pix_automatic.dart' as pix_automatic;`
library;

import 'package:brasil_interface/pix_charge.dart' as pix_charge;
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/generated/pix_automatic_data.dart';
import 'package:brasil_interface/src/iso_date.dart';
import 'package:brasil_interface/src/normalise.dart';
import 'package:brasil_interface/src/pix_body.dart';
import 'package:brasil_interface/src/pix_fields.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// What a recurrence id says.
final class RecurrenceIdInfo {
  /// Creates the reading of one id.
  const new({
    required this.allowsRetry,
    required this.ispb,
    required this.createdOn,
  });

  /// Whether a charge can be tried again after its due date.
  final bool allowsRetry;

  /// The ISPB of the institution that created it.
  final String ispb;

  /// The day it was created, `YYYY-MM-DD`.
  final String createdOn;
}

/// What [buildRecurrence] writes into a recurrence. The first six fields are
/// required; the rest is optional.
final class RecurrenceInput {
  /// Creates the fields of one recurrence.
  const new({
    required this.contract,
    required this.payerTaxId,
    required this.payerName,
    required this.startDate,
    required this.frequency,
    required this.retryPolicy,
    this.endDate,
    this.description,
    this.amount,
    this.minimumAmount,
    this.location,
    this.txid,
  });

  /// The number of the contract, up to 35 characters (R4).
  final String contract;

  /// The CPF or CNPJ of the payer, masked or not (R4).
  final String payerTaxId;

  /// The name of the payer, up to 140 characters (R4).
  final String payerName;

  /// The first day, `YYYY-MM-DD` (R6).
  final String startDate;

  /// `SEMANAL`, `MENSAL`, `TRIMESTRAL`, `SEMESTRAL` or `ANUAL` (R5).
  final String frequency;

  /// `NAO_PERMITE` or `PERMITE_3R_7D` (R5).
  final String retryPolicy;

  /// The last day (R6). Without it, there is no end.
  final String? endDate;

  /// What is charged, up to 35 characters (R4).
  final String? description;

  /// The fixed amount in reais (R7).
  final String? amount;

  /// When the amount varies, the lowest maximum the payer can set (R7).
  final String? minimumAmount;

  /// The number of the location, to show a QR code (R8).
  final String? location;

  /// The txid of the charge that is paid when the payer authorises (R8).
  final String? txid;
}

/// What [buildConfirmation] writes into a request to confirm a recurrence.
/// [branch] is optional.
final class ConfirmationInput {
  /// Creates the fields of one confirmation.
  const new({
    required this.recurrenceId,
    required this.expiresAt,
    required this.payerTaxId,
    required this.ispb,
    required this.account,
    this.branch,
  });

  /// The recurrence id (R9).
  final String recurrenceId;

  /// When the request expires, such as `2026-01-31T23:59:59-03:00` (R10).
  final String expiresAt;

  /// The CPF or CNPJ of the payer, masked or not (R11).
  final String payerTaxId;

  /// The ISPB of the PSP of the payer (R11).
  final String ispb;

  /// The account of the payer, up to 20 characters (R11).
  final String account;

  /// The branch of the payer, up to 4 characters (R11).
  final String? branch;
}

/// What [buildCharge] writes into a charge of a recurrence. [branch],
/// [adjustToBusinessDay] and [message] are optional.
final class RecurringChargeInput {
  /// Creates the fields of one charge.
  const new({
    required this.recurrenceId,
    required this.amount,
    required this.dueDate,
    required this.account,
    required this.accountType,
    this.branch,
    this.adjustToBusinessDay,
    this.message,
  });

  /// The recurrence id (R9).
  final String recurrenceId;

  /// The amount in reais (R7).
  final String amount;

  /// The due date, `YYYY-MM-DD` (R6).
  final String dueDate;

  /// The account that receives, up to 20 characters (R11).
  final String account;

  /// `CORRENTE`, `POUPANCA` or `PAGAMENTO` (R12).
  final String accountType;

  /// The branch that receives, up to 4 characters (R11).
  final String? branch;

  /// `true` or `false`: move the due date to a business day (R13). Without
  /// it, `true`.
  final String? adjustToBusinessDay;

  /// The text shown to the payer, up to 140 characters (R4).
  final String? message;
}

/// A recurrence that changed.
final class RecurrenceNotice {
  /// Creates one notice.
  const new({
    required this.recurrenceId,
    required this.status,
    this.reasonCode,
    this.reason,
  });

  /// The recurrence id.
  final String recurrenceId;

  /// `CRIADA`, `APROVADA`, `REJEITADA`, `EXPIRADA`, `CANCELADA`, or a status
  /// the API adds later.
  final String status;

  /// The code of the rejection or cancellation, if any.
  final String? reasonCode;

  /// The text of the rejection or cancellation, if any.
  final String? reason;
}

/// A recurring charge that changed.
final class RecurringChargeNotice {
  /// Creates one notice.
  const new({
    required this.recurrenceId,
    required this.status,
    required this.txid,
    this.amount,
    this.reasonCode,
    this.reason,
  });

  /// The recurrence id.
  final String recurrenceId;

  /// `ATIVA`, `CONCLUIDA`, `REMOVIDA_PELO_RECEBEDOR` and others, as the PSP
  /// writes it.
  final String status;

  /// The txid of the charge.
  final String txid;

  /// The amount in reais, if the PSP sent it.
  final String? amount;

  /// The code of the rejection or cancellation, if any.
  final String? reasonCode;

  /// The text of the rejection or cancellation, if any.
  final String? reason;
}

final RegExp _id = RegExp(
  r'^R([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}$',
); // R1
final RegExp _time = RegExp(
  r'^([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])$',
); // R10
final RegExp _ispb = RegExp(r'^[0-9A-Z]{8}$'); // R11
final RegExp _location = RegExp(r'^[0-9]{1,16}$'); // R8
const int _maxLocation = 9007199254740991; // R8: the largest safe integer

/// Whether the value is a well-formed recurrence id, `idRec` (R1). Spaces at
/// the ends are trimmed. Never throws.
bool isValidRecurrenceId(String value) {
  final m = _id.firstMatch(bounded(value) ?? '');
  return m != null && parseDay('${m[3]}-${m[4]}-${m[5]}') != null;
}

/// What a recurrence id says: whether it allows a retry, the ISPB and the
/// creation date (R2). Throws [BrasilInterfaceException] (`invalid_input`) for
/// an id that [isValidRecurrenceId] refuses.
RecurrenceIdInfo getRecurrenceInfo(String value) {
  const fn = 'pixAutomatic.getRecurrenceInfo';
  if (!isValidRecurrenceId(value)) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: not a recurrence id',
      rule: 'pixAutomatic.R1',
    );
  }
  final id = trim(value);
  final date = id.substring(10, 18);
  return RecurrenceIdInfo(
    allowsRetry: id[1] == 'R',
    ispb: id.substring(2, 10),
    createdOn:
        '${date.substring(0, 4)}-${date.substring(4, 6)}-'
        '${date.substring(6)}',
  );
}

/// The `idRec` member of a recurrence id, trimmed (R9).
String _idRec(String fn, String value) {
  final id = trim(value);
  if (!isValidRecurrenceId(id)) throw fieldBad(fn, 'recurrenceId', 'R9');
  return '"idRec":"$id"';
}

/// A day that exists, as it comes (R6).
String _day(String fn, String field, String value) {
  if (parseDay(value) == null) throw fieldBad(fn, field, 'R6');
  return value;
}

/// A value of [allowed], as it comes, or else [rule] breaks.
String _choice(
  String fn,
  String field,
  String rule,
  List<String> allowed,
  String value,
) => allowed.contains(value) ? value : throw fieldBad(fn, field, rule);

/// The `"conta"` member, the account of the receiver or the payer (R11).
String _account(String fn, String account) =>
    '"conta":${fieldText(fn, 'account', 'R11', 20, account)}';

/// The member `"json":"text",` with its comma, or nothing when [value] is null
/// (R4, R11).
String _member(
  String fn,
  String json,
  String field,
  String rule,
  int max,
  String? value,
) => value == null ? '' : '"$json":${fieldText(fn, field, rule, max, value)},';

/// The `valor` of a recurrence: the fixed amount, or the lowest maximum when
/// the amount varies. Both at once break R7 (R7).
String _value(String fn, String? amount, String? floor) {
  final fixed = amount == null
      ? null
      : centsOf(amount) ?? (throw fieldBad(fn, 'amount', 'R7'));
  final minimum = floor == null
      ? null
      : centsOf(floor) ?? (throw fieldBad(fn, 'minimumAmount', 'R7'));
  if (fixed != null && minimum != null) {
    throw fieldBad(fn, 'minimumAmount', 'R7');
  }
  if (minimum != null) {
    return ',"valor":{"valorMinimoRecebedor":${money2(minimum)}}';
  }
  return fixed == null ? '' : ',"valor":{"valorRec":${money2(fixed)}}';
}

/// The JSON body that creates a recurrence, for `POST /rec` of the Pix API
/// (R3). It sends nothing. Throws [BrasilInterfaceException]
/// (`invalid_argument`) for the first field that is wrong, in the order of the
/// record.
String buildRecurrence(RecurrenceInput fields) {
  const fn = 'pixAutomatic.buildRecurrence';
  final contract = fieldText(fn, 'contract', 'R4', 35, fields.contract);
  final document = documentMember(fn, fields.payerTaxId, 'R4');
  final name = fieldText(fn, 'payerName', 'R4', 140, fields.payerName);
  final start = _day(fn, 'startDate', fields.startDate);
  final frequency = _choice(
    fn,
    'frequency',
    'R5',
    pixAutomaticChoices['frequency']!,
    fields.frequency,
  );
  final policy = _choice(
    fn,
    'retryPolicy',
    'R5',
    pixAutomaticChoices['retryPolicy']!,
    fields.retryPolicy,
  );
  final endDate = fields.endDate;
  var end = '';
  if (endDate != null) {
    if (_day(fn, 'endDate', endDate).compareTo(start) < 0) {
      throw fieldBad(fn, 'endDate', 'R6');
    }
    end = '"dataFinal":"$endDate",';
  }
  final about = fields.description;
  final object = about == null
      ? ''
      : ',"objeto":${fieldText(fn, 'description', 'R4', 35, about)}';
  final value = _value(fn, fields.amount, fields.minimumAmount);
  final location = fields.location;
  if (location != null &&
      (!_location.hasMatch(location) || int.parse(location) > _maxLocation)) {
    throw fieldBad(fn, 'location', 'R8');
  }
  final loc = location == null ? '' : ',"loc":${int.parse(location)}';
  final txid = fields.txid;
  if (txid != null && (!pix_charge.isValidTxid(txid) || trim(txid) != txid)) {
    throw fieldBad(fn, 'txid', 'R8');
  }
  final journey = txid == null
      ? ''
      : ',"ativacao":{"dadosJornada":{"txid":"$txid"}}';
  final link =
      '"vinculo":{"contrato":$contract,'
      '"devedor":{$document,"nome":$name}$object}';
  final calendar =
      '"calendario":{"dataInicial":"$start",'
      '$end"periodicidade":"$frequency"}';
  return '{$link,$calendar$value,"politicaRetentativa":"$policy"$loc$journey}';
}

/// The JSON body that asks the payer to confirm a recurrence, for
/// `POST /solicrec` of the Pix API (R3). It sends nothing. The errors are those
/// of [buildRecurrence].
String buildConfirmation(ConfirmationInput fields) {
  const fn = 'pixAutomatic.buildConfirmation';
  final id = _idRec(fn, fields.recurrenceId);
  final expiresAt = fields.expiresAt;
  final time = _time.firstMatch(expiresAt);
  if (time == null || parseDay(time[1]!) == null) {
    throw fieldBad(fn, 'expiresAt', 'R10');
  }
  final document = documentMember(fn, fields.payerTaxId, 'R11');
  final ispb = fields.ispb;
  if (!_ispb.hasMatch(ispb)) throw fieldBad(fn, 'ispb', 'R11');
  final account = _account(fn, fields.account);
  final branch = _member(fn, 'agencia', 'branch', 'R11', 4, fields.branch);
  final calendar = '"calendario":{"dataExpiracaoSolicitacao":"$expiresAt"}';
  return '{$id,$calendar,"destinatario":{$branch$account,$document,'
      '"ispbParticipante":"$ispb"}}';
}

/// The JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` or
/// `POST /cobr` of the Pix API (R3). It sends nothing. The errors are those of
/// [buildRecurrence].
String buildCharge(RecurringChargeInput fields) {
  const fn = 'pixAutomatic.buildCharge';
  final id = _idRec(fn, fields.recurrenceId);
  final amount = centsOf(fields.amount) ?? (throw fieldBad(fn, 'amount', 'R7'));
  final dueDate = _day(fn, 'dueDate', fields.dueDate);
  final account = _account(fn, fields.account);
  final type = _choice(fn, 'accountType', 'R12', [
    'CORRENTE',
    'POUPANCA',
    'PAGAMENTO',
  ], fields.accountType);
  final branch = _member(fn, 'agencia', 'branch', 'R11', 4, fields.branch);
  final adjust = _choice(fn, 'adjustToBusinessDay', 'R13', [
    'true',
    'false',
  ], fields.adjustToBusinessDay ?? 'true');
  final message = _member(
    fn,
    'infoAdicional',
    'message',
    'R4',
    140,
    fields.message,
  );
  return '{$id,$message"calendario":{"dataDeVencimento":"$dueDate"},'
      '"valor":{"original":${money2(amount)}},"ajusteDiaUtil":$adjust,'
      '"recebedor":{$branch$account,"tipoConta":"$type"}}';
}

/// The object that gives the reason of an end: `rejeicao` when it is there and
/// not empty, else `cancelamento` (R14).
Node _why(BodyReader read, Node node) {
  final end = read.child(node, 'encerramento');
  final rejection = read.child(end, 'rejeicao');
  return rejection.isNotEmpty ? rejection : read.child(end, 'cancelamento');
}

/// The recurrences of a notification, in order (R15). Throws
/// [BrasilInterfaceException] (`invalid_input`) for a body that is not the JSON
/// of a recurrence notification.
List<RecurrenceNotice> getRecurrences(String body) {
  const read = BodyReader('pixAutomatic.getRecurrences', 'R14');
  final items =
      read.list(read.parse(body), 'recs', 'R15') ??
      (throw read.bad('recs', 'R15'));
  final notices = <RecurrenceNotice>[];
  for (final item in items) {
    final why = _why(read, item);
    notices.add(
      RecurrenceNotice(
        recurrenceId: read.text(item, 'idRec'),
        status: read.text(item, 'status'),
        reasonCode: read.optional(why, 'codigo'),
        reason: read.optional(why, 'descricao'),
      ),
    );
  }
  return notices;
}

/// The recurring charges of a notification, in order (R16). The errors are
/// those of [getRecurrences].
List<RecurringChargeNotice> getCharges(String body) {
  const read = BodyReader('pixAutomatic.getCharges', 'R14');
  final items =
      read.list(read.parse(body), 'cobsr', 'R16') ??
      (throw read.bad('cobsr', 'R16'));
  final charges = <RecurringChargeNotice>[];
  for (final item in items) {
    final why = _why(read, item);
    charges.add(
      RecurringChargeNotice(
        recurrenceId: read.text(item, 'idRec'),
        status: read.text(item, 'status'),
        reasonCode: read.optional(why, 'codigo'),
        reason: read.optional(why, 'descricao'),
        txid: read.text(item, 'txid'),
        amount: read.optionalAmount(read.child(item, 'valor'), 'original'),
      ),
    );
  }
  return charges;
}
