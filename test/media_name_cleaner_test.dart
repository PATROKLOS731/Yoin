import 'package:flutter_test/flutter_test.dart';
import 'package:yoin/engine/media_name_cleaner.dart';

void main() {
  group('MediaNameCleaner.parse - track numbers', () {
    test('removes explicit-separator track numbers', () {
      expect(MediaNameCleaner.parse('01 - Bhuk').title, equals('Bhuk'));
      expect(MediaNameCleaner.parse('03. Don Boltoy').title, equals('Don Boltoy'));
      expect(MediaNameCleaner.parse('07_Song Name').title, equals('Song Name'));
      expect(MediaNameCleaner.parse('02) Song Name').title, equals('Song Name'));
    });

    test('removes zero-padded track numbers', () {
      expect(MediaNameCleaner.parse('01 Bhuk').title, equals('Bhuk'));
      expect(MediaNameCleaner.parse('009 Bhuk').title, equals('Bhuk'));
      expect(MediaNameCleaner.parse('01-Bhuk').title, equals('Bhuk'));
      expect(MediaNameCleaner.parse('01.Bhuk').title, equals('Bhuk'));
    });

    test('keeps numbers that are part of the title or artist', () {
      expect(MediaNameCleaner.parse('7 Rings').title, equals('7 Rings'));
      expect(MediaNameCleaner.parse('21 Guns').title, equals('21 Guns'));
      expect(MediaNameCleaner.parse('99 Problems').title, equals('99 Problems'));
      expect(MediaNameCleaner.parse('10,000 Hours').title, equals('10,000 Hours'));
      expect(MediaNameCleaner.parse('1-800-273-8255').title, equals('1-800-273-8255'));

      final cent = MediaNameCleaner.parse('50 Cent - In Da Club');
      expect(cent.artist, equals('50 Cent'));
      expect(cent.title, equals('In Da Club'));

      final mafia = MediaNameCleaner.parse('3-6 Mafia - Stay Fly');
      expect(mafia.artist, equals('3-6 Mafia'));
      expect(mafia.title, equals('Stay Fly'));

      final ver = MediaNameCleaner.parse('2.0 - Intro');
      expect(ver.artist, equals('2.0'));
      expect(ver.title, equals('Intro'));
    });

    test('numbered file with a numeric artist still parses both', () {
      final r = MediaNameCleaner.parse('01 - 50 Cent - In Da Club');
      expect(r.artist, equals('50 Cent'));
      expect(r.title, equals('In Da Club'));
    });
  });

  group('MediaNameCleaner.parse - noise and artist split', () {
    test('strips video/quality noise and brackets', () {
      final r = MediaNameCleaner.parse('Ed Sheeran - Shape of You (Official Video)');
      expect(r.artist, equals('Ed Sheeran'));
      expect(r.title, equals('Shape of You'));
      expect(r.searchQuery, equals('Ed Sheeran Shape of You'));
      expect(MediaNameCleaner.parse('Linkin Park - In the End [HD]').title, equals('In the End'));
    });

    test('drops everything after a pipe', () {
      final r = MediaNameCleaner.parse('Arijit Singh - Tum Hi Ho | Aashiqui 2');
      expect(r.artist, equals('Arijit Singh'));
      expect(r.title, equals('Tum Hi Ho'));
    });

    test('handles en dash and underscores', () {
      final r = MediaNameCleaner.parse('Tame Impala \u2013 The Less I Know The Better');
      expect(r.artist, equals('Tame Impala'));
      expect(MediaNameCleaner.parse('Song_With_Underscores_320kbps').title,
          equals('Song With Underscores'));
    });

    test('never returns an empty title', () {
      expect(MediaNameCleaner.parse('(Official Video)').title, isNotEmpty);
      expect(MediaNameCleaner.parse('WAV').title, equals('WAV'));
    });

    test('plain title has no artist', () {
      final r = MediaNameCleaner.parse('Bhuk');
      expect(r.artist, isNull);
      expect(r.searchQuery, equals('Bhuk'));
    });
  });
}