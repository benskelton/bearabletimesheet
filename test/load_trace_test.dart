import 'package:bearabletimesheet/platform/load_trace_query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('trace query enables, disables, or leaves storage alone', () {
    expect(parseLoadTraceQuery('1'), LoadTraceQuery.enable);
    expect(parseLoadTraceQuery('0'), LoadTraceQuery.disable);
    expect(parseLoadTraceQuery(' 1 '), LoadTraceQuery.enable);
    expect(parseLoadTraceQuery(null), LoadTraceQuery.unchanged);
    expect(parseLoadTraceQuery(''), LoadTraceQuery.unchanged);
    expect(parseLoadTraceQuery('yes'), LoadTraceQuery.unchanged);
  });
}
