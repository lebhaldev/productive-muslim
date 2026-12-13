import 'package:flutter_test/flutter_test.dart';
import 'package:nurday/core/zakat.dart';

void main() {
  group('nisab', () {
    test('uses 85 g of gold or 595 g of silver at the entered price', () {
      final gold = calculateZakat(
        const ZakatInput(goldPrice: 100, silverPrice: 1),
      );
      expect(gold.nisab, 8500);
      final silver = calculateZakat(
        const ZakatInput(
          goldPrice: 100,
          silverPrice: 1,
          basis: NisabBasis.silver,
        ),
      );
      expect(silver.nisab, 595);
    });

    test('is unknown until the price for the chosen basis is entered', () {
      final r = calculateZakat(
        const ZakatInput(cash: 1e6, silverPrice: 1, yearPassed: true),
      );
      expect(r.nisab, isNull);
      expect(r.meetsNisab, isFalse);
      expect(r.due, 0);
    });
  });

  group('below and above nisab', () {
    test('below nisab shows nothing to pay', () {
      final r = calculateZakat(
        const ZakatInput(cash: 8499, goldPrice: 100, yearPassed: true),
      );
      expect(r.meetsNisab, isFalse);
      expect(r.due, 0);
      expect(r.wouldBe, 0);
    });

    test('exactly at nisab counts, at 2.5%', () {
      final r = calculateZakat(
        const ZakatInput(cash: 8500, goldPrice: 100, yearPassed: true),
      );
      expect(r.meetsNisab, isTrue);
      expect(r.due, closeTo(212.5, 1e-9));
    });

    test('above nisab but no lunar year yet: nothing due, shows would be', () {
      final r = calculateZakat(const ZakatInput(cash: 20000, goldPrice: 100));
      expect(r.meetsNisab, isTrue);
      expect(r.due, 0);
      expect(r.wouldBe, closeTo(500, 1e-9));
    });

    test('all assets count: metals, goods for sale and money owed', () {
      final r = calculateZakat(
        const ZakatInput(
          cash: 1000,
          goldGrams: 10,
          goldPrice: 100,
          silverGrams: 100,
          silverPrice: 2,
          business: 3000,
          receivables: 500,
          basis: NisabBasis.silver,
          yearPassed: true,
        ),
      );
      expect(r.goldValue, 1000);
      expect(r.silverValue, 200);
      expect(r.assets, 5700);
      expect(r.nisab, 1190);
      expect(r.due, closeTo(142.5, 1e-9));
    });
  });

  group('debts', () {
    test('are taken away before comparing with nisab', () {
      final r = calculateZakat(
        const ZakatInput(
          cash: 10000,
          debts: 2000,
          goldPrice: 100,
          yearPassed: true,
        ),
      );
      expect(r.net, 8000);
      expect(r.meetsNisab, isFalse);
      expect(r.due, 0);
    });

    test('reduce the amount due', () {
      final r = calculateZakat(
        const ZakatInput(
          cash: 30000,
          debts: 10000,
          goldPrice: 100,
          yearPassed: true,
        ),
      );
      expect(r.due, closeTo(500, 1e-9));
    });

    test('larger than assets leave a net total of zero', () {
      final r = calculateZakat(
        const ZakatInput(cash: 100, debts: 500, goldPrice: 100),
      );
      expect(r.net, 0);
      expect(r.meetsNisab, isFalse);
    });
  });

  test('negative entries are read as zero', () {
    final i = ZakatInput.fromValues({'cash': -5, 'goldPrice': 10});
    expect(i.cash, 0);
    expect(i.goldPrice, 10);
  });

  group('parseAmount', () {
    test('reads dots, commas and grouping', () {
      expect(parseAmount('1250.50'), 1250.5);
      expect(parseAmount('1,250.50'), 1250.5);
      expect(parseAmount('1.250,50'), 1250.5);
      expect(parseAmount('1 250,5'), 1250.5);
      expect(parseAmount('12,5'), 12.5);
      expect(parseAmount('1,000'), 1000);
      expect(parseAmount('1,000', decimalSep: ','), 1);
      expect(parseAmount('1.000.000'), 1000000);
      expect(parseAmount('.5'), 0.5);
    });

    test('reads Eastern Arabic digits', () {
      final digits = String.fromCharCodes([0x0661, 0x0662, 0x0663]);
      expect(parseAmount(digits), 123);
      final persian = String.fromCharCodes([0x06F4, 0x06F5]);
      expect(parseAmount(persian), 45);
    });

    test('is null for empty or non-numbers', () {
      expect(parseAmount(''), isNull);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount('1-2'), isNull);
      expect(parseAmount('.'), isNull);
    });
  });

  test('saved values round-trip', () {
    final raw = encodeZakat(
      {'cash': '1000', 'goldPrice': '', 'debts': '5'},
      NisabBasis.silver,
      true,
    );
    final back = decodeZakat(raw);
    expect(back.texts, {'cash': '1000', 'debts': '5'});
    expect(back.basis, NisabBasis.silver);
    expect(back.yearPassed, isTrue);
    expect(decodeZakat('').texts, isEmpty);
    expect(decodeZakat(null).basis, NisabBasis.gold);
  });
}
