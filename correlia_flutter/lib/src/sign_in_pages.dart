import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'browser_parts.dart';
import 'console_foundation.dart';

/// The calls the sign-in and first-admin pages make.
abstract interface class SignInApi {
  /// Asks for a sign-in code for [address].
  Future<void> requestCode(String address);

  /// Exchanges [code] for a session of [address].
  Future<SignedInPerson> enterCode(String address, String code);

  /// Asks for a first-admin code for [address] with the setup [token].
  Future<void> requestFirstAdminCode(String token, String address);

  /// Exchanges [code] for the first administrator's session.
  Future<SignedInPerson> enterFirstAdminCode(
    String token,
    String address,
    String code,
  );
}

/// Adapts the generated client to the sign-in pages.
final class ServerSignInApi implements SignInApi {
  const ServerSignInApi(this.client);

  /// The client for the current API address.
  final Client Function() client;

  @override
  Future<void> requestCode(String address) =>
      client().signIn.requestCode(address);

  @override
  Future<SignedInPerson> enterCode(String address, String code) =>
      client().signIn.enterCode(address, code);

  @override
  Future<void> requestFirstAdminCode(String token, String address) =>
      client().firstAdmin.requestCode(token, address);

  @override
  Future<SignedInPerson> enterFirstAdminCode(
    String token,
    String address,
    String code,
  ) => client().firstAdmin.enterCode(token, address, code);
}

const _fullAddress = 'Enter a full email address.';
const _sixDigits = 'The code has six digits.';
const _wrongCode =
    'This code is wrong or older than 10 minutes. Ask for a new one.';
const _noMail =
    'Correlia cannot send mail yet. The person who runs Correlia must set up sign-in mail.';
const _noAnswer = 'Correlia did not answer. Try again in a moment.';
const _pasteToken = 'Paste the token from the server log.';
const _badToken = 'This token is wrong, or somebody has already used it.';

final _addressShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final _codeShape = RegExp(r'^\d{6}$');
// 43 characters carry 258 bits of a 256-bit token, so the last one leaves
// its two low bits unset; the server refuses any other form.
final _tokenShape = RegExp(r'^fa1\.[A-Za-z0-9_-]{42}[AEIMQUYcgkosw048]$');
final _space = RegExp(r'\s');

/// What one call to the server came to.
sealed class _Outcome<T> {
  const _Outcome();
}

final class _Answered<T> extends _Outcome<T> {
  const _Answered(this.value);
  final T value;
}

/// The server refused the call with a stable code.
final class _Refused<T> extends _Outcome<T> {
  const _Refused(this.code);
  final String code;
}

/// No usable answer came: the server was unreachable or unavailable, or
/// the reply was lost.
final class _Unanswered<T> extends _Outcome<T> {
  const _Unanswered();
}

Future<_Outcome<T>> _attempt<T>(Future<T> Function() call) async {
  try {
    return _Answered(await call());
  } on AccessInputException catch (error) {
    return _Refused(error.code);
  } on Exception {
    return const _Unanswered();
  }
}

/// The page at `/sign-in`: an address, then the mailed code.
final class SignInPage extends StatefulWidget {
  const SignInPage({
    super.key,
    required this.api,
    required this.onEntered,
    required this.checkSignedIn,
    this.notice,
    this.onTyping,
  });

  final SignInApi api;

  /// Called with the person a code entry signed in.
  final ValueChanged<SignedInPerson> onEntered;

  /// Asks the server who is signed in after an entry whose reply was lost;
  /// true when a live session now opens the console.
  final Future<bool> Function() checkSignedIn;

  /// A note shown above the form, such as an unconfirmed sign-out.
  final String? notice;

  /// Told whether the person has started an entry: typed in a field or
  /// reached the code step. Such a tab stays on its step (D21).
  final ValueChanged<bool>? onTyping;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

/// The labels of the fields that take a typed secret.
const _secretLabels = {'Token from the server log', 'Code'};

final class _SignInPageState extends State<SignInPage> {
  final _address = TextEditingController();
  final _code = TextEditingController();
  final _addressFocus = FocusNode();
  final _codeFocus = FocusNode();
  final _errorFocus = FocusNode();
  var _codeStep = false;
  var _busy = false;
  var _sentTo = '';
  String? _addressError, _codeError, _formError;
  late final void Function() _stopLeaveWatch;

