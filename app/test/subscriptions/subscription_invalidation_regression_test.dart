import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('REG-005 account boundary invalidates subscription projections', () {
    final source = File(
      'lib/auth/providers/account_boundary_provider.dart',
    ).readAsStringSync();

    expect(source, contains('invalidate(subscriptionAccessProvider)'));
    expect(source, contains('invalidate(subscriptionPageModelProvider)'));
    expect(source, contains('invalidate(subscriptionRepositoryProvider)'));
  });
}
