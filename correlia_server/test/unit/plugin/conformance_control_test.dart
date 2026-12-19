import 'package:grpc/grpc.dart';
import 'package:test/test.dart';
import '../../plugin/conformance/controller_result.dart';

void main() {
  test('lost controller transport does not excuse a refusal', () {
    expect(controllerAnswerLost(const GrpcError.unavailable()), isTrue);
    expect(controllerAnswerLost(const GrpcError.unknown('refused')), isFalse);
    expect(controllerAnswerLost(const GrpcError.unimplemented()), isFalse);
    expect(
      controllerAnswerLost(
        const GrpcError.unknown(
          'HTTP/2 error: Connection error: Connection is being forcefully terminated. (errorCode: 10)',
        ),
      ),
      isTrue,
    );
  });
}