  @override
  void initState() {
    super.initState();
    _address.addListener(_report);
    _code.addListener(_report);
    _focusLater(_addressFocus);
    // A page the browser keeps for Back holds no typed code (SI27c).
    _stopLeaveWatch = watchPageLeave(_code.clear, _secretLabels);
  }

  void _report() => widget.onTyping?.call(
    _codeStep || _address.text.isNotEmpty || _code.text.isNotEmpty,
  );

  @override
  void dispose() {
    _stopLeaveWatch();
    _code.clear();
    _address.dispose();
    _code.dispose();
    _addressFocus.dispose();
    _codeFocus.dispose();
    _errorFocus.dispose();
    super.dispose();
  }

  void _focusLater(FocusNode node) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) node.requestFocus();
      });

  void _show({String? address, String? code, String? form, FocusNode? focus}) {
    setState(() {
      _addressError = address;
      _codeError = code;
      _formError = form;
    });
    if (focus != null) _focusLater(focus);
  }

  Future<void> _sendAddress() async {
    if (_busy) return;
    final address = _address.text.trim();
    if (!_addressShape.hasMatch(address)) {
      _show(address: _fullAddress, focus: _addressFocus);
      return;
    }
    setState(() => _busy = true);
    final outcome = await _attempt(() => widget.api.requestCode(address));
    if (!mounted) return;
    _busy = false;
    switch (outcome) {
      case _Answered():
        _code.clear();
        _sentTo = address;
        _codeStep = true;
        _report();
        _show(focus: _codeFocus);
      case _Refused(code: 'mail_not_configured'):
        _show(form: _noMail, focus: _errorFocus);
      case _Refused(code: 'invalid_input'):
        _show(address: _fullAddress, focus: _errorFocus);
      case _Refused() || _Unanswered():
        _show(form: _noAnswer, focus: _errorFocus);
    }
  }

  Future<void> _enter() async {
    if (_busy) return;
    final code = _code.text.replaceAll(_space, '');
    if (!_codeShape.hasMatch(code)) {
      _show(code: _sixDigits, focus: _codeFocus);
      return;
    }
    setState(() => _busy = true);
    final outcome = await _attempt(() => widget.api.enterCode(_sentTo, code));
    if (!mounted) return;
    _code.clear();
    switch (outcome) {
      case _Answered(:final value):
        _busy = false;
        _show();
        widget.onEntered(value);
      case _Refused():
        _busy = false;
        _show(code: _wrongCode, focus: _errorFocus);
      case _Unanswered():
        // The entry may have committed: ask who is signed in before saying
        // anything (operator-console CS7d).
        final signedIn = await widget.checkSignedIn();
        if (!mounted) return;
        _busy = false;
        signedIn ? _show() : _show(form: _noAnswer, focus: _errorFocus);
    }
  }

  void _otherAddress() {
    if (_busy) return;
    _code.clear();
    _codeStep = false;
    _report();
    _show(focus: _addressFocus);
  }

  @override
  Widget build(BuildContext context) => _SignInFrame(
    maxWidth: 400,
    notice: widget.notice,
    children: _codeStep
        ? [
            const _Heading('Enter the code'),
            Text(
              'If $_sentTo is invited, a six-digit code is on its way. It works for 10 minutes.',
            ),
            _CodeField(
              controller: _code,
              focusNode: _codeFocus,
              error: _codeError,
              errorFocus: _errorFocus,
              onSubmitted: _enter,
            ),
            _FormError(_formError, focusNode: _errorFocus),
            _PrimaryButton('Sign in', onPressed: _enter),
            _QuietButton('Use another address', onPressed: _otherAddress),
          ]
        : [
            const _Heading('Sign in'),
            _SignInField(
              label: 'Email address',
              controller: _address,
              focusNode: _addressFocus,
              error: _addressError,
              errorFocus: _errorFocus,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onSubmitted: _sendAddress,
            ),
            _FormError(_formError, focusNode: _errorFocus),
            _PrimaryButton('Send me a code', onPressed: _sendAddress),
            const _Note(
              'Only invited people can sign in. An admin of your Correlia sends invitations.',
            ),
          ],
  );
}

