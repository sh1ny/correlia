import 'package:flutter/material.dart';

import 'console_foundation.dart';
import 'console_session.dart';

const _fullAddress = 'Enter a full email address.';
const _sixDigits = 'The code has six digits.';
const _refusedCode = 'This code did not work. Ask for a new one.';
const _pasteToken = 'Paste the token from the server log.';
const _refusedToken = 'This token is wrong, or somebody has already used it.';
const _noAnswer =
    'Correlia did not confirm the request. Try again in a moment.';

final _addressShape = RegExp(r'^[^\s@]+@[^\s@.]+(\.[^\s@.]+)+$');
final _codeShape = RegExp(r'^[0-9]{6}$');
final _space = RegExp(r'\s');

/// The server accepts and stores addresses up to this length.
const _longestAddress = 254;

/// The length of the setup token in the server log.
const _tokenLength = 43;

/// The two pages that end in an emailed code.
enum SignInForm {
  signIn('Sign in'),
  firstAdmin('Create the first admin');

  const SignInForm(this.title);

  /// The heading of the first step.
  final String title;
}

/// A page outside the lists that takes an address and then the emailed code.
///
/// What the reader types stays in this widget and goes with it.
final class SignInPage extends StatefulWidget {
  const SignInPage({
    super.key,
    required this.form,
    required this.session,
    required this.onEntered,
    required this.onCheck,
    required this.onSignIn,
  });

  final SignInForm form;
  final ConsoleSession session;

  /// Called once the server confirmed the submitted person.
  final VoidCallback onEntered;

  /// Leaves for the lists to find out whether an unconfirmed entry worked.
  final VoidCallback onCheck;

  /// Opens the ordinary sign-in page.
  final VoidCallback onSignIn;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

enum _Step { details, code, unconfirmed }

enum _Field { token, address, code, form }

final class _SignInPageState extends State<SignInPage> {
  final _token = TextEditingController();
  final _address = TextEditingController();
  final _code = TextEditingController();
  final _focus = {for (final field in _Field.values) field: FocusNode()};
  final _keys = <_Field, Key>{};
  final _headingFocus = FocusNode();
  final _tokenScroll = ScrollController();
  var _step = _Step.details;
  (_Field, String)? _error;

  bool get _firstAdmin => widget.form == SignInForm.firstAdmin;

  @override
  void initState() {
    super.initState();
    _focus[_Field.token]!.addListener(_showTokenStart);
    _focusLater(_focus[_firstAdmin ? _Field.token : _Field.address]!);
  }

  @override
  void dispose() {
    for (final field in [_token, _address, _code]) {
      field.dispose();
    }
    for (final node in [..._focus.values, _headingFocus]) {
      node.dispose();
    }
    _tokenScroll.dispose();
    super.dispose();
  }

  /// Shows how the token begins again once the reader leaves its field.
  void _showTokenStart() {
    if (!_focus[_Field.token]!.hasFocus && _tokenScroll.hasClients) {
      _tokenScroll.jumpTo(0);
    }
  }

