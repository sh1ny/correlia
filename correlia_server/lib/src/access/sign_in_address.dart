/// The one spelling of a person's email address (people-accounts).
library;

import 'dart:convert';

/// The most bytes an address may have.
const addressMaxBytes = 254;

final _forbidden = RegExp(r'[\x00-\x20\x7f,<>]');
final _label = RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$');

/// The stored form of [raw]: trimmed and in lower case, or null when it is
/// not an address.
///
/// An address has one `@`, a local part of at least one character and a
/// domain of dot-separated labels of letters, digits and inner hyphens. It
/// holds no control character, space, comma or angle bracket, and has at
/// most [addressMaxBytes] bytes.
String? parseAddress(String raw) {
  final address = raw.trim().toLowerCase();
  if (address.isEmpty ||
      utf8.encode(address).length > addressMaxBytes ||
      _forbidden.hasMatch(address)) {
    return null;
  }
  final at = address.indexOf('@');
  if (at < 1 || at != address.lastIndexOf('@')) return null;
  final domain = address.substring(at + 1);
  final labels = domain.split('.');
  if (labels.length < 2 || !labels.every(_label.hasMatch)) return null;
  return address;
}
