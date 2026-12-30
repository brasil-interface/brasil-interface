/// Pix charge: the JSON body that creates a charge in the Pix API, checked
/// field by field before it is sent, and the last day a charge with a due date
/// can be paid (pixCharge.R1 to R19). Nothing is sent: the caller's HTTP client
/// sends the body.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/pix_charge.dart' as pix_charge;`
library;

import 'package:brasil_interface/cnpj.dart' as cnpj;
import 'package:brasil_interface/cpf.dart' as cpf;
import 'package:brasil_interface/pix_key.dart' as pix_key;
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/holidays.dart';
import 'package:brasil_interface/src/iso_date.dart';
import 'package:brasil_interface/src/normalise.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// What [buildImmediate] writes into an immediate charge. [receiver] and
/// [amount] are required; the payer, [expiration] and [message] are optional.
final class ImmediateChargeInput {
  /// Creates the fields of one immediate charge.
  const new({
    required this.receiver,
    required this.amount,
    this.payerTaxId,
    this.payerName,
    this.expiration,
    this.message,
  });

  /// The Pix key that receives (R4).
  final String receiver;

  /// The amount in reais, such as `37.00` (R5).
  final String amount;

  /// The CPF or CNPJ of the payer, masked or not (R6). Comes with [payerName].
  final String? payerTaxId;

  /// The name of the payer, up to 200 characters (R7). Comes with [payerTaxId].
  final String? payerName;

  /// The time to live in seconds (R8). Without it, one day.
  final String? expiration;

  /// The text shown to the payer, up to 140 characters (R9).
  final String? message;
}

/// What [buildDue] writes into a charge with a due date. [receiver], [amount],
/// [dueDate], [payerTaxId] and [payerName] are required; the rest is optional.
final class DueChargeInput {
  /// Creates the fields of one charge with a due date.
  const new({
    required this.receiver,
    required this.amount,
    required this.dueDate,
    required this.payerTaxId,
    required this.payerName,
    this.validityDays,
    this.fineType,
    this.fineValue,
    this.interestType,
    this.interestValue,
    this.rebateType,
    this.rebateValue,
    this.discountType,
    this.discountValue,
    this.discountDate,
    this.message,
  });

  /// The Pix key that receives (R4).
  final String receiver;

  /// The amount in reais, such as `123.45` (R5).
  final String amount;

  /// The due date, `YYYY-MM-DD` (R10).
  final String dueDate;

  /// The CPF or CNPJ of the payer, masked or not (R6).
  final String payerTaxId;

  /// The name of the payer, up to 200 characters (R7).
  final String payerName;

  /// For how many calendar days after the due date it can be paid, 0 to 9999
  /// (R11). Without it, 30.
  final String? validityDays;

  /// `1` fixed amount, `2` percent (R12).
  final String? fineType;

  /// The fine, in the form of [amount] for `1` and in percent for `2` (R12).
  final String? fineValue;

  /// `1` to `8`: amount or percent, per day, month or year, in calendar or
  /// business days (R13).
  final String? interestType;

  /// The interest, in the form of its type (R13).
  final String? interestValue;

  /// `1` fixed amount, `2` percent (R14).
  final String? rebateType;

  /// The rebate, below [amount] for `1` and below 100 percent for `2` (R14).
  final String? rebateValue;

  /// `1` and `2` until [discountDate]; `3` to `6` for each day of early
  /// payment (R15).
  final String? discountType;

  /// The discount, in the form of its type (R15).
  final String? discountValue;

  /// The last day of a discount of type `1` or `2`, `YYYY-MM-DD` (R15).
  final String? discountDate;

  /// The text shown to the payer, up to 140 characters (R9).
  final String? message;
}

final RegExp _txid = RegExp(r'^[0-9A-Za-z]{26,35}$'); // R1
final RegExp _money = RegExp(r'^(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?$'); // R5
final RegExp _seconds = RegExp(r'^[0-9]{1,10}$'); // R8
final RegExp _days = RegExp(r'^[0-9]{1,4}$'); // R11
final RegExp _control = RegExp(r'\p{Cc}', unicode: true); // R2
final RegExp _quoted = RegExp(r'["\\]'); // R3
const int _hundred = 10000; // 100 percent, in hundredths
const int _maxSeconds = 2147483647; // R8
const int _defaultSeconds = 86400; // R8: one day
const int _defaultDays = 30; // R11
final int _lastDay = dayOf('9999-12-31'); // R19

/// The error for a bad field of [fn], named by its rule in pixCharge.
BrasilInterfaceException _bad(String fn, String field, String rule) =>
    badArgument(fn, field, 'pixCharge.$rule', 'bad $field');

/// [text] as a JSON string: only `"` and `\` take a `\` before them (R3).
String _quote(String text) =>
    '"${text.replaceAllMapped(_quoted, (m) => '\\${m[0]}')}"';

