import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';
import 'package:serverpod_auth_core_flutter/serverpod_auth_core_flutter.dart';

import 'console_connection.dart';

/// The calls behind the console's sign-in pages and current person.
abstract interface class SessionApi {
  /// Loads the sign-in metadata this browser kept, without asking the server.
  Future<void> restore();

  /// Replaces the sign-in metadata, or clears it with `null`.
  Future<void> store(AuthSuccess? result);

  /// Asks the server who this browser's cookie belongs to.
  Future<CurrentPerson> currentPerson();

  /// Asks for a sign-in code for [address].
  Future<void> requestCode(String address);

  /// Exchanges [code] for a session of [address].
  Future<AuthSuccess> signIn(String address, String code);

  /// Asks for a first-admin code for [address] with the setup [token].
  Future<void> requestFirstAdminCode(String token, String address);

  /// Exchanges [code] for the first admin's session.
  Future<AuthSuccess> claim(String token, String address, String code);

  /// Asks the server once to end this browser's session.
  Future<void> signOutDevice();
}

/// Adapts the generated client and its session manager to the console.
final class ServerSessionApi implements SessionApi {
  const ServerSessionApi(this.client);

  /// The client that also reads the lists.
  final Client client;

  @override
  Future<void> restore() => client.auth.restore();

  @override
  Future<void> store(AuthSuccess? result) =>
      client.auth.updateSignedInUser(result);

  @override
  Future<CurrentPerson> currentPerson() => client.me.get();

  @override
  Future<void> requestCode(String address) =>
      client.codeSignIn.requestCode(address);

  @override
  Future<AuthSuccess> signIn(String address, String code) =>
      client.codeSignIn.signIn(address, code);

  @override
  Future<void> requestFirstAdminCode(String token, String address) =>
      client.firstAdmin.requestCode(token, address);

  @override
  Future<AuthSuccess> claim(String token, String address, String code) =>
      client.firstAdmin.claim(token, address, code);

  // The session manager's own sign-out hides why the server refused.
  @override
  Future<void> signOutDevice() =>
      client.modules.serverpod_auth_core.status.signOutDevice();
}

/// What the console knows about the person using this browser.
sealed class Identity {
  const Identity();
}

/// The server has not said yet who this is.
final class CheckingIdentity extends Identity {
  const CheckingIdentity();
}

/// The server confirmed [person] for this browser's cookie.
final class SignedIn extends Identity {
  const SignedIn(this.person);
  final CurrentPerson person;
}

/// This browser has no session.
final class SignedOut extends Identity {
  const SignedOut({this.confirmed = false});

  /// Whether the server confirmed that this page's session ended.
  final bool confirmed;
}

/// The server does not answer this console, whoever is signed in.
final class AccessRefused extends Identity {
  const AccessRefused();
}

/// The console could not find out who this is.
final class UnknownIdentity extends Identity {
  const UnknownIdentity();
}

/// A sign-out waits for the server.
final class SigningOut extends Identity {
  const SigningOut();
}

/// The server did not confirm the sign-out, so the session may still work.
final class SignOutUnconfirmed extends Identity {
  const SignOutUnconfirmed();
}

/// The result of asking for a code.
enum CodeRequest { acknowledged, tokenRefused, addressRefused, unanswered }

/// The result of entering a code.
enum CodeEntry { confirmed, refused, unconfirmed }

/// Keeps this browser's current person and runs one form call at a time.
///
/// Only an answer of [SessionApi.currentPerson] ever becomes [SignedIn].
final class ConsoleSession extends ChangeNotifier {
  ConsoleSession(this._api);
  final SessionApi _api;
  Identity _identity = const CheckingIdentity();
  int _listEpoch = 0;
  bool _submitting = false;
  bool _disposed = false;

  /// Rises when an entry or sign-out makes older identity reads obsolete.
  int _generation = 0;

  /// The last change to the sign-in metadata, so that changes never overlap.
  Future<void> _metadata = Future.value();

  /// The running code entry, which a sign-out must wait for.
  Future<void>? _entry;

  /// The person, or why there is none.
  Identity get identity => _identity;

  /// Changes when the lists must drop everything they remember.
  int get listEpoch => _listEpoch;

  /// Whether a form call or a sign-out is still running.
  bool get busy => _submitting || _identity is SigningOut;

  /// Restores this browser's session once, when the console opens.
  Future<void> start() async {
    final generation = _generation;
    try {
      await _changeMetadata(_api.restore);
    } catch (_) {
      // The cookie decides who this is, so blocked storage changes nothing.
    }
    await _read(generation);
  }

  /// Asks the server again who this is.
  Future<void> check() async {
    if (busy) return;
    _show(const CheckingIdentity());
    await _read(++_generation);
  }

  /// Asks the server whether the person on the lists is still signed in.
  ///
  /// Throws what the server answers when they are not. Another person's session
  /// replaces the one that the lists belong to.
  Future<void> recheck() async {
    final generation = _generation;
    final person = await _api.currentPerson();
    if (generation != _generation) return;
    if (_identity case SignedIn(person: final old) when old.id != person.id) {
      _generation++;
      _listEpoch++;
    }
    _show(SignedIn(person));
  }

  /// Starts both lists again after a reply showed that the rights changed.
  ///
  /// [epoch] is the [listEpoch] of the lists that got the reply, so lists that
  /// were already replaced change nothing. The new lists do not wait for the
  /// server to confirm the person, and a lost answer leaves them running.
  Future<void> replaceLists(int epoch) async {
    if (epoch != _listEpoch || _identity is! SignedIn) return;
    final generation = ++_generation;
    _listEpoch++;
    _show(_identity);
    try {
      await recheck();
    } catch (error) {
      if (generation != _generation) return;
      if (consoleStop(error) case final reason?) stop(reason);
    }
  }

