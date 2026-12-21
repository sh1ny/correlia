import 'package:grpc/grpc.dart';

// The stock server stops while answering. Dart's HTTP/2 transport can surface
// that close as UNKNOWN rather than UNAVAILABLE. Do not forgive an application
// error carrying trailers or an unrelated UNKNOWN status.
bool controllerAnswerLost(GrpcError error) =>
    error.code == StatusCode.unavailable ||
    (error.code == StatusCode.unknown &&
        (error.trailers?.isEmpty ?? true) &&
        (error.message?.startsWith(
              'HTTP/2 error: Connection error: Connection is being forcefully terminated.',
            ) ??
            false));
