import 'package:correlia_server/src/plugin/answer_rules.dart';
import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pb.dart'
    as v1;
import 'package:test/test.dart';

void main() {
  test('size wins over invalid fields and invalid limits', () {
    expect(
      validateMetadataAnswer(v1.GetMetadataResponse(name: 'x' * 65537)),
      AnswerRule.size,
    );
    expect(
      validateConfigureAnswer(
        v1.ConfigureResponse(
          accepted: true,
          errorClass: 'bad-class',
          configurationInfo: {'bad-key': 'x' * 65537}.entries,
        ),
      ),
      AnswerRule.size,
    );
    expect(
      validateConfigureAnswer(v1.ConfigureResponse(accepted: true)),
      AnswerRule.limits,
    );
    expect(
      validateHealthAnswer(v1.CheckHealthResponse(reason: 'é' * 128)),
      isNull,
    );
  });
  test('an in-place duplicate is distinguished from a missing result', () {
    final response = v1.DeliverResponse(
      results: [
        for (var i = 0; i < 2; i++)
          v1.EventResult(
            eventId: 'first',
            outcome: v1.DeliveryOutcome.DELIVERY_OUTCOME_ACKNOWLEDGED,
          ),
      ],
    );
    const ids = {'first': 1, 'second': 2};
    expect(validateDeliverAnswer(response, ids)?.rule, AnswerRule.duplicate);
    response.results.removeLast();
    expect(validateDeliverAnswer(response, ids)?.rule, AnswerRule.count);
  });
}
