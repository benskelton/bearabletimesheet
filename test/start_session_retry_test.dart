import 'package:bearabletimesheet/data/api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('startSession retries a transient miss then returns', () async {
    var calls = 0;
    final api = FunctionsApi(
      invoke: (name, data) async {
        calls += 1;
        expect(name, 'start_session');
        if (calls < 3) throw ApiException('unavailable');
        return {'ok': true, 'uid': 'u1'};
      },
    );
    expect(await api.startSession(), {'ok': true, 'uid': 'u1'});
    expect(calls, 3);
  });

  test('startSession gives up after three misses', () async {
    var calls = 0;
    final api = FunctionsApi(
      invoke: (name, data) async {
        calls += 1;
        throw ApiException('unavailable');
      },
    );
    await expectLater(api.startSession(), throwsA(isA<ApiException>()));
    expect(calls, 3);
  });
}
