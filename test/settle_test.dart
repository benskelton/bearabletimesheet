import 'package:bearabletimesheet/domain/settle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('settleAll returns null when every future succeeds', () async {
    expect(await settleAll([Future.value(), Future.value()]), isNull);
  });

  test(
    'settleAll waits for all and returns the first error in order',
    () async {
      var lateDone = false;
      final err = await settleAll([
        Future.value(),
        Future<void>.error('first'),
        Future<void>.delayed(
          const Duration(milliseconds: 5),
          () => lateDone = true,
        ),
        Future<void>.error('second'),
      ]);
      expect(err, 'first');
      expect(lateDone, isTrue);
    },
  );

  test('settleAll on an empty list is null', () async {
    expect(await settleAll(const []), isNull);
  });
}
