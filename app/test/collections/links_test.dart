import 'package:craftsky_app/shared/browsing/guest_session.dart';
import 'package:craftsky_app/shared/browsing/public_read_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('collection links and summaries are guest reads only', () {
    const did = 'did:plc:alice';
    const key = '3kabcde234567';
    expect(isPublicReadingLocation('/profiles/$did/collections/$key'), isTrue);
    for (final path in ['profiles/$did/collections', 'collections/$did/$key']) {
      expect(
        PublicReadRequest.resolve('/v1/$path', 'GET', {}).path,
        '/v1/public/$path',
      );
      expect(
        () => PublicReadRequest.resolve('/v1/$path', 'PUT', {}),
        throwsFormatException,
      );
    }
  });
}
