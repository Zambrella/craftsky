import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('social.craftsky/authentication');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final deletion in [true, false]) {
    final purpose = deletion ? AuthPurpose.deletion : AuthPurpose.signIn;
    test('native session callback and recovery, deletion=$deletion', () async {
      var opens = false;
      final browser = AuthBrowser(openExternal: (_) async => opens);
      final uri = Uri.parse('https://provider.example/authorize');
      var outcome = 'completed';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'supported') return true;
        expect(call.method, 'start');
        expect(call.arguments, {
          'url': uri.toString(),
          'purpose': purpose.name,
          'attempt': 'original',
          'path': deletion
              ? '/account-deletion/reauth-complete'
              : '/auth/complete',
        });
        return outcome;
      });
      final mode = await browser.mode(purpose);
      expect(mode, 'native_session');
      final request = AuthRequest(uri: uri, mode: mode, purpose: purpose);
      expect(
        await browser.launch(request, attempt: 'original'),
        AuthLaunch.completed,
      );
      outcome = 'cancelled';
      expect(
        await browser.launch(request, attempt: 'original'),
        AuthLaunch.cancelled,
      );
      expect(await browser.mode(purpose), mode);
      outcome = 'failed';
      expect(
        await browser.launch(request, attempt: 'original'),
        AuthLaunch.failed,
      );
      expect(await browser.mode(purpose), 'verified_link');
      expect(await browser.mode(AuthPurpose.messaging), mode);
      final fallback = AuthRequest(
        uri: uri,
        mode: await browser.mode(purpose),
        purpose: purpose,
      );
      expect(
        await browser.launch(fallback, attempt: 'original'),
        AuthLaunch.failed,
      );
      expect(await browser.mode(purpose), 'verified_link');
      opens = true;
      expect(
        await browser.launch(fallback, attempt: 'original'),
        AuthLaunch.external,
      );
      expect(await browser.mode(purpose), mode);
    });
  }
  test('unsupported browser keeps verified link', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    expect(await AuthBrowser().mode(AuthPurpose.signIn), 'verified_link');
  });
}
