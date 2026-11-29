import 'dart:convert';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/matcher/query_template.dart';
import 'package:test/test.dart';

import '../event/fixture.dart';

void main() {
  test('substitution_keeps_one_exact_operand', () {
    const instance = 'rtr"\\\n{{summary}}';
    final event = _event({'instance': instance, 'job': 'café'});
    final template = MatcherQueryTemplate.parse(
      r'up{instance!="node\x2d{{labels.instance}}", job="{{labels.job}}"} + 1',
    );
    expect(
      template.render(event),
      'up{instance!=${jsonEncode('node-$instance')}, job="café"} + 1',
    );
    expect(
      MatcherQueryTemplate.parse(r'up{job=~"x\.y"}').render(event),
      r'up{job=~"x\.y"}',
    );
  });

  test('exact_operand_preserves_each_quoted_label_name', () {
    final event = _event({'instance': 'node"one'});
    for (final labelName in [
      '"service.name"',
      "'service.name'",
      '`service.name`',
    ]) {
      final template = MatcherQueryTemplate.parse(
        'up{$labelName="{{labels.instance}}"}',
      );
      expect(template.render(event), 'up{$labelName="node\\"one"}');
    }
  });

  test('unsafe_template_rejected_and_missing_value_cannot_render', () {
    final invalid = [
      'up{instance="{{severity}}"}',
      'up{instance=~"{{labels.instance}}"}',
      'up{instance!~"{{labels.instance}}"}',
      "up{instance='{{labels.instance}}'}",
      'up{instance=`{{labels.instance}}`}',
      'up{"{{labels.instance}}"="node"}',
      "up{'{{labels.instance}}'=\"node\"}",
      'up{`{{labels.instance}}`="node"}',
      'label_replace(up, "dst", "{{labels.instance}}", "src", "(.*)")',
      'up{instance={{labels.instance}}}',
      'up{instance="{{labels.instance"}',
      'up # ignored {{labels.instance}}',
    ];
    for (final expr in invalid) {
      expect(
        () => MatcherQueryTemplate.parse(expr),
        throwsA(isA<QueryTemplateError>()),
        reason: expr,
      );
    }
    final template = MatcherQueryTemplate.parse('up{job="{{labels.job}}"}');
    expect(template.render(_event({'job': ''})), 'up{job=""}');
    expect(
      () => template.render(_event({})),
      throwsA(
        isA<QueryTemplateError>().having(
          (error) => error.code,
          'code',
          'query_input_missing',
        ),
      ),
    );
  });

  test('render_stops_at_the_unencoded_request_bound', () {
    final template = MatcherQueryTemplate.parse(
      'up{instance="${'{{labels.instance}}' * 9}"}',
    );
    expect(
      () => template.render(_event({'instance': 'a' * 1024})),
      throwsA(
        isA<QueryTemplateError>().having(
          (error) => error.code,
          'code',
          'query_request_too_large',
        ),
      ),
    );
  });
}

CanonicalEvent _event(Map<String, String> labels) {
  final data = eventFixture()['data']! as Map<String, Object?>;
  data['labels'] = labels;
  return CanonicalEvent.fromJson(data);
}
