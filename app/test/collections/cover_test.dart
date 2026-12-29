import 'package:craftsky_app/collections/cover.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a stale cover cannot crop another image', () {
    final image = <String, dynamic>{
      'source': 'new',
      'image': <String, dynamic>{'cid': 'same'},
    };
    expect(exactPhoto([image], {'source': 'old', 'image': 'same'}), isNull);
    expect(exactPhoto([image], {'source': 'new', 'image': 'same'}), image);
  });
  test('cover focal point stays centered until an edge is reached', () {
    expect(coverOffset(400, 100, 0), 0);
    expect(coverOffset(400, 100, 6250), 200);
    expect(coverOffset(400, 100, 10000), 300);
    expect(coverOffset(100, 100, 10000), 0);
  });
}
