import 'dart:async';
import 'dart:js_interop';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import 'console_session.dart';

/// The endpoints whose calls carry no session handle: `whoAmI`, the
/// public sign-in calls and the first-admin claim (D21).
const _withoutHandle = {'me', 'signIn', 'firstAdmin'};

/// The browser's local storage, shared by every tab of the origin.
final class _WebStorage implements ConsoleStorage {
  web.Storage get _storage => web.window.localStorage;

  @override
  String? read(String key) => _storage.getItem(key);

  @override
  void write(String key, String value) => _storage.setItem(key, value);

  @override
  void remove(String key) => _storage.removeItem(key);

  @override
  List<String> keys() => [
    for (var i = 0; i < _storage.length; i++) ?_storage.key(i),
  ];

  @override
  Stream<String?> get changes => web.EventStreamProviders.storageEvent
      .forTarget(web.window)
      .map((event) => event.key);
}

/// The browser's shared storage for this origin.
ConsoleStorage browserStorage() => _WebStorage();

/// Calls [onResume] when the page becomes visible again or returns from
/// the back-forward cache.
void watchPageResume(void Function() onResume) {
  web.CustomEventProviders.visibilityChangeEvent.forTarget(web.document).listen(
    (_) {
      if (web.document.visibilityState == 'visible') onResume();
    },
  );
  web.EventStreamProviders.pageShowEvent.forTarget(web.window).listen((
    event,
  ) {
    if ((event as web.PageTransitionEvent).persisted) onResume();
  });
}

/// Calls [onLeave] when the page is hidden for navigation, and empties the
/// inputs of fields labelled in [secretLabels], so a page the back-forward
/// cache keeps holds no typed secret. Returns the function that stops it.
void Function() watchPageLeave(
  void Function() onLeave,
  Set<String> secretLabels,
) {
  final watch = web.EventStreamProviders.pageHideEvent
      .forTarget(web.window)
      .listen((_) {
        onLeave();
        final inputs = web.document.querySelectorAll('input');
        for (var i = 0; i < inputs.length; i++) {
          final input = inputs.item(i)! as web.HTMLInputElement;
          if (secretLabels.contains(input.getAttribute('aria-label'))) {
            input.value = '';
          }
        }
      });
  return () => unawaited(watch.cancel());
}

/// A credentialed browser client that adds the session's handle to every
/// person-rule call other than `whoAmI`, and lets a call made inside a zone
/// carrying [requestAbortZoneKey] be aborted.
final class _SessionClient extends BrowserClient {
  _SessionClient(this.handle) {
    withCredentials = true;
  }

  final String? Function() handle;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final segments = request.url.pathSegments;
    final endpoint = segments.length >= 2 ? segments[segments.length - 2] : '';
    final current = handle();
    if (current != null && !_withoutHandle.contains(endpoint)) {
      request.headers['correlia-session'] = current;
    }
    final abort = Zone.current[requestAbortZoneKey];
    if (abort is Future<void> && request is http.Request) {
      final abortable =
          http.AbortableRequest(
              request.method,
              request.url,
              abortTrigger: abort,
            )
            ..headers.addAll(request.headers)
            ..bodyBytes = request.bodyBytes;
      return super.send(abortable);
    }
    return super.send(request);
  }
}

/// An HTTP client for the console's API calls.
http.Client sessionHttpClient(String? Function() handle) =>
    _SessionClient(handle);

/// Fetches `/assets/assets/config.json` again, bypassing the cache; [abort]
/// cancels the request and the reading of its body.
Future<String> fetchConsoleConfig({required Future<void> abort}) async {
  final client = BrowserClient();
  try {
    final url = Uri.base.resolve(
      '/assets/assets/config.json?fresh=${DateTime.now().millisecondsSinceEpoch}',
    );
    final response = await http.Response.fromStream(
      await client.send(
        http.AbortableRequest('GET', url, abortTrigger: abort),
      ),
    );
    if (response.statusCode != 200) {
      throw http.ClientException('config ${response.statusCode}', url);
    }
    return response.body;
  } finally {
    client.close();
  }
}

final _codeLabels = <String>{};
web.MutationObserver? _codeHintWatcher;

/// Keeps `autocomplete="one-time-code"` and `inputmode="numeric"` on the
/// DOM input of every field labelled [label], so the browser can offer a
/// received code and a digit keyboard.
///
/// While the browser's accessibility tree is on, Flutter web rewrites a
/// field's input on every accessibility update and keeps such hints only
/// for email fields. A watcher on the document puts them back.
void keepCodeHints(String label) {
  if (!_codeLabels.add(label)) return;
  _applyCodeHints();
  _codeHintWatcher ??=
      web.MutationObserver(
        ((JSArray<web.MutationRecord> _, web.MutationObserver _) =>
                _applyCodeHints())
            .toJS,
      )..observe(
        web.document.documentElement!,
        web.MutationObserverInit(
          subtree: true,
          childList: true,
          attributes: true,
          attributeFilter: [
            for (final name in ['autocomplete', 'inputmode', 'aria-label'])
              name.toJS,
          ].toJS,
        ),
      );
}

void _applyCodeHints() {
  final inputs = web.document.querySelectorAll('input');
  for (var i = 0; i < inputs.length; i++) {
    final input = inputs.item(i)! as web.Element;
    if (!_codeLabels.contains(input.getAttribute('aria-label'))) continue;
    // Only a changed value is written, so the watcher does not wake itself.
    if (input.getAttribute('autocomplete') != 'one-time-code') {
      input.setAttribute('autocomplete', 'one-time-code');
    }
    if (input.getAttribute('inputmode') != 'numeric') {
      input.setAttribute('inputmode', 'numeric');
    }
  }
}
