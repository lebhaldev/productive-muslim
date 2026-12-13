import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/zakat.dart';
import '../../data/db/database.dart';
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../more/more_screen.dart';
import '../settings/settings_widgets.dart';

/// Setting that remembers the calculator values on this phone.
const zakatSettingKey = 'zakat';

/// More → Zakat calculator. Plain arithmetic on what the user enters, with
/// the standard nisab figures; guidance, not a ruling.
class ZakatScreen extends ConsumerStatefulWidget {
  const ZakatScreen({super.key});

  @override
  ConsumerState<ZakatScreen> createState() => _ZakatScreenState();
}

class _ZakatScreenState extends ConsumerState<ZakatScreen> {
  late final AppDatabase _db = ref.read(databaseProvider);
  final _fields = {
    for (final f in ZakatInput.fields) f: TextEditingController(),
  };
  NisabBasis _basis = NisabBasis.gold;
  bool _yearPassed = false;
  Timer? _save;

  @override
  void initState() {
    super.initState();
    final saved = decodeZakat(settingsOf(ref).raw[zakatSettingKey]);
    for (final e in saved.texts.entries) {
      _fields[e.key]?.text = e.value;
    }
    _basis = saved.basis;
    _yearPassed = saved.yearPassed;
  }

  @override
  void dispose() {
    if (_save?.isActive ?? false) {
      _save!.cancel();
      _db.putSetting(zakatSettingKey, _encoded());
    }
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _encoded() => encodeZakat(
    {for (final e in _fields.entries) e.key: e.value.text},
    _basis,
    _yearPassed,
  );

  /// Remembers the values a moment after the last change.
  void _changed() {
    setState(() {});
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), () {
      _db.putSetting(zakatSettingKey, _encoded());
    });
  }

  Future<void> _clear() async {
    _save?.cancel();
    for (final c in _fields.values) {
      c.clear();
    }
    setState(() {
      _basis = NisabBasis.gold;
      _yearPassed = false;
    });
    await ref.putSetting(zakatSettingKey, '');
  }

  ZakatInput _input() {
    final sep = NumberFormat.decimalPattern().symbols.DECIMAL_SEP;
    return ZakatInput.fromValues(
      {
        for (final e in _fields.entries)
          e.key: parseAmount(e.value.text, decimalSep: sep) ?? 0,
      },
      basis: _basis,
      yearPassed: _yearPassed,
    );
  }

  bool _invalid(String field) {
    final t = _fields[field]!.text.trim();
    final sep = NumberFormat.decimalPattern().symbols.DECIMAL_SEP;
    return t.isNotEmpty && parseAmount(t, decimalSep: sep) == null;
  }

  Widget _field(String field, String label, {String? helper}) => TextField(
    key: Key('zakat-$field'),
    controller: _fields[field],
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(
      labelText: tr(label),
      helperText: helper == null ? null : tr(helper),
      helperMaxLines: 3,
      errorText: _invalid(field) ? tr('Enter a number, like 1250.50') : null,
    ),
    onChanged: (_) => _changed(),
  );

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat.decimalPatternDigits(decimalDigits: 2);
    final plain = NumberFormat.decimalPattern();
    final rate = NumberFormat.decimalPercentPattern(decimalDigits: 1)
        .format(zakatRate);
    final gold = plain.format(goldNisabGrams);
    final silver = plain.format(silverNisabGrams);
    final i = _input();
    final r = calculateZakat(i);
    final goldUnpriced = i.goldGrams > 0 && i.goldPrice <= 0;
    final silverUnpriced = i.silverGrams > 0 && i.silverPrice <= 0;

    return ScreenBody(
      children: [
        const MoreTitle('Zakat calculator'),
        NCard(
          gap: 12,
          children: [
            const Kicker('What you have'),
            const Note('Amounts in your own currency, as plain numbers.'),
            _field('cash', 'Cash and bank savings'),
            _field('goldGrams', 'Gold (grams)'),
            _field('silverGrams', 'Silver (grams)'),
            _field('business', 'Business goods for sale'),
            _field('receivables', 'Money owed to you that you expect to get'),
          ],
        ),
        NCard(
          gap: 12,
          children: [
            const Kicker('Prices today'),
            _field('goldPrice', 'Price of gold per gram'),
            _field('silverPrice', 'Price of silver per gram'),
            const Note(
              'Enter current prices yourself. The app does not look them up.',
            ),
            if (goldUnpriced)
              const Note(
                'Enter the price of gold per gram so your gold is counted.',
                warn: true,
              ),
            if (silverUnpriced)
              const Note(
                'Enter the price of silver per gram so your silver is counted.',
                warn: true,
              ),
          ],
        ),
        NCard(
          gap: 12,
          children: [
            const Kicker('What you owe'),
            _field(
              'debts',
              'Debts and bills due now',
              helper: 'Taken away from the total.',
            ),
          ],
        ),
        NCard(
          gap: 10,
          children: [
            const Kicker('Nisab'),
            Tr('Work out nisab from:', style: meta(size: 13)),
            SettingChoice<NisabBasis>(
              key: const Key('zakat-basis'),
              expand: true,
              value: _basis,
              options: {
                NisabBasis.gold: tr('Gold ({0} g)', [gold]),
                NisabBasis.silver: tr('Silver ({0} g)', [silver]),
              },
              onChanged: (b) {
                _basis = b;
                _changed();
              },
            ),
            Text(
              r.nisab == null
                  ? tr(
                      _basis == NisabBasis.gold
                          ? 'Enter the price of gold per gram to see the nisab.'
                          : 'Enter the price of silver per gram to see the '
                                'nisab.',
                    )
                  : tr('Nisab: {0}', [money.format(r.nisab)]),
              key: const Key('zakat-nisab'),
              style: titleStyle(size: 16),
            ),
            SettingSwitch(
              switchKey: const Key('zakat-year'),
              title: 'A lunar year has passed',
              value: _yearPassed,
              onChanged: (v) {
                _yearPassed = v;
                _changed();
              },
            ),
          ],
        ),
        NCard(
          key: const Key('zakat-result'),
          gap: 8,
          color: AppColors.sage200,
          children: [
            _Line('Total that counts', money.format(r.assets)),
            _Line('Debts and bills due now', money.format(i.debts)),
            _Line('Net total', money.format(r.net), strong: true),
            const SizedBox(height: 4),
            _outcome(r, money, rate),
          ],
        ),
        NCard(
          gap: 8,
          children: [
            const Kicker('How this is worked out'),
            const Note(
              'Counted: cash and savings, gold and silver at the prices you '
              'enter, business goods for sale, and money owed to you that you '
              'expect to get. Debts and bills due now are taken away.',
            ),
            Note(
              tr(
                'Nisab is the value of {0} g of gold or {1} g of silver. Zakat '
                'is {2} of the net total when it is at or above nisab and a '
                'lunar year has passed.',
                [gold, silver, rate],
              ),
            ),
            const Note(
              'Metal prices change every day, so enter current prices '
              'yourself.',
            ),
            const Note(
              'This is guidance, not a ruling. Ask a scholar you trust about '
              'your situation.',
            ),
          ],
        ),
        Row(
          children: [
            const Expanded(
              child: Note(
                'Your amounts are saved on this phone, and in backups you '
                'make, until you clear them.',
              ),
            ),
            TextButton.icon(
              key: const Key('zakat-clear'),
              onPressed: _clear,
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Tr('Clear'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _outcome(ZakatResult r, NumberFormat money, String rate) {
    if (r.nisab == null) {
      return const Note(
        'Enter the price per gram for your nisab choice to see the result.',
      );
    }
    if (r.assets <= 0) {
      return const Note('Enter your amounts above to see the result.');
    }
    if (!r.meetsNisab) {
      return Tr(
        'Your net total is below nisab, so the calculator shows nothing to '
        'pay.',
        key: const Key('zakat-below'),
        style: titleStyle(size: 16),
      );
    }
    if (!_yearPassed) {
      return Tr(
        'Your net total is at or above nisab. Once a lunar year has passed, '
        'zakat at {0} would be {1}.',
        key: const Key('zakat-would-be'),
        args: [rate, money.format(r.wouldBe)],
        style: titleStyle(size: 16),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tr('Zakat to pay', style: meta(size: 13)),
        Text(
          money.format(r.due),
          key: const Key('zakat-due'),
          style: heading(30),
        ),
        Tr('{0} of {1}', args: [rate, money.format(r.net)], style: meta()),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.strong = false});
  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = strong ? titleStyle(size: 16) : const TextStyle(fontSize: 15);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Tr(label, style: style)),
        const SizedBox(width: 12),
        Text(value, style: style),
      ],
    );
  }
}