/// The page at `/first-admin`: the setup token and an address, then the
/// mailed code.
final class FirstAdminPage extends StatefulWidget {
  const FirstAdminPage({
    super.key,
    required this.api,
    required this.onEntered,
    required this.checkSignedIn,
    required this.onOpenSignIn,
    this.onTyping,
  });

  final SignInApi api;

  /// Called with the first admin once the claim signed them in.
  final ValueChanged<SignedInPerson> onEntered;

  /// As [SignInPage.checkSignedIn].
  final Future<bool> Function() checkSignedIn;

  /// Opens `/sign-in`.
  final VoidCallback onOpenSignIn;

  /// Told whether the person has started an entry, as
  /// [SignInPage.onTyping].
  final ValueChanged<bool>? onTyping;

  @override
  State<FirstAdminPage> createState() => _FirstAdminPageState();
}

final class _FirstAdminPageState extends State<FirstAdminPage> {
  // The token stays in this controller, and nowhere else, from its step
  // until the claim succeeds, the token is refused or the page goes (D21).
  final _token = TextEditingController();
  final _address = TextEditingController();
  final _code = TextEditingController();
  final _tokenFocus = FocusNode();
  final _addressFocus = FocusNode();
  final _codeFocus = FocusNode();
  final _errorFocus = FocusNode();
  var _codeStep = false;
  var _busy = false;

  /// Raised each time the page is left, so a reply that arrives after it
  /// does not bring back the step it cleared.
  var _leaves = 0;
  String? _tokenError, _addressError, _codeError, _formError;
  late final void Function() _stopLeaveWatch;

  @override
  void initState() {
    super.initState();
    for (final field in [_token, _address, _code]) {
      field.addListener(_report);
    }
    _focusLater(_tokenFocus);
    _stopLeaveWatch = watchPageLeave(_leave, _secretLabels);
  }

  /// Empties the token and code when the page is left, so a page the
  /// browser keeps for Back holds neither (SI27c). The code step needs the
  /// token, so the page starts again at the token step.
  void _leave() {
    _leaves++;
    _token.clear();
    _code.clear();
    if (!mounted) return;
    setState(() {
      _codeStep = false;
      _tokenError = _addressError = _codeError = _formError = null;
    });
    _report();
  }

  void _report() => widget.onTyping?.call(
    _codeStep ||
        _token.text.isNotEmpty ||
        _address.text.isNotEmpty ||
        _code.text.isNotEmpty,
  );

  @override
  void dispose() {
    _stopLeaveWatch();
    _token.clear();
    _code.clear();
    _token.dispose();
    _address.dispose();
    _code.dispose();
    _tokenFocus.dispose();
    _addressFocus.dispose();
    _codeFocus.dispose();
    _errorFocus.dispose();
    super.dispose();
  }

