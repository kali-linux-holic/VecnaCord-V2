import 'package:flutter_test/flutter_test.dart';
import 'package:vecnacord/services/discord_helpers.dart';
import 'package:vecnacord/services/injection.dart';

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
      expect(js, contains('vecna-loud-root'));
    });
  });
}
