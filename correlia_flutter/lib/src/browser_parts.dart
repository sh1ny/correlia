/// The browser pieces of the console session, with a memory stand-in on
/// platforms without a browser (tests).
library;

export 'browser_parts_memory.dart'
    if (dart.library.js_interop) 'browser_parts_web.dart';
