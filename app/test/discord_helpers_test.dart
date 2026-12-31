import 'package:flutter_test/flutter_test.dart';
import 'package:vecnacord/services/custom_sets_store.dart';
import 'package:vecnacord/services/discord_helpers.dart';
import 'package:vecnacord/services/injection.dart';
import 'package:vecnacord/services/windows_webview_env.dart';

void main() {
  group('Token sanitization & validation', () {
    test('strips surrounding quotes and whitespace', () {
      expect(
        sanitizeToken('  "abc1234567890.defg.hijklmnop"  '),
        'abc1234567890.defg.hijklmnop',
      );
      expect(
        sanitizeToken(" 'abc1234567890.defg.hijklmnop' "),
        'abc1234567890.defg.hijklmnop',
      );
      expect(
        sanitizeToken('Authorization: "Bearer abc1234567890.defg.hijklmnop"'),
        'abc1234567890.defg.hijklmnop',
      );
    });

    test('validates plausible Discord tokens', () {
      expect(isPlausibleDiscordToken('MTIzNDU2Nzg5MDEyMzQ1Njc4OQ.GhIjKl.mnopqr'),
          isTrue);
      expect(isPlausibleDiscordToken('"MTIzNDU2Nzg5MDEyMzQ1Njc4OQ.GhIjKl.mnopqr"'),
          isTrue);
      expect(isPlausibleDiscordToken('short.tok'), isFalse);
      expect(isPlausibleDiscordToken('no_dots_at_all_123456789012345'), isFalse);
      expect(isPlausibleDiscordToken('has space.inside.123456789012345'), isFalse);
    });
  });

  group('Unicode & DM helpers', () {
    test('initials handles emoji and single-word names safely', () {
      expect(initials('🔥 Gaming'), '🔥G');
      expect(initials('🚀'), '🚀');
      expect(initials('Alpha Beta Gamma'), 'AB');
      expect(initials('   '), '?');
    });

    test('sortDmChannels orders by last_message_id descending', () {
      final sorted = sortDmChannels([
        {'id': '10', 'last_message_id': '100'},
        {'id': '20', 'last_message_id': '300'},
        {'id': '30', 'last_message_id': null},
      ]);
      expect(sorted.map((c) => c['id']).toList(), ['20', '10', '30']);
    });

    test('avatarUrl builds default embed avatar safely for large snowflakes', () {
      final url = avatarUrl({
        'id': '123456789012345678',
        'discriminator': '0',
      });
      expect(url, startsWith('https://cdn.discordapp.com/embed/avatars/'));
    });
  });

  group('Injection builder', () {
    test('sanitizes quoted token before base64 encoding', () {
      final js = buildDiscordInjection('"MTIzNDU2Nzg5MDEy.GhIj.mnopqr"');
      expect(js, isNot(contains('__TOKEN_B64__')));
      expect(js, isNot(contains('__CUSTOM_SETS_B64__')));
      expect(js, contains('vecna-loud-root'));
    });

    test('zero-token mode avoids token harvesting and Storage.prototype hooks', () {
      final js = buildDiscordInjection('', isMobile: true);
      expect(js, isNot(contains('VecnaSessionToken')));
      expect(js, isNot(contains('Storage.prototype.setItem')));
      expect(js, isNot(contains('setRequestHeader')));
      expect(js, contains('VecnaWebSessionActive'));
      expect(js, contains('var IS_MOBILE = true'));
    });
  });

  group('CustomSet share codes', () {
    test('encodes and decodes share code cleanly', () {
      const set = CustomSet(
        id: 'test_1',
        name: 'BRUTAL TEST',
        mic: 12.0,
        makeup: 3.0,
        bass: 8.0,
        clarity: 9.0,
      );
      final code = set.encodeShareCode();
      expect(code, startsWith('VECNASET1:'));
      final decoded = CustomSet.tryDecode(code);
      expect(decoded, isNotNull);
      expect(decoded!.name, 'BRUTAL TEST');
      expect(decoded.mic, 12.0);
      expect(decoded.makeup, 3.0);
      expect(decoded.isSpecial, isFalse);
    });

    test('preserves special flag for Vecna Special sets', () {
      const specialSet = CustomSet(
        id: 'vecna_special_03',
        name: '03 REVERB ARENA DOMINATOR',
        reverb: true,
        isSpecial: true,
      );
      final decoded = CustomSet.tryDecode(specialSet.encodeShareCode());
      expect(decoded, isNotNull);
      expect(decoded!.isSpecial, isTrue);
      expect(decoded.reverb, isTrue);
    });
  });

  group('Windows WebView environment helper', () {
    test('reports software render preference flag type safely', () {
      expect(WindowsWebViewManager.isSoftwareRenderPreferred(), isA<bool>());
    });
  });
}
