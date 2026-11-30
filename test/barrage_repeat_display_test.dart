import 'package:flame_barrage/src/render/barrage/barrage_repeat_display.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('draws a repeat suffix independently of scaling and retargets without a size jump', () {
    final count = ValueNotifier(1);
    var enlarge = false;
    final display = BarrageRepeatDisplay(
      count: count,
      enlarge: () => enlarge,
      contentWidth: 100,
      contentHeight: 20,
      fontSize: 16,
      laneHeight: 30,
    );
    addTearDown(count.dispose);
    addTearDown(display.dispose);

    count.value = 2;
    display.update(1 / 60);
    expect(display.visualWidth, greaterThan(100));
    expect(display.scale, 1.0);

    enlarge = true;
    count.value = 4;
    display.update(1 / 60);
    final mid = display.scale;
    expect(mid, allOf(greaterThan(1.0), lessThan(1.15)));

    count.value = 9;
    display.update(0);
    expect(display.scale, mid);
    display.update(1 / 60);
    expect(display.scale, allOf(greaterThan(mid), lessThan(1.4)));
    for (var frame = 0; frame < 20; frame++) {
      display.update(1 / 60);
    }
    expect(display.scale, closeTo(1.4, 0.00001));
    expect(display.visualWidth, lessThan(display.reservedWidth));
  });
}
