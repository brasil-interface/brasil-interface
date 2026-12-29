/// Reads the JSON body of a Pix API notification: an object, with its lists,
/// texts and amounts (pixPayment.R5, pixAutomatic.R14). Internal: the package
/// does not export it.
library;

import 'dart:convert';

import 'package:brasil_interface/src/errors.dart';

/// A JSON object of the body.
typedef Node = Map<String, Object?>;

final RegExp _amount = RegExp(r'^[0-9]{1,10}\.[0-9]{2}$'); // R5
const int _maxCodePoints = 1000000; // the cap of a body, in place of C-NORM-8

/// Reads the body of [fn]. A wrong shape breaks [rule], or the rule of the
/// list or field that is wrong. Every failure of the JSON reader is
/// `invalid_input`, the stack overflow of a deep body too.
final class BodyReader {
  /// Creates the reader of one function, with its general [rule] (R5).
  const new(this.fn, this.rule);

  /// The function that reads the body, such as `pixPayment.getPayments`.
  final String fn;

  /// The general rule, such as `R5`.
  final String rule;

  /// The error for a wrong [what], under [ruleId] or else the general rule.
  BrasilInterfaceException bad(String what, [String? ruleId]) =>
      BrasilInterfaceException(
        ErrorKind.invalidInput,
        fn,
        '$fn: bad $what',
        rule: '${fn.split('.').first}.${ruleId ?? rule}',
      );

  /// The JSON object of [body] (R5). Any other text, or any other value, is
  /// not one.
  Node parse(String body) {
    if (body.runes.length > _maxCodePoints) throw bad('body');
    return object(_decode(body), 'body');
  }

  Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } on Object {
      throw bad('body');
    }
  }

  /// [value] as a JSON object (R5).
  Node object(Object? value, String what) =>
      value is Node ? value : throw bad(what);

  /// The object under [name], or none when it is absent or null.
  Node child(Node node, String name) {
    final value = node[name];
    return value == null ? {} : object(value, name);
  }

  /// The objects of the list [name], or null when the list is absent. A value
  /// that is not a list breaks [ruleId].
  List<Node>? list(Node node, String name, [String? ruleId]) {
    final value = node[name];
    if (value == null) return null;
    if (value is! List<Object?>) throw bad(name, ruleId);
    return [for (final item in value) object(item, name)];
  }

  /// The text under [name], or null when it is absent or null. A value that
  /// is not text, or is empty, is wrong.
  String? optional(Node node, String name) {
    final value = node[name];
    if (value == null) return null;
    if (value is! String || value.isEmpty) throw bad(name);
    return value;
  }

  /// The text under [name]. It is required.
  String text(Node node, String name) =>
      optional(node, name) ?? (throw bad(name));

  /// The amount in reais under [name], as it comes, or null (R5).
  String? optionalAmount(Node node, String name) {
    final value = optional(node, name);
    if (value != null && !_amount.hasMatch(value)) throw bad(name);
    return value;
  }

  /// The amount in reais under [name], as it comes. It is required (R5).
  String amount(Node node, String name) {
    final value = text(node, name);
    if (!_amount.hasMatch(value)) throw bad(name);
    return value;
  }
}