  void _focusLater(FocusNode node) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) node.requestFocus();
      });

  void _show({
    String? token,
    String? address,
    String? code,
    String? form,
    FocusNode? focus,
  }) {
    setState(() {
      _tokenError = token;
      _addressError = address;
      _codeError = code;
      _formError = form;
    });
    if (focus != null) _focusLater(focus);
  }

  void _refuseToken({bool clearAddress = false}) {
    _token.clear();
    if (clearAddress) _address.clear();
    _codeStep = false;
    _report();
    _show(token: _badToken, focus: _errorFocus);
  }

  Future<void> _sendToken() async {
    if (_busy) return;
    final token = _token.text.trim();
    final address = _address.text.trim();
    if (token.isEmpty) {
      _show(token: _pasteToken, focus: _tokenFocus);
      return;
    }
    if (!_tokenShape.hasMatch(token)) {
      _refuseToken();
      return;
    }
    if (!_addressShape.hasMatch(address)) {
      _show(address: _fullAddress, focus: _addressFocus);
      return;
    }
    setState(() => _busy = true);
    final leaves = _leaves;
    final outcome = await _attempt(
      () => widget.api.requestFirstAdminCode(token, address),
    );
    if (!mounted) return;
    if (leaves != _leaves) {
      setState(() => _busy = false);
      return;
    }
    _busy = false;
    switch (outcome) {
      case _Answered():
        _code.clear();
        _codeStep = true;
        _report();
        _show(focus: _codeFocus);
      case _Refused(code: 'token_refused'):
        _refuseToken();
      case _Refused(code: 'mail_not_configured'):
        _show(form: _noMail, focus: _errorFocus);
      case _Refused(code: 'invalid_input'):
        _show(address: _fullAddress, focus: _errorFocus);
      case _Refused() || _Unanswered():
        _show(form: _noAnswer, focus: _errorFocus);
    }
  }

  Future<void> _enter() async {
    if (_busy) return;
    final code = _code.text.replaceAll(_space, '');
    if (!_codeShape.hasMatch(code)) {
      _show(code: _sixDigits, focus: _codeFocus);
      return;
    }
    setState(() => _busy = true);
    final outcome = await _attempt(
      () => widget.api.enterFirstAdminCode(
        _token.text.trim(),
        _address.text.trim(),
        code,
      ),
    );
    if (!mounted) return;
    _code.clear();
    switch (outcome) {
      case _Answered(:final value):
        _busy = false;
        _token.clear();
        _show();
        widget.onEntered(value);
      case _Refused(code: 'token_refused'):
        _busy = false;
        _refuseToken(clearAddress: true);
      case _Refused():
        _busy = false;
        _show(code: _wrongCode, focus: _errorFocus);
      case _Unanswered():
        // The claim may have committed: ask who is signed in first, and
        // keep the token for a new entry when nobody is (D21, CS7c).
        final signedIn = await widget.checkSignedIn();
        if (!mounted) return;
        _busy = false;
        if (signedIn) {
          _token.clear();
          _show();
        } else {
          _show(form: _noAnswer, focus: _errorFocus);
        }
    }
  }

  void _otherAddress() {
    if (_busy) return;
    _code.clear();
    _codeStep = false;
    _report();
    _show(focus: _tokenFocus);
  }

  @override
  Widget build(BuildContext context) => _SignInFrame(
    maxWidth: 440,
    children: _codeStep
        ? [
            const _Heading('Enter the code'),
            Text(
              'A six-digit code is on its way to ${_address.text.trim()}. It works for 10 minutes. When you enter it, you become the admin and the token stops working.',
            ),
            _CodeField(
              controller: _code,
              focusNode: _codeFocus,
              error: _codeError,
              errorFocus: _errorFocus,
              onSubmitted: _enter,
              large: false,
            ),
            _FormError(_formError, focusNode: _errorFocus),
            _PrimaryButton('Create the admin', onPressed: _enter),
            _QuietButton('Use another address', onPressed: _otherAddress),
            const _Note(
              'No mail? Check the mail settings on the server. The token still works.',
            ),
          ]
        : [
            const _Heading('Create the first admin'),
            const Text(
              'This Correlia has no admin yet. On its first start it wrote a token to the server log. The token works once.',
            ),
            _SignInField(
              label: 'Token from the server log',
              controller: _token,
              focusNode: _tokenFocus,
              error: _tokenError,
              errorFocus: _errorFocus,
              readOnly: _busy,
              autofillHints: const [],
              onSubmitted: _sendToken,
            ),
            _SignInField(
              label: 'Your email address',
              controller: _address,
              focusNode: _addressFocus,
              error: _addressError,
              errorFocus: _errorFocus,
              readOnly: _busy,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onSubmitted: _sendToken,
            ),
            _FormError(_formError, focusNode: _errorFocus),
            _PrimaryButton('Send me a code', onPressed: _sendToken),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const _Note('Is there an admin already?'),
                Semantics(
                  link: true,
                  child: TextButton(
                    onPressed: widget.onOpenSignIn,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: Size(0, _control(context)),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      // A link inside a sentence is underlined, so its
                      // colour is not the only thing that marks it.
                      textStyle: _small(context).copyWith(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    child: const Text('Sign in'),
                  ),
                ),
              ],
            ),
          ],
  );
}