  void _focusLater(FocusNode node) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) node.requestFocus();
      });

  void _fail(_Field field, String message) {
    // A rejection can refocus the same input before its queued blur runs, so
    // replace that input. Before a server call, clear focus so disabling the
    // button cannot focus a read-only field.
    setState(() {
      _error = (field, message);
      _keys[field] = UniqueKey();
    });
    _focusLater(_focus[field]!);
  }

  void _open(_Step step, FocusNode focus) {
    setState(() {
      _step = step;
      _error = null;
      _code.clear();
    });
    _focusLater(focus);
  }

  Future<void> _requestCode() async {
    if (widget.session.busy) return;
    final token = _token.text.trim();
    final address = _address.text.trim();
    if (_firstAdmin && token.isEmpty) return _fail(_Field.token, _pasteToken);
    if (token.length > _tokenLength) return _fail(_Field.token, _refusedToken);
    if (address.length > _longestAddress || !_addressShape.hasMatch(address)) {
      return _fail(_Field.address, _fullAddress);
    }
    // Disabling the button would return focus to the last field, which would
    // then compete with a refused one for the next keystroke.
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await (_firstAdmin
        ? widget.session.requestFirstAdminCode(token, address)
        : widget.session.requestCode(address));
    if (!mounted) return;
    switch (result) {
      case CodeRequest.acknowledged:
        _open(_Step.code, _focus[_Field.code]!);
      case CodeRequest.tokenRefused when _firstAdmin:
        _fail(_Field.token, _refusedToken);
      case CodeRequest.addressRefused:
        _fail(_Field.address, _fullAddress);
      case CodeRequest.tokenRefused || CodeRequest.unanswered:
        _fail(_Field.form, _noAnswer);
      case null:
        break;
    }
  }

  Future<void> _enterCode() async {
    if (widget.session.busy) return;
    final code = _code.text.replaceAll(_space, '');
    if (!_codeShape.hasMatch(code)) return _fail(_Field.code, _sixDigits);
    final address = _address.text.trim();
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await (_firstAdmin
        ? widget.session.claim(_token.text.trim(), address, code)
        : widget.session.signIn(address, code));
    if (!mounted) return;
    switch (result) {
      case CodeEntry.confirmed:
        widget.onEntered();
      case CodeEntry.refused:
        _fail(_Field.code, _refusedCode);
      case CodeEntry.unconfirmed:
        _token.clear();
        _open(_Step.unconfirmed, _headingFocus);
      case null:
        break;
    }
  }

  void _back() {
    if (widget.session.busy) return;
    _open(_Step.details, _focus[_Field.address]!);
  }

  void _startAgain() => _open(
    _Step.details,
    _focus[_firstAdmin ? _Field.token : _Field.address]!,
  );

  @override
  Widget build(BuildContext context) => Title(
    title: '${widget.form.title} · Correlia',
    color: ConsoleColors.of(context).shell,
    child: ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) => _Card(
        maxWidth: _firstAdmin ? 440 : 400,
        children: switch (_step) {
          _Step.details => _details(widget.session.busy),
          _Step.code => _codeEntry(widget.session.busy),
          _Step.unconfirmed => _unconfirmed(),
        },
      ),
    ),
  );

  List<Widget> _details(bool busy) => [
    _Heading(widget.form.title),
    if (_firstAdmin) ...[
      const Text(
        'Use this page if your Correlia has no admin yet. Copy the latest setup token from the server log. The token works once.',
      ),
      _field(
        _Field.token,
        'Token from the server log',
        _token,
        busy,
        _requestCode,
        style: const TextStyle(fontFamily: 'Atkinson Hyperlegible Mono'),
        scrollController: _tokenScroll,
      ),
    ],
    _field(
      _Field.address,
      _firstAdmin ? 'Your email address' : 'Email address',
      _address,
      busy,
      _requestCode,
      keyboardType: TextInputType.emailAddress,
      autofillHint: AutofillHints.email,
    ),
    ?_formError(),
    _PrimaryButton('Send me a code', busy: busy, onPressed: _requestCode),
    if (_firstAdmin)
      _LinkNote(
        'Is there an admin already? ',
        link: 'Sign in',
        onPressed: widget.onSignIn,
      )
    else
      const _Note(
        'Only invited people can sign in. An admin of your Correlia can invite you.',
      ),
  ];

  List<Widget> _codeEntry(bool busy) {
    final address = _address.text.trim();
    return [
      const _Heading('Enter the code'),
      Text(
        _firstAdmin
            ? 'Check $address for a six-digit code. It works for 10 minutes. When you enter it, you become the admin and the token stops working.'
            : 'If $address is invited, check its inbox for a six-digit code. It works for 10 minutes.',
      ),
      _field(
        _Field.code,
        'Code',
        _code,
        busy,
        _enterCode,
        keyboardType: TextInputType.number,
        autofillHint: AutofillHints.oneTimeCode,
        style: _firstAdmin
            ? null
            : const TextStyle(fontSize: 20, height: 1, letterSpacing: 4),
        height: _firstAdmin ? null : 44,
      ),
      ?_formError(),
      _PrimaryButton(
        _firstAdmin ? 'Create the admin' : 'Sign in',
        busy: busy,
        onPressed: _enterCode,
      ),
      _QuietButton('Use another address', busy: busy, onPressed: _back),
      if (_firstAdmin)
        const _Note(
          'No mail? Check the mail settings on the server. If Correlia restarted, copy the latest setup token from the server log.',
        ),
    ];
  }

  List<Widget> _unconfirmed() => [
    _Heading('Not confirmed', focusNode: _headingFocus),
    Text(
      _firstAdmin
          ? 'Correlia did not confirm the new admin. It may still have worked, and then the token no longer works. Open Incidents to see who is signed in.'
          : 'Correlia did not confirm that you are signed in. It may still have worked. Open Incidents to see who is signed in.',
    ),
    _PrimaryButton('Open Incidents', busy: false, onPressed: widget.onCheck),
    if (_firstAdmin)
      _LinkNote(
        'Is nobody signed in there? Try to ',
        link: 'sign in',
        after: ' with your email address before you use a token again.',
        onPressed: widget.onSignIn,
      ),
    _QuietButton('Start again', busy: false, onPressed: _startAgain),
  ];

  Widget? _formError() => switch (_error) {
    (_Field.form, final message) => _ErrorText(
      message,
      focusNode: _focus[_Field.form],
    ),
    _ => null,
  };

  Widget _field(
    _Field field,
    String label,
    TextEditingController controller,
    bool busy,
    VoidCallback onSubmitted, {
    TextInputType? keyboardType,
    String? autofillHint,
    TextStyle? style,
    double? height,
    ScrollController? scrollController,
  }) => _SignInField(
    key: _keys[field],
    label: label,
    controller: controller,
    focusNode: _focus[field]!,
    error: switch (_error) {
      (final failed, final message) when failed == field => message,
      _ => null,
    },
    busy: busy,
    onSubmitted: onSubmitted,
    keyboardType: keyboardType,
    // An empty list would turn autofill on, so the token passes none.
    autofillHints: autofillHint == null ? null : [autofillHint],
    style: style,
    height: height,
    scrollController: scrollController,
  );
}