  /// Forgets the person at once because the server stopped answering them.
  void stop(ConsoleStop reason) {
    if (reason == ConsoleStop.replaced || _identity is! SignedIn) return;
    _generation++;
    _listEpoch++;
    if (reason == ConsoleStop.ended) unawaited(_clearMetadata());
    _show(
      reason == ConsoleStop.ended
          ? const SignedOut(confirmed: true)
          : const AccessRefused(),
    );
  }

  /// Asks for a sign-in code, or returns `null` while [busy].
  Future<CodeRequest?> requestCode(String address) =>
      _request(() => _api.requestCode(address));

  /// Asks for a first-admin code, or returns `null` while [busy].
  Future<CodeRequest?> requestFirstAdminCode(String token, String address) =>
      _request(() => _api.requestFirstAdminCode(token, address));

  /// Signs in as [address], or returns `null` while [busy].
  Future<CodeEntry?> signIn(String address, String code) =>
      _enter(() => _api.signIn(address, code), address);

  /// Becomes the first admin, or returns `null` while [busy].
  Future<CodeEntry?> claim(String token, String address, String code) =>
      _enter(() => _api.claim(token, address, code), address, admin: true);

  /// Forgets the person at once and ends this browser's session once.
  Future<void> signOut() async {
    if (_identity is! SignedIn) return;
    _generation++;
    _listEpoch++;
    _show(const SigningOut());
    await _entry;
    var confirmed = false;
    try {
      await _api.signOutDevice();
      confirmed = true;
    } on ServerpodClientUnauthorized {
      confirmed = true;
    } catch (_) {
      // The session may still work, and only the reader can try again.
    }
    await _clearMetadata();
    _show(
      confirmed ? const SignedOut(confirmed: true) : const SignOutUnconfirmed(),
    );
  }

  Future<void> _read(int generation) async {
    Identity answer;
    try {
      answer = SignedIn(await _api.currentPerson());
    } on ServerpodClientUnauthorized {
      if (generation != _generation) return;
      await _clearMetadata();
      answer = const SignedOut();
    } catch (error) {
      answer = consoleStop(error) == ConsoleStop.refused
          ? const AccessRefused()
          : const UnknownIdentity();
    }
    if (generation == _generation) _show(answer);
  }

  Future<CodeRequest?> _request(Future<void> Function() call) async {
    if (busy) return null;
    _setSubmitting(true);
    try {
      await call();
      return CodeRequest.acknowledged;
    } on SignInRefusedException {
      return CodeRequest.tokenRefused;
    } on PeopleException catch (error) {
      return error.reason == PeopleRefusal.invalidEmail
          ? CodeRequest.addressRefused
          : CodeRequest.unanswered;
    } catch (_) {
      return CodeRequest.unanswered;
    } finally {
      _setSubmitting(false);
    }
  }

  Future<CodeEntry?> _enter(
    Future<AuthSuccess> Function() exchange,
    String address, {
    bool admin = false,
  }) async {
    if (busy) return null;
    final finished = Completer<void>();
    _entry = finished.future;
    _setSubmitting(true);
    try {
      final AuthSuccess result;
      try {
        result = await exchange();
      } on SignInRefusedException {
        // A late refusal also clears the cookie of an older session.
        if (_identity is SignedIn || _identity is CheckingIdentity) {
          unawaited(_read(++_generation));
        }
        return CodeEntry.refused;
      } on PeopleException {
        return CodeEntry.refused;
      } catch (_) {
        // The server may have accepted the code before the reply was lost.
        return await _finishEntry(null);
      }
      _generation++;
      // The browser may already hold the new person's cookie.
      if (_identity is SignedIn) _show(const CheckingIdentity());
      return await _finishEntry(await _confirm(result, address, admin));
    } finally {
      _entry = null;
      _setSubmitting(false);
      finished.complete();
    }
  }

  /// Returns the person behind an accepted code, if the server confirms them.
  Future<CurrentPerson?> _confirm(
    AuthSuccess result,
    String address,
    bool admin,
  ) async {
    try {
      await _changeMetadata(() => _api.store(result));
    } on StateError {
      // The reply carried a session secret instead of setting a cookie.
      return null;
    } catch (_) {
      // Blocked storage loses only the metadata. The cookie still decides.
    }
    try {
      final person = await _api.currentPerson();
      final same = person.email == address.trim().toLowerCase();
      return same && (!admin || person.role == PersonRole.admin)
          ? person
          : null;
    } catch (_) {
      return null;
    }
  }

  /// Shows [person] on fresh lists, or nobody when the entry is unconfirmed.
  Future<CodeEntry> _finishEntry(CurrentPerson? person) async {
    _generation++;
    if (person == null) await _clearMetadata();
    // A sign-out that waits for this entry decides what to show.
    if (_identity is! SigningOut) {
      _listEpoch++;
      _show(person == null ? const UnknownIdentity() : SignedIn(person));
    }
    return person == null ? CodeEntry.unconfirmed : CodeEntry.confirmed;
  }

  Future<void> _changeMetadata(Future<void> Function() change) {
    final done = _metadata.then((_) => change());
    _metadata = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<void> _clearMetadata() async {
    try {
      await _changeMetadata(() => _api.store(null));
    } catch (_) {
      // The metadata never proves a person, so what is left is harmless.
    }
  }

  void _setSubmitting(bool value) {
    _submitting = value;
    if (!_disposed) notifyListeners();
  }

  void _show(Identity identity) {
    _identity = identity;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
