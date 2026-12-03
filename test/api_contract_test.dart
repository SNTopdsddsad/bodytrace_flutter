import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/network/debug_log_store.dart';
import 'package:bodytrace_flutter/core/repositories/auth_repository.dart';
import 'package:bodytrace_flutter/core/repositories/bodytrace_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BizDate (Asia/Shanghai UTC+8)', () {
    test('crosses midnight strictly according to UTC+8', () {
      // 15:59:59 UTC == 23:59:59 Shanghai (same day)
      expect(
        BizDate.today(DateTime.utc(2026, 10, 18, 15, 59, 59)),
        '2026-10-18',
      );
      // 16:00:00 UTC == 00:00:00 next day in Shanghai
      expect(
        BizDate.today(DateTime.utc(2026, 10, 18, 16, 0, 0)),
        '2026-10-19',
      );
    });

    test('handles cross-month, cross-year, and rejects overflow dates', () {
      expect(BizDate.shift('2026-12-31', 1), '2027-01-01');
      expect(BizDate.shift('2026-03-01', -1), '2026-02-28');
      expect(() => BizDate.parse('2026-02-30'), throwsFormatException);
    });

    test('computes Monday=0 weekday index and future guard', () {
      // 2026-12-07 is Monday; 2026-12-13 is Sunday.
      expect(BizDate.weekdayMonday0('2026-12-07'), 0);
      expect(BizDate.weekdayMonday0('2026-12-13'), 6);
      expect(BizDate.isFuture('2026-12-04', referenceToday: '2026-12-03'), isTrue);
      expect(BizDate.isFuture('2026-12-03', referenceToday: '2026-12-03'), isFalse);
    });
  });

  group('NutritionMath', () {
    test('scales per-100g and existing snapshots with 1-decimal rounding', () {
      expect(NutritionMath.scaleFromPer100g(118, 200), 236.0);
      expect(NutritionMath.scaleFromPer100g(24.6, 150), 36.9);
      expect(NutritionMath.scaleFromPer100g(10, 125.5), 12.5);
      expect(
        NutritionMath.scaleSnapshotValue(
          previousValue: 236,
          previousGrams: 200,
          nextGrams: 125,
        ),
        147.5,
      );
    });
  });

  group('BodyTrace API contract models', () {
    test('AuthUser masks internal .invalid phone email', () {
      const phoneUser = AuthUser(
        id: 'u-1',
        name: '用户8042',
        email: 'abc@phone.bodytrace.invalid',
        phoneNumber: '+8613800138042',
        phoneNumberVerified: true,
      );
      expect(phoneUser.hasVisibleEmail, isFalse);
      expect(phoneUser.displayAccountLabel, '138****8042');
    });

    test('MeasurementWritePayload enforces strict kind-exclusive keys', () {
      final weightJson = MeasurementWritePayload.weight(
        date: '2026-12-03',
        kg: 68.4,
        note: ' 晨起 ',
      ).toMeasurementJson();
      expect(weightJson['kind'], 'weight');
      expect(weightJson['value'], '68.40');
      expect(weightJson['note'], '晨起');
      expect(weightJson.containsKey('systolic'), isFalse);
      expect(weightJson.containsKey('diastolic'), isFalse);
      expect(weightJson.containsKey('period'), isFalse);

      final bpJson = MeasurementWritePayload.bloodPressure(
        date: '2026-12-03',
        systolic: 118,
        diastolic: 76,
        period: BpPeriod.morning,
      ).toMeasurementJson();
      expect(bpJson['kind'], 'bloodPressure');
      expect(bpJson['systolic'], 118);
      expect(bpJson['diastolic'], 76);
      expect(bpJson['period'], 'morning');
      expect(bpJson.containsKey('value'), isFalse);
    });

    test('UserProfile.toPutJson omits weightKg to avoid 409 conflicts', () {
      const profile = UserProfile(
        gender: 'female',
        heightCm: 168,
        weightKg: 68.4,
        targetWeightKg: 65,
      );
      final json = profile.toPutJson();
      expect(json.keys.toSet(), {'gender', 'heightCm', 'targetWeightKg'});
      expect(json.containsKey('weightKg'), isFalse);
      expect(profile.bmi, closeTo(24.23, 0.05));
    });

    test('supplement batch chunking enforces <= 30 items per request', () {
      final items = List<int>.generate(65, (i) => i);
      final chunks = BodyTraceRepository.chunkItems(
        items,
        BodyTraceRepository.supplementBatchChunkSize,
      );
      expect(chunks.map((c) => c.length).toList(), [30, 30, 5]);
    });

    test('default base URL points to production and prefers set-auth-token header', () {
      expect(AppConfig.defaultBaseUrl(), 'https://www.aigcwe.com');
      expect(
        AuthRepository.extractBearerToken(
          headerToken: 'signed.header.token',
          bodyToken: 'raw-body-token',
        ),
        'signed.header.token',
      );
      expect(
        AuthRepository.extractBearerToken(
          headerToken: null,
          bodyToken: 'raw-body-token',
        ),
        'raw-body-token',
      );
    });

    test('DebugLogStore redacts secrets, OTP codes, tokens, and phone numbers', () {
      final body = DebugLogStore.formatRedactedBody({
        'phoneNumber': '+8613800138042',
        'code': '123456',
        'password': 'super-secret-password',
        'token': 'session-token-xyz',
      });
      expect(body, isNotNull);
      expect(body, contains('+86138****8042'));
      expect(body, isNot(contains('13800138042')));
      expect(body, isNot(contains('123456')));
      expect(body, isNot(contains('super-secret-password')));
      expect(body, isNot(contains('session-token-xyz')));

      final headers = DebugLogStore.redactRequestHeaders({
        'Authorization': 'Bearer secret-token-12345',
        'Accept': 'application/json',
      });
      expect(headers['Authorization'], startsWith('Bearer ***'));
      expect(headers['Authorization'], isNot(contains('secret-token')));
      expect(headers['Accept'], 'application/json');
    });
  });
}