/// The `chave` of a charge: the Pix key that receives, trimmed and quoted (R4).
String _receiver(String fn, String receiver) {
  if (!pix_key.isValid(receiver)) throw _bad(fn, 'receiver', 'R4');
  return _quote(trim(receiver));
}

/// [text] in hundredths, when it is an amount above zero (R5), else null.
int? _cents(String text) {
  final m = _money.firstMatch(text);
  if (m == null) return null;
  final value = int.parse(m[1]! + (m[2] ?? '').padRight(2, '0'));
  return value > 0 ? value : null;
}

/// [value] in hundredths as a JSON string with two places (R5).
String _money2(int value) =>
    '"${value ~/ 100}.${(value % 100).toString().padLeft(2, '0')}"';

/// The `cpf` or `cnpj` member of the payer, without the mask (R6).
String _document(String fn, String id) {
  if (cpf.isValid(id)) return '"cpf":"${cpf.parse(id)}"';
  if (cnpj.isValid(id)) return '"cnpj":"${cnpj.parse(id)}"';
  throw _bad(fn, 'payerTaxId', 'R6');
}

/// Text of [max] characters at most, with no control character, as a JSON
/// string. A length outside 1 to [max] breaks [rule] (R2, R7, R9).
String _text(String fn, String field, String rule, int max, String text) {
  final length = text.runes.length;
  if (length < 1 || length > max) throw _bad(fn, field, rule);
  if (_control.hasMatch(text)) throw _bad(fn, field, 'R2');
  return _quote(text);
}

/// The `devedor` member, with a comma before it. Neither part is nothing; one
/// without the other breaks R7. The document is checked before the name.
String _payer(String fn, String? id, String? name) {
  final document = id == null ? null : _document(fn, id);
  if (document == null && name == null) return '';
  if (document == null || name == null) throw _bad(fn, 'payerName', 'R7');
  final nome = _text(fn, 'payerName', 'R7', 200, name);
  return ',"devedor":{$document,"nome":$nome}';
}

/// The `calendario` expiry in seconds, one day without it (R8).
int _expiration(String fn, String? text) {
  if (text == null) return _defaultSeconds;
  if (!_seconds.hasMatch(text)) throw _bad(fn, 'expiration', 'R8');
  final seconds = int.parse(text);
  if (seconds < 1 || seconds > _maxSeconds) {
    throw _bad(fn, 'expiration', 'R8');
  }
  return seconds;
}

/// The `validadeAposVencimento` in days, 30 without it (R11).
int _validityDays(String fn, String? text) {
  if (text == null) return _defaultDays;
  if (!_days.hasMatch(text)) throw _bad(fn, 'validityDays', 'R11');
  return int.parse(text);
}

/// A fine, interest, rebate or discount: its type and value in hundredths, or
/// null when both are absent. [types] are the types it takes (R12 to R15).
({String type, int value})? _pair(
  String fn,
  String name,
  String rule,
  String types,
  String? type,
  String? value,
) {
  if (type != null && (type.length != 1 || !types.contains(type))) {
    throw _bad(fn, '${name}Type', rule);
  }
  if (type == null && value == null) return null;
  if (type == null || value == null) throw _bad(fn, '${name}Value', rule);
  final cents = _cents(value) ?? (throw _bad(fn, '${name}Value', rule));
  return (type: type, value: cents);
}

/// The member `multa`, `juros` or `abatimento` of `valor`, with a comma before
/// it, or nothing when [pair] is null.
String _member(String name, ({String type, int value})? pair) => pair == null
    ? ''
    : ',"$name":{"modalidade":${pair.type},"valorPerc":${_money2(pair.value)}}';

/// The closing members, `chave` and `solicitacaoPagador`, and the end of the
/// body. [receiver] is already quoted.
String _close(String fn, String receiver, String? message) {
  final text = message == null
      ? ''
      : ',"solicitacaoPagador":${_text(fn, 'message', 'R9', 140, message)}';
  return ',"chave":$receiver$text}';
}

/// Whether [value] can be the txid of a charge: 26 to 35 letters and digits,
/// with no accent or separator (R1). Spaces at the ends are trimmed. Never
/// throws.
bool isValidTxid(String value) => _txid.hasMatch(bounded(value) ?? '');

/// The JSON body of an immediate charge, for `PUT /cob/{txid}` or `POST /cob`
/// of the Pix API (R3). It sends nothing. Throws [BrasilInterfaceException]
/// (`invalid_argument`) for the first field that is wrong, in the order of the
/// record.
String buildImmediate(ImmediateChargeInput fields) {
  const fn = 'pixCharge.buildImmediate';
  final receiver = _receiver(fn, fields.receiver);
  final amount = _cents(fields.amount) ?? (throw _bad(fn, 'amount', 'R5'));
  final payer = _payer(fn, fields.payerTaxId, fields.payerName);
  final seconds = _expiration(fn, fields.expiration);
  final close = _close(fn, receiver, fields.message);
  return '{"calendario":{"expiracao":$seconds}$payer'
      ',"valor":{"original":${_money2(amount)}}$close';
}