/// The height of a field or button, larger on phones.
final class _ControlHeight extends InheritedWidget {
  const _ControlHeight(this.value, {required super.child});
  final double value;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControlHeight>()!.value;

  @override
  bool updateShouldNotify(_ControlHeight old) => value != old.value;
}

TextStyle _body(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium!;

TextStyle _small(BuildContext context) =>
    _body(context).copyWith(fontSize: 13, height: 18 / 13);

/// The centered card that holds one step.
final class _Card extends StatelessWidget {
  const _Card({required this.maxWidth, required this.children});
  final double maxWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Scaffold(
      backgroundColor: colors.ground,
      body: LayoutBuilder(
        builder: (context, constraints) => _ControlHeight(
          constraints.maxWidth <= 700 ? 44 : 32,
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 24,
                  ),
                  child: Container(
                    key: const ValueKey('sign-in-card'),
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.line),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(28),
                    child: DefaultTextStyle(
                      style: _body(context),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(bottom: 20),
                            child: Text(
                              'Correlia',
                              style: TextStyle(
                                fontSize: 18,
                                height: 20 / 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: children,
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
    );
  }
}

final class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.focusNode});
  final String text;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focusNode,
    canRequestFocus: focusNode != null,
    skipTraversal: true,
    child: Semantics(
      headingLevel: 1,
      liveRegion: focusNode != null,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 22,
          height: 28 / 22,
          fontWeight: FontWeight.w700,
        ),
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

/// A note with a link inside its sentence.
final class _LinkNote extends StatelessWidget {
  const _LinkNote(
    this.before, {
    required this.link,
    this.after = '',
    required this.onPressed,
  });
  final String before, link, after;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final style = _small(
      context,
    ).copyWith(color: ConsoleColors.of(context).muted);
    return Text.rich(
      TextSpan(
        text: before,
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            // The surrounding text already applies the reader's text size.
            child: MediaQuery.withNoTextScaling(
              child: Semantics(
                link: true,
                child: TextButton(
                  onPressed: onPressed,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.standard,
                    textStyle: _small(context),
                  ),
                  // The color alone would not mark a link in a sentence. A text
                  // underline would sit closer to the letters than drawn.
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: ConsoleColors.of(context).link,
                        ),
                      ),
                    ),
                    child: Text(link),
                  ),
                ),
              ),
            ),
          ),
          TextSpan(text: after),
        ],
      ),
      style: style,
    );
  }
}

