import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'iOS starts a system authentication session for verified sign-in',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      const channel = MethodChannel('social.craftsky/authentication');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final container = ProviderContainer();
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
        container.dispose();
      });
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return calls.length == 1;
      });
      final uri = Uri.parse('https://provider.example/authorize');
      final launch = container.read(authUrlLauncherProvider);
      expect(await launch(uri), isTrue);
      // A second session must not fall through to a concurrent external launch.
      expect(await launch(uri), isFalse);
      expect(calls.first.method, 'start');
      expect(calls.first.arguments, uri.toString());
    },
  );
}
