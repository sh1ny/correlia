/// The one spelling of a person's email address (people-accounts).
library;

import 'dart:convert';

import 'access_rules.dart';

/// The most bytes an address may have.
const addressMaxBytes = 254;

final _forbidden = RegExp(r'[\x00-\x20\x7f-\x9f,<>]');
final _label = RegExp(r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$');

/// The stored form of [raw]: trimmed and in lower case, or null when it is
/// not an address.
///
/// An address has one `@`, a local part of at least one character and a
/// domain of dot-separated labels of letters, digits and inner hyphens. It
/// holds no control character (C0, DEL or C1), space, comma or angle
/// bracket, and has at most [addressMaxBytes] bytes.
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

/// The most characters a display name may have.
const displayNameMax = 100;

final _control = RegExp(r'[\x00-\x1f\x7f-\x9f]');

/// Whether [name] is a valid display name: 1 to [displayNameMax]
/// characters and no control character.
bool validDisplayName(String name) {
  final length = name.runes.length;
  return length >= 1 && length <= displayNameMax && !_control.hasMatch(name);
}

/// An invitation's checked inputs.
typedef Invitation = ({String address, PersonRole role, String? displayName});

/// Checks an invitation of [address] as [role] with [displayName]: the
/// address in its stored form, a known role and a valid name or none.
/// Returns null when any is not valid.
Invitation? parseInvitation(String address, String role, String? displayName) {
  final stored = parseAddress(address);
  final parsed = PersonRole.parse(role);
  if (stored == null || parsed == null) return null;
  if (displayName != null && !validDisplayName(displayName)) return null;
  return (address: stored, role: parsed, displayName: displayName);
}