final class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text, {this.focusNode});
  final String text;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focusNode,
    canRequestFocus: focusNode != null,
    skipTraversal: true,
    child: Semantics(
      container: true,
      liveRegion: true,
      child: Text(
        text,
        style: _small(
          context,
        ).copyWith(color: ConsoleColors.of(context).severity('critical')),
      ),
    ),
  );
}

/// A labelled field whose error, when present, is also its description.
final class _SignInField extends StatelessWidget {
  const _SignInField({
    super.key,
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.busy,
    required this.onSubmitted,
    required this.keyboardType,
    required this.autofillHints,
    required this.style,
    required this.height,
    required this.scrollController,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? error;

  /// Whether the page is sending the value, so that it cannot change.
  final bool busy;
  final VoidCallback onSubmitted;
  final TextInputType? keyboardType;
  final List<String>? autofillHints;
  final TextStyle? style;
  final double? height;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final text = _body(context).merge(style);
    final line = switch (error) {
      _? => colors.severity('critical'),
      null => busy ? colors.line : colors.lineStrong,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        ExcludeSemantics(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        ListenableBuilder(
          listenable: focusNode,
          builder: (context, field) => Container(
            constraints: BoxConstraints(
              minHeight: height ?? _ControlHeight.of(context),
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: busy ? colors.panel : colors.surface,
              borderRadius: BorderRadius.circular(6),
            ),
            foregroundDecoration: BoxDecoration(
              border: focusNode.hasFocus
                  ? Border.all(
                      color: colors.link,
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignCenter,
                    )
                  : Border.all(color: line),
              borderRadius: BorderRadius.circular(6),
            ),
            child: field,
          ),
          child: Semantics(
            label: label,
            hint: error,
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              scrollController: scrollController,
              readOnly: busy,
              selectAllOnFocus: false,
              style: text.copyWith(color: busy ? colors.muted : null),
              keyboardType: keyboardType,
              autofillHints: autofillHints,
              autocorrect: false,
              enableSuggestions: false,
              spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
              onSubmitted: (_) => onSubmitted(),
              decoration: InputDecoration(
                isDense: true,
                visualDensity: VisualDensity.standard,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical:
                      ((height ?? _ControlHeight.of(context)) -
                          text.fontSize! * text.height!) /
                      2,
                ),
              ),
            ),
          ),
        ),
        if (error case final message?) _ErrorText(message),
      ],
    );
  }
}

/// Dims a button while its page waits for an answer.
Widget _waiting(bool busy, Widget button) =>
    Opacity(opacity: busy ? .75 : 1, child: button);

final class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton(
    this.label, {
    required this.busy,
    required this.onPressed,
  });
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return _waiting(
      busy,
      FilledButton(
        onPressed: busy ? null : onPressed,
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.hovered)
                ? colors.actionHover
                : colors.action,
          ),
          foregroundColor: WidgetStatePropertyAll(colors.actionInk),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: _focusOutline(colors),
          minimumSize: WidgetStatePropertyAll(
            Size(0, _ControlHeight.of(context)),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: _buttonShape,
          textStyle: WidgetStatePropertyAll(consoleActionText(_body(context))),
          animationDuration: Duration.zero,
        ),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

final _buttonShape = WidgetStatePropertyAll<OutlinedBorder>(
  RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
);

/// The outline around a button that has keyboard focus.
WidgetStateProperty<BorderSide?> _focusOutline(ConsoleColors colors) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: colors.ink, width: 2, strokeAlign: 1)
          : null,
    );

final class _QuietButton extends StatelessWidget {
  const _QuietButton(
    this.label, {
    required this.busy,
    required this.onPressed,
  });
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Transform.translate(
      offset: const Offset(-8, 0),
      child: _waiting(
        busy,
        TextButton(
          onPressed: busy ? null : onPressed,
          style: TextButton.styleFrom(
            disabledForegroundColor: ConsoleColors.of(context).link,
            minimumSize: Size(0, _ControlHeight.of(context)),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            textStyle: consoleActionText(_body(context)),
          ).copyWith(side: _focusOutline(ConsoleColors.of(context))),
          child: Text(label),
        ),
      ),
    ),
  );
}
