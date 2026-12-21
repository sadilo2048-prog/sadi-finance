import 'package:flutter_test/flutter_test.dart';
import 'package:sadi_finance/bank_sms_identity_repository.dart';

void main() {
  group('BankSmsIdentityRepository', () {
    test('resolves verified numeric PetroCard sender', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: '98300073058',
        body: 'برداشت از بخش رستوران',
      );

      expect(profile?.bankName, 'پتروکارت');
    });

    test('resolves Persian-digit numeric sender after normalization', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: '۹۰۰۰۴۸۰۰',
        body: 'برداشت',
      );

      expect(profile?.bankName, 'بانک اقتصاد نوین');
    });

    test('resolves Mellat Latin sender alias', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: 'Mellat',
        body: 'برداشت',
      );

      expect(profile?.bankName, 'بانک ملت');
    });

    test('resolves Persian Bloo sender alias as Saman', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: 'بلو',
        body: 'برداشت پول',
      );

      expect(profile?.bankName, 'بانک سامان');
    });

    test('resolves bank from a bank-specific body marker', () {
      final profile = BankSmsIdentityRepository.resolve(
        body: '*بانک تجارت* برداشت: 10000',
      );

      expect(profile?.bankName, 'بانک تجارت');
    });

    test('does not guess unknown numeric sender IDs', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: '123456789',
        body: 'برداشت 10000',
      );

      expect(profile, isNull);
    });

    test('prioritizes verified numeric sender over a conflicting body marker', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: '90004800',
        body: '*بانک تجارت* برداشت: 10000',
      );

      expect(profile?.bankName, 'بانک اقتصاد نوین');
    });
  });
}
