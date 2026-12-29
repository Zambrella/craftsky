import 'package:craftsky_app/collections/card_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps equal gaps around supporting photos in both layouts', () {
    for (final height in [450.0, 640.0]) {
      for (var count = 1; count <= 4; count++) {
        final cells = cardLayout(count, height);
        expect(cells, hasLength(count));
        expect(cells.first.width, 360);
        const gap = 8 / 3;
        final bottom = height - 65;
        if (count == 1) {
          expect(cells.first.bottom, bottom);
          continue;
        }
        var right = 0.0;
        for (final tile in cells.skip(1)) {
          expect(tile.left - right, closeTo(gap, .001));
          expect(tile.top - cells.first.bottom, closeTo(gap, .001));
          expect(bottom - tile.bottom, closeTo(gap, .001));
          expect(tile.width, closeTo(cells[1].width, .001));
          expect(tile.height, lessThan(cells.first.height));
          right = tile.right;
        }
        expect(360 - right, closeTo(gap, .001));
      }
    }
  });
}
