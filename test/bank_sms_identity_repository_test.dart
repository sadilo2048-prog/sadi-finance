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

    test('resolves numeric Bloo sender as Saman', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: '09999987641',
        body: 'برداشت پول',
      );

      expect(profile?.bankName, 'بانک سامان');
    });

    test('resolves numeric Melli sender', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: '700717',
        body: 'برداشت',
      );

      expect(profile?.bankName, 'بانک ملی ایران');
    });

    test('resolves a user-defined bank from a confirmed sender mapping', () {
      final profile = BankSmsIdentityRepository.resolve(
        senderId: 'CustomSender',
        body: 'برداشت',
        learnedSenderBank: 'بانک آزمایشی',
      );

      expect(profile?.bankName, 'بانک آزمایشی');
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