/// The height of a field or button: larger on phones.
double _control(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_ControlHeight>()?.value ?? 32;

/// The control height the frame chose for its width.
final class _ControlHeight extends InheritedWidget {
  const _ControlHeight({required this.value, required super.child});
  final double value;

  @override
  bool updateShouldNotify(_ControlHeight oldWidget) => value != oldWidget.value;
}

TextStyle _small(BuildContext context) => Theme.of(
  context,
).textTheme.bodyMedium!.copyWith(fontSize: 13, height: 18 / 13);

/// The centered card both pages stand in, outside the console frame.
final class _SignInFrame extends StatelessWidget {
  const _SignInFrame({
    required this.maxWidth,
    required this.children,
    this.notice,
  });

  final double maxWidth;
  final List<Widget> children;
  final String? notice;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final body = Theme.of(context).textTheme.bodyMedium!;
    return Scaffold(
      backgroundColor: colors.ground,
      body: LayoutBuilder(
        builder: (context, constraints) => _ControlHeight(
          value: constraints.maxWidth < 700 ? 44 : 32,
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 24,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: DecoratedBox(
                      key: const ValueKey('sign-in-card'),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        border: Border.all(color: colors.line),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: DefaultTextStyle(
                          style: body,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Correlia',
                                style: body.copyWith(
                                  fontSize: 18,
                                  height: 24 / 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 20),
                              if (notice case final text?) ...[
                                _Notice(text),
                                const SizedBox(height: 16),
                              ],
                              for (final (index, child) in children.indexed)
                                if (child is! _FormError || child.text != null)
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: index == 0 ? 0 : 12,
                                    ),
                                    child: child,
                                  ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    headingLevel: 1,
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontSize: 22,
        height: 28 / 22,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

final class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: _small(context).copyWith(color: ConsoleColors.of(context).muted),
  );
}

/// A note above the form, in the warning colors.
final class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.warnGround,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: ConsoleWarning(color: colors.warnInk),
              ),
              Expanded(
                child: Text(text, style: TextStyle(color: colors.warnInk)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An error that names no single field, announced and focusable.
final class _FormError extends StatelessWidget {
  const _FormError(this.text, {required this.focusNode});
  final String? text;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) => switch (text) {
    final message? => _ErrorText(message, focusNode: focusNode),
    null => const SizedBox.shrink(),
  };
}

final class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text, {required this.focusNode});
  final String text;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Focus(
      focusNode: focusNode,
      skipTraversal: true,
      child: Text(
        text,
        style: _small(
          context,
        ).copyWith(color: ConsoleColors.of(context).critical),
      ),
    ),
  );
}

/// A labelled field whose error, when present, is its description.
final class _SignInField extends StatelessWidget {
  const _SignInField({
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.errorFocus,
    required this.autofillHints,
    required this.onSubmitted,
    this.keyboardType,
    this.inputFormatters,
    this.style,
    this.height,
    this.readOnly = false,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode focusNode, errorFocus;
  final String? error;
  final List<String> autofillHints;
  final VoidCallback onSubmitted;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextStyle? style;
  final double? height;

  /// True while the page sends the field's value: it cannot change then.
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final body = Theme.of(context).textTheme.bodyMedium!;
    final text = body.merge(style);
    final line = text.fontSize! * text.height!;
    final control = height ?? _control(context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: color, width: width),
        );
    final invalid = error != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Text(label, style: body.copyWith(fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 4),
        _FreshInput(
          controller: controller,
          focusNode: focusNode,
          builder: (key) => Semantics(
            key: key,
            label: label,
            hint: error,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              readOnly: readOnly,
              style: text,
              keyboardType: keyboardType,
              autofillHints: autofillHints,
              autocorrect: false,
              enableSuggestions: false,
              spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
              inputFormatters: inputFormatters,
              onSubmitted: (_) => onSubmitted(),
              decoration: InputDecoration(
                isDense: true,
                // The padding below sets the height; a compact desktop
                // density would shrink it and leave the outline short.
                visualDensity: VisualDensity.standard,
                filled: true,
                fillColor: colors.surface,
                constraints: BoxConstraints(minHeight: control),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: ((control - line) / 2).clamp(4, 20),
                ),
                enabledBorder: border(
                  invalid ? colors.critical : colors.lineStrong,
                ),
                focusedBorder: border(
                  invalid ? colors.critical : colors.link,
                  2,
                ),
                border: border(colors.lineStrong),
              ),
            ),
          ),
        ),
        if (error case final message?) ...[
          const SizedBox(height: 4),
          _ErrorText(message, focusNode: errorFocus),
        ],
      ],
    );
  }
}

