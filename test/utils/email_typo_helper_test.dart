import 'package:flutter_test/flutter_test.dart';
import 'package:givt_app/utils/email_typo_helper.dart';

void main() {
  group('EmailTypoHelper.suggestEmail', () {
    test('returns null for empty, whitespace, or malformed addresses', () {
      expect(EmailTypoHelper.suggestEmail(''), isNull);
      expect(EmailTypoHelper.suggestEmail('   '), isNull);
      expect(EmailTypoHelper.suggestEmail('not-an-email'), isNull);
      expect(EmailTypoHelper.suggestEmail('@gmail.com'), isNull);
      expect(EmailTypoHelper.suggestEmail('user@'), isNull);
      expect(EmailTypoHelper.suggestEmail('a@b@gmail.com'), isNull);
      expect(EmailTypoHelper.suggestEmail('a b@gnail.com'), isNull);
    });

    test('fixes doubled, trailing, and leading dots on known domains', () {
      expect(
        EmailTypoHelper.suggestEmail('example@gmail..com'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@gmail.com.'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example.@gmail.com'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('.example@gmail.com'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@.gmail.com'),
        'example@gmail.com',
      );
    });

    test('suggests close spelling and transposition typos while typing', () {
      expect(
        EmailTypoHelper.suggestEmail('example@gmial.com'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@gmaill.com'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@gnail.com'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@hotmial.com'),
        'example@hotmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@outlok.com'),
        'example@outlook.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@yaho.com'),
        'example@yahoo.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@wbe.de'),
        'example@web.de',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@gnail..com'),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('Jane.Doe@Gnail.COM'),
        'Jane.Doe@gmail.com',
      );
    });

    test('keeps unfinished prefixes quiet until blur', () {
      expect(
        EmailTypoHelper.suggestEmail('example@gmail.co'),
        isNull,
      );
      expect(
        EmailTypoHelper.suggestEmail(
          'example@gmail.co',
          allowPrefixMatches: true,
        ),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@gmail.c'),
        isNull,
      );
      expect(
        EmailTypoHelper.suggestEmail(
          'example@gmail.c',
          allowPrefixMatches: true,
        ),
        'example@gmail.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@btinternet.co'),
        isNull,
      );
      expect(
        EmailTypoHelper.suggestEmail(
          'example@btinternet.co',
          allowPrefixMatches: true,
        ),
        'example@btinternet.com',
      );
    });

    test('covers domains across all supported markets', () {
      expect(
        EmailTypoHelper.suggestEmail('example@zigo.nl'),
        'example@ziggo.nl',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@kpnmal.nl'),
        'example@kpnmail.nl',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@tonline.de'),
        'example@t-online.de',
      );
      expect(
        EmailTypoHelper.suggestEmail(
          'example@telenet.b',
          allowPrefixMatches: true,
        ),
        'example@telenet.be',
      );
      expect(
        EmailTypoHelper.suggestEmail('example@aoll.com'),
        'example@aol.com',
      );
    });

    test('returns null for exact known domains and custom domains', () {
      expect(EmailTypoHelper.suggestEmail('user@gmail.com'), isNull);
      expect(EmailTypoHelper.suggestEmail('User@GMail.COM'), isNull);
      expect(EmailTypoHelper.suggestEmail('user@hotmail.nl'), isNull);
      expect(EmailTypoHelper.suggestEmail('user@t-online.de'), isNull);
      expect(EmailTypoHelper.suggestEmail('user@mycompany.org'), isNull);
    });

    test('does not produce false positives on short domains', () {
      expect(EmailTypoHelper.suggestEmail('user@mx.com'), isNull);
      expect(EmailTypoHelper.suggestEmail('user@md.com'), isNull);
      expect(EmailTypoHelper.suggestEmail('user@xx.com'), isNull);
      expect(EmailTypoHelper.suggestEmail('user@gma.com'), isNull);
      expect(
        EmailTypoHelper.suggestEmail('user@me.con'),
        'user@me.com',
      );
      expect(
        EmailTypoHelper.suggestEmail('user@me.co', allowPrefixMatches: true),
        'user@me.com',
      );
    });

    test('returns null when two domains are equally close', () {
      expect(
        EmailTypoHelper.suggestEmail('example@gmx.ne'),
        isNull,
      );
    });
  });
}