/// The JSON body of a charge with a due date, for `PUT /cobv/{txid}` of the
/// Pix API (R3). It sends nothing and has no clock: the PSP refuses a due date
/// before the creation. The errors are those of [buildImmediate].
String buildDue(DueChargeInput fields) {
  const fn = 'pixCharge.buildDue';
  final receiver = _receiver(fn, fields.receiver);
  final amount = _cents(fields.amount) ?? (throw _bad(fn, 'amount', 'R5'));
  final due = parseDay(fields.dueDate) ?? (throw _bad(fn, 'dueDate', 'R10'));
  final payer = _payer(fn, fields.payerTaxId, fields.payerName);
  final days = _validityDays(fn, fields.validityDays);
  final fine = _pair(
    fn,
    'fine',
    'R12',
    '12',
    fields.fineType,
    fields.fineValue,
  );
  final interest = _pair(
    fn,
    'interest',
    'R13',
    '12345678',
    fields.interestType,
    fields.interestValue,
  );
  final rebate = _pair(
    fn,
    'rebate',
    'R14',
    '12',
    fields.rebateType,
    fields.rebateValue,
  );
  if (rebate != null &&
      rebate.value >= (rebate.type == '1' ? amount : _hundred)) {
    throw _bad(fn, 'rebateValue', 'R14');
  }
  final discount = _pair(
    fn,
    'discount',
    'R15',
    '123456',
    fields.discountType,
    fields.discountValue,
  );
  if (discount != null &&
      discount.value >= ('134'.contains(discount.type) ? amount : _hundred)) {
    throw _bad(fn, 'discountValue', 'R15');
  }
  final until = fields.discountDate;
  final fixed = discount != null && '12'.contains(discount.type);
  final last = until == null ? null : parseDay(until);
  if (fixed ? last == null || last > due : until != null) {
    throw _bad(fn, 'discountDate', 'R15');
  }
  var desconto = '';
  if (discount != null) {
    final perc = '"valorPerc":${_money2(discount.value)}';
    final how = fixed ? '"descontoDataFixa":[{"data":"$until",$perc}]' : perc;
    desconto = ',"desconto":{"modalidade":${discount.type},$how}';
  }
  final values =
      '"original":${_money2(amount)}${_member('multa', fine)}'
      '${_member('juros', interest)}${_member('abatimento', rebate)}$desconto';
  final close = _close(fn, receiver, fields.message);
  return '{"calendario":{"dataDeVencimento":"${fields.dueDate}",'
      '"validadeAposVencimento":$days}$payer,"valor":{$values}$close';
}

/// The last day a charge with a due date can be paid (R16). A due date that is
/// not a business day moves to the next one, `validityDays` calendar days are
/// counted from it, and a last day that is not a business day moves to the next
/// one that is. [closedDays] lists the holidays of the payer's city, which the
/// library does not know. Pass `[]` for none. [uf] adds the holidays of the
/// state.
///
/// Throws [BrasilInterfaceException]: `invalid_input` for a bad [dueDate],
/// `invalid_argument` for a bad [validityDays], [closedDays] or [uf],
/// `unsupported` for a UF whose holidays are on hold, `out_of_range` past
/// 9999-12-31.
String getLastPaymentDate(
  String dueDate,
  int validityDays,
  List<String> closedDays, {
  String? uf,
}) {
  const fn = 'pixCharge.getLastPaymentDate';
  final calendar = businessDays(rowsFor(fn, uf, 'pixCharge.R17'));
  if (validityDays < 0) {
    throw badArgument(
      fn,
      'validityDays',
      'pixCharge.R18',
      'validityDays must be 0 or more',
    );
  }
  final closed = <int>{};
  for (final item in closedDays) {
    final day = parseDay(item);
    if (day == null) {
      throw badArgument(
        fn,
        'closedDays',
        'pixCharge.R17',
        'closedDays must be a list of dates',
      );
    }
    closed.add(day);
  }
  final due = parseDay(dueDate);
  if (due == null) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      fn,
      '$fn: the due date is not a real day',
      rule: 'pixCharge.R18',
    );
  }
  int open(int from) {
    var day = from;
    while (inRange(day) && (!calendar(day) || closed.contains(day))) {
      day += 1;
    }
    return day;
  }

  final first = open(due);
  // Compared before the sum, so that a huge validityDays cannot overflow it.
  if (validityDays > _lastDay - first) throw _outOfRange(fn);
  final last = open(first + validityDays);
  if (!inRange(last)) throw _outOfRange(fn);
  return isoDate(last);
}

BrasilInterfaceException _outOfRange(String fn) => BrasilInterfaceException(
  ErrorKind.outOfRange,
  fn,
  '$fn: the last day is after 9999-12-31',
  rule: 'pixCharge.R19',
);