/// Gives a field a new input element once its text is cleared while it is
/// not focused.
///
/// Flutter web writes a field's text into its DOM input only while the
/// field is being edited. A field cleared without focus, after a refused
/// code or token, would keep the old text in the page's input element.
final class _FreshInput extends StatefulWidget {
  const _FreshInput({
    required this.controller,
    required this.focusNode,
    required this.builder,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final Widget Function(Key key) builder;

  @override
  State<_FreshInput> createState() => _FreshInputState();
}

final class _FreshInputState extends State<_FreshInput> {
  var _key = UniqueKey();
  late var _empty = widget.controller.text.isEmpty;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(_FreshInput old) {
    super.didUpdateWidget(old);
    if (identical(old.controller, widget.controller)) return;
    old.controller.removeListener(_changed);
    widget.controller.addListener(_changed);
    _empty = widget.controller.text.isEmpty;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final empty = widget.controller.text.isEmpty;
    final cleared = empty && !_empty;
    _empty = empty;
    if (cleared && mounted && !widget.focusNode.hasFocus) {
      setState(() => _key = UniqueKey());
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(_key);
}

/// The six-digit code field: digits and one-time-code autofill, with large
/// text when [large] (sign-in) or as a plain field (first-admin).
final class _CodeField extends StatelessWidget {
  const _CodeField({
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.errorFocus,
    required this.onSubmitted,
    this.large = true,
  });

  final TextEditingController controller;
  final FocusNode focusNode, errorFocus;
  final String? error;
  final VoidCallback onSubmitted;

  /// Whether the field shows 20 px text in a 44 px control.
  final bool large;

  @override
  Widget build(BuildContext context) {
    keepCodeHints('Code');
    return _SignInField(
      label: 'Code',
      controller: controller,
      focusNode: focusNode,
      error: error,
      errorFocus: errorFocus,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[0-9 ]')),
        LengthLimitingTextInputFormatter(7),
      ],
      style: large
          ? const TextStyle(fontSize: 20, height: 28 / 20, letterSpacing: 4)
          : null,
      height: large ? 44 : null,
      onSubmitted: onSubmitted,
    );
  }
}

final class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton(this.label, {required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: colors.action,
        foregroundColor: colors.actionInk,
        minimumSize: Size(0, _control(context)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: consoleActionText(Theme.of(context).textTheme.bodyMedium!),
        animationDuration: Duration.zero,
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

final class _QuietButton extends StatelessWidget {
  const _QuietButton(this.label, {required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Transform.translate(
      offset: const Offset(-8, 0),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: Size(0, _control(context)),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          // A compact density would take 8 px off the control height.
          visualDensity: VisualDensity.standard,
          textStyle: consoleActionText(Theme.of(context).textTheme.bodyMedium!),
        ),
        child: Text(label),
      ),
    ),
  );
}
