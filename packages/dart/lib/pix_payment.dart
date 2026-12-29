/// Pix payments: the JSON body that asks for a refund of a received Pix, and
/// the notifications the PSP sends when a Pix arrives, when a refund ends or
/// when a charge changes (pixPayment.R1 to R8). Nothing is sent or received:
/// the caller's HTTP client and server do that.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/pix_payment.dart' as pix_payment;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/pix_body.dart';
import 'package:brasil_interface/src/pix_fields.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

/// What [buildRefund] writes into a refund. [amount] is required; [nature] and
/// [description] are optional.
final class RefundInput {
  /// Creates the fields of one refund.
  const new({required this.amount, this.nature, this.description});

  /// The amount in reais to give back, such as `7.89` (R2).
  final String amount;

  /// `ORIGINAL` or `RETIRADA` (R3). Without it, the PSP takes `ORIGINAL`.
  final String? nature;

  /// The text shown to the payer, up to 140 characters (R4).
  final String? description;
}

/// A received Pix.
final class PixPaymentInfo {
  /// Creates one payment.
  const new({
    required this.endToEndId,
    required this.amount,
    required this.paidAt,
    this.txid,
    this.receiver,
    this.message,
  });

  /// The end-to-end id, unique for each Pix.
  final String endToEndId;

  /// The amount in reais, such as `110.00`.
  final String amount;

  /// When it was paid, as the PSP writes it.
  final String paidAt;

  /// The txid of the charge it pays, if any.
  final String? txid;

  /// The Pix key that received.
  final String? receiver;

  /// The text the payer wrote.
  final String? message;
}

/// A refund of a received Pix.
final class PixRefundInfo {
  /// Creates one refund.
  const new({
    required this.endToEndId,
    required this.refundId,
    required this.returnId,
    required this.amount,
    required this.status,
    required this.nature,
    this.requestedAt,
    this.settledAt,
    this.reason,
  });

  /// The end-to-end id of the Pix.
  final String endToEndId;

  /// The id the receiver gave the refund.
  final String refundId;

  /// The id of the refund in the Pix system (`rtrId`).
  final String returnId;

  /// The amount in reais.
  final String amount;

  /// `EM_PROCESSAMENTO`, `DEVOLVIDO`, `NAO_REALIZADO`, or a status the API adds
  /// later.
  final String status;

  /// `ORIGINAL` or `RETIRADA`, as the PSP writes it.
  final String nature;

  /// When the refund was requested, as the PSP writes it.
  final String? requestedAt;

  /// When the refund was settled, as the PSP writes it.
  final String? settledAt;

  /// Why it was refused, if it was.
  final String? reason;
}

/// A charge that changed.
final class PixChargeNotice {
  /// Creates one notice.
  const new({
    required this.type,
    required this.txid,
    required this.status,
    this.amount,
    this.pixCode,
  });

  /// `immediate` or `due`.
  final String type;

  /// The txid of the charge.
  final String txid;

  /// `ATIVA`, `CONCLUIDA` and others, as the PSP writes it.
  final String status;

  /// The amount in reais, such as `37.00`, if the PSP sent it.
  final String? amount;

  /// The Pix code to copy and paste.
  final String? pixCode;
}

/// The JSON body that asks for a refund, for `PUT /pix/{e2eid}/devolucao/{id}`
/// of the Pix API (R1). It sends nothing. Throws [BrasilInterfaceException]
/// (`invalid_argument`) for the first field that is wrong.
String buildRefund(RefundInput fields) {
  const fn = 'pixPayment.buildRefund';
  final cents = centsOf(fields.amount) ?? (throw fieldBad(fn, 'amount', 'R2'));
  var body = '{"valor":${money2(cents)}';
  final nature = fields.nature;
  if (nature != null) {
    if (nature != 'ORIGINAL' && nature != 'RETIRADA') {
      throw fieldBad(fn, 'nature', 'R3');
    }
    body += ',"natureza":"$nature"';
  }
  final description = fields.description;
  if (description != null) {
    body +=
        ',"descricao":${fieldText(fn, 'description', 'R4', 140, description)}';
  }
  return '$body}';
}

/// The payments of a notification, in order (R6). A notification does not
/// prove the payment: confirm the sender or ask the PSP. Throws
/// [BrasilInterfaceException] (`invalid_input`) for a body that is not the
/// JSON of a Pix notification.
List<PixPaymentInfo> getPayments(String body) {
  const read = BodyReader('pixPayment.getPayments', 'R5');
  final items =
      read.list(read.parse(body), 'pix', 'R6') ?? (throw read.bad('pix', 'R6'));
  return [
    for (final pix in items)
      PixPaymentInfo(
        endToEndId: read.text(pix, 'endToEndId'),
        amount: read.amount(pix, 'valor'),
        paidAt: read.text(pix, 'horario'),
        txid: read.optional(pix, 'txid'),
        receiver: read.optional(pix, 'chave'),
        message: read.optional(pix, 'infoPagador'),
      ),
  ];
}

/// The refunds of every payment of a notification, in order (R7). The errors
/// are those of [getPayments].
List<PixRefundInfo> getRefunds(String body) {
  const read = BodyReader('pixPayment.getRefunds', 'R5');
  final items =
      read.list(read.parse(body), 'pix', 'R7') ?? (throw read.bad('pix', 'R7'));
  final refunds = <PixRefundInfo>[];
  for (final pix in items) {
    final endToEndId = read.text(pix, 'endToEndId');
    for (final refund in read.list(pix, 'devolucoes') ?? const <Node>[]) {
      final times = read.object(refund['horario'], 'horario');
      refunds.add(
        PixRefundInfo(
          endToEndId: endToEndId,
          refundId: read.text(refund, 'id'),
          returnId: read.text(refund, 'rtrId'),
          amount: read.amount(refund, 'valor'),
          status: read.text(refund, 'status'),
          nature: read.optional(refund, 'natureza') ?? 'ORIGINAL',
          requestedAt: read.optional(times, 'solicitacao'),
          settledAt: read.optional(times, 'liquidacao'),
          reason: read.optional(refund, 'motivo'),
        ),
      );
    }
  }
  return refunds;
}

/// The charges of a charge notification: the immediate ones, then the ones
/// with a due date (R8).
List<PixChargeNotice> getCharges(String body) {
  const read = BodyReader('pixPayment.getCharges', 'R5');
  final node = read.parse(body);
  final immediate = read.list(node, 'cobs', 'R8');
  final due = read.list(node, 'cobsv', 'R8');
  if (immediate == null && due == null) throw read.bad('cobs', 'R8');
  final charges = <PixChargeNotice>[];
  for (final (type, list) in [('immediate', immediate), ('due', due)]) {
    for (final charge in list ?? const <Node>[]) {
      charges.add(
        PixChargeNotice(
          type: type,
          txid: read.text(charge, 'txid'),
          status: read.text(charge, 'status'),
          amount: read.optionalAmount(read.child(charge, 'valor'), 'original'),
          pixCode: read.optional(charge, 'pixCopiaECola'),
        ),
      );
    }
  }
  return charges;
}
