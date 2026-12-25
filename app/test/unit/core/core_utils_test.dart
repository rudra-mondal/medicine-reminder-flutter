import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/ids/id_generator.dart';
import 'package:medicine_reminder/core/ids/notification_id.dart';
import 'package:medicine_reminder/core/security/csv_sanitizer.dart';
import 'package:medicine_reminder/core/security/input_validator.dart';
import 'package:medicine_reminder/core/security/path_guard.dart';
import 'package:medicine_reminder/core/time/date_formatters.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';

void main() {
  group('DateKey', () {
    test('validates strict ISO format and rejects impossible calendar dates', () {
      expect(DateKey.tryParse(''), isNull);
      expect(DateKey.tryParse('2026-1-5'), isNull);
      expect(DateKey.tryParse('2026-13-01'), isNull);
      expect(DateKey.tryParse('2026-00-10'), isNull);
      expect(DateKey.tryParse('2026-04-31'), isNull);
      expect(DateKey.tryParse('2026-02-29'), isNull); // non-leap
      expect(DateKey.tryParse('1900-02-29'), isNull); // century non-leap
      expect(DateKey.tryParse('2100-02-29'), isNull); // century non-leap
      expect(DateKey.tryParse('2026-12-25 '), isNull);

      expect(DateKey.tryParse('2000-02-29')?.iso, '2000-02-29'); // 400-yr leap
      expect(DateKey.tryParse('2028-02-29')?.iso, '2028-02-29'); // leap year
      expect(DateKey.parse('2026-12-25').iso, '2026-12-25');
    });

    test('handles year and leap-year rollovers accurately', () {
      final nye = DateKey(2026, 12, 31);
      expect(nye.addDays(1), DateKey(2027, 1, 1));
      expect(DateKey(2027, 1, 1).addDays(-1), nye);

      final leapEve = DateKey(2028, 2, 28);
      expect(leapEve.addDays(1), DateKey(2028, 2, 29));
      expect(leapEve.addDays(2), DateKey(2028, 3, 1));

      final nonLeapEve = DateKey(2026, 2, 28);
      expect(nonLeapEve.addDays(1), DateKey(2026, 3, 1));

      expect(DateKey(2020, 1, 1).daysUntil(DateKey(2030, 1, 1)), 3653);
    });

    test('addMonths wraps years forward and backward cleanly', () {
      expect(DateKey(2026, 12, 15).addMonths(1), DateKey(2027, 1, 1));
      expect(DateKey(2026, 1, 15).addMonths(-1), DateKey(2025, 12, 1));
      expect(DateKey(2026, 3, 1).addMonths(-14), DateKey(2025, 1, 1));
    });

    test('computes Saturday/Sunday/Monday week starts and 42-day grid', () {
      final friday = DateKey(2026, 12, 25); // Friday
      expect(friday.weekday, DateTime.friday);
      expect(friday.weekStartFor(WeekStartDay.saturday), DateKey(2026, 12, 19));
      expect(friday.weekStartFor(WeekStartDay.sunday), DateKey(2026, 12, 20));
      expect(friday.weekStartFor(WeekStartDay.monday), DateKey(2026, 12, 21));

      final gridSat = DateKey.monthGrid42(2026, 12, WeekStartDay.saturday);
      expect(gridSat.length, 42);
      expect(gridSat.first.weekday, DateTime.saturday);
      expect(gridSat.contains(DateKey(2026, 12, 1)), isTrue);
      expect(gridSat.contains(DateKey(2026, 12, 31)), isTrue);
    });
  });

  group('TimeOfDayKey & DateFormatters', () {
    test('parses bounds and formats 12h cleanly', () {
      expect(TimeOfDayKey.tryParse('24:00'), isNull);
      expect(TimeOfDayKey.tryParse('-01:00'), isNull);
      expect(TimeOfDayKey.tryParse('12:60'), isNull);
      expect(TimeOfDayKey.tryParse('8:05'), isNull);
      expect(TimeOfDayKey(0, 0).format12h(), '12:00 AM');
      expect(TimeOfDayKey(12, 0).format12h(), '12:00 PM');
      expect(TimeOfDayKey(13, 5).format12h(), '1:05 PM');
      expect(TimeOfDayKey(23, 59).format12h(), '11:59 PM');
      expect(TimeOfDayKey(23, 50).addMinutesWrapped(20), TimeOfDayKey(0, 10));
      expect(TimeOfDayKey(0, 10).addMinutesWrapped(-20), TimeOfDayKey(23, 50));
    });

    test('formats relative dates clearly', () {
      final today = DateKey(2026, 12, 25);
      expect(DateFormatters.relativeLabel(today, today), 'Today');
      expect(DateFormatters.relativeLabel(today.addDays(-1), today), 'Yesterday');
      expect(DateFormatters.relativeLabel(today.addDays(1), today), 'Tomorrow');
    });
  });

  group('NotificationIdAllocator & IdGenerator', () {
    test('generates unique UUIDv4 identifiers', () {
      final ids = List<String>.generate(200, (_) => IdGenerator.uuidV4()).toSet();
      expect(ids.length, 200);
      expect(
        RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$')
            .hasMatch(ids.first),
        isTrue,
      );
    });

    test('produces zero collisions across 5,000 active tuples and stays strictly in 31-bit bounds', () {
      final seen = <int>{};
      var total = 0;
      for (var m = 0; m < 10; m++) {
        for (var d = 0; d < 25; d++) {
          for (var s = 0; s < 4; s++) {
            for (var r = 0; r < 5; r++) {
              final role = r == 0
                  ? NotificationRole.primary
                  : (r == 1
                      ? NotificationRole.sticky
                      : (r == 2 ? NotificationRole.snooze : NotificationRole.nag));
              final id = NotificationIdAllocator.forDose(
                medicineId: 'med-$m',
                dateIso: DateKey(2026, 1, 1).addDays(d).iso,
                timeIso: TimeOfDayKey(8 + s * 3, 0).iso,
                role: role,
                nagIndex: role == NotificationRole.nag ? r - 2 : 0,
              );
              expect(id, greaterThan(NotificationIdAllocator.reservedMax));
              expect(id, lessThanOrEqualTo(0x7FFFFFFE));
              seen.add(id);
              total++;
            }
          }
        }
      }
      expect(total, 5000);
      expect(seen.length, 5000);
      // Determinism check:
      expect(
        NotificationIdAllocator.forDose(
          medicineId: 'med-1',
          dateIso: '2026-12-25',
          timeIso: '09:00',
          role: NotificationRole.primary,
        ),
        NotificationIdAllocator.forDose(
          medicineId: 'med-1',
          dateIso: '2026-12-25',
          timeIso: '09:00',
          role: NotificationRole.primary,
        ),
      );
    });
  });

  group('Security validators, CSV & PathGuard', () {
    test('InputValidator sanitizes control chars and checks boundaries', () {
      expect(
        InputValidator.sanitizeText('  Thyro\x00xin\t\n50  ', maxLength: 80),
        'Thyroxin 50',
      );
      expect(InputValidator.validateMedicineName('   '), isNotNull);
      expect(InputValidator.validateMedicineName('A' * 80), isNull);
      expect(InputValidator.validateMedicineName('A' * 81), isNotNull);
      expect(InputValidator.validateIntervalDays(0), isNotNull);
      expect(InputValidator.validateIntervalDays(1), isNull);
      expect(InputValidator.validateIntervalDays(365), isNull);
      expect(InputValidator.validateIntervalDays(366), isNotNull);
      expect(
        InputValidator.validateDateRange(
          DateKey(2026, 12, 25),
          DateKey(2026, 12, 24),
        ),
        isNotNull,
      );
      expect(InputValidator.validateDoseTimes(<TimeOfDayKey>[]), isNotNull);
      expect(
        InputValidator.validateDoseTimes(
          List<TimeOfDayKey>.generate(9, (i) => TimeOfDayKey(8 + i, 0)),
        ),
        isNotNull,
      );
    });

    test('CsvSanitizer defends against formula injection and RFC-4180 quoting', () {
      expect(CsvSanitizer.escapeField('=1+1'), "'=1+1");
      expect(CsvSanitizer.escapeField('+cmd'), "'+cmd");
      expect(CsvSanitizer.escapeField('-2+3'), "'-2+3");
      expect(CsvSanitizer.escapeField('@SUM(A1)'), "'@SUM(A1)");
      expect(CsvSanitizer.escapeField('\tcalc'), "'\tcalc");
      expect(CsvSanitizer.escapeField('Pill, "A"'), '"Pill, ""A"""');
      expect(CsvSanitizer.escapeField('নাপা ৫০০'), 'নাপা ৫০০');
    });

    test('PathGuard blocks traversal and allows generated thumbnails only', () {
      expect(
        PathGuard.isValidPhotoFilename(
          'med_550e8400-e29b-41d4-a716-446655440000.jpg',
        ),
        isTrue,
      );
      expect(PathGuard.isValidPhotoFilename('../secret.jpg'), isFalse);
      expect(PathGuard.isValidPhotoFilename('med_12345678/evil.jpg'), isFalse);
      expect(PathGuard.isValidPhotoFilename(r'C:\windows\a.jpg'), isFalse);
      expect(PathGuard.isValidPhotoFilename('med_12345678.jpg\x00.txt'), isFalse);
      expect(PathGuard.isValidPhotoFilename('med_12345678.exe'), isFalse);
      expect(PathGuard.safeExportFilename('bad/name:*?.json', 'txt'), 'bad_name_json.txt');
      expect(PathGuard.safeExportFilename('backup_2026', 'medr'), 'backup_2026.medr');
      expect(PathGuard.isMedrFilename('backup_latest.medr'), isTrue);
      expect(PathGuard.isMedrFilename('backup_latest.MEDR'), isTrue);
      expect(PathGuard.isMedrFilename('backup_latest.json'), isFalse);
      expect(PathGuard.isMedrFilename('backup_latest.zip'), isFalse);
      expect(PathGuard.isMedrFilename('.medr'), isFalse);
      expect(PathGuard.isSafeMedrEntryPath('manifest.json'), isTrue);
      expect(PathGuard.isSafeMedrEntryPath('data.json'), isTrue);
      expect(
        PathGuard.isSafeMedrEntryPath('photos/med_550e8400-e29b-41d4-a716-446655440000.jpg'),
        isTrue,
      );
      expect(PathGuard.isSafeMedrEntryPath('../manifest.json'), isFalse);
      expect(PathGuard.isSafeMedrEntryPath('photos/../data.json'), isFalse);
      expect(PathGuard.isSafeMedrEntryPath('photos/evil.exe'), isFalse);
      expect(PathGuard.isSafeMedrEntryPath('/data.json'), isFalse);
      expect(PathGuard.isSafeMedrEntryPath('extra.txt'), isFalse);
    });
  });
}
