import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/day_key.dart';
import '../../core/sadaqah.dart';
import '../../core/zakat.dart' show parseAmount;
import '../../l10n/strings.dart';
import '../../widgets/common.dart';
import '../more/more_screen.dart';
import '../settings/settings_widgets.dart';

/// A starting currency for a country, so the first gift needs less typing.
/// The user can change it on every gift.
const _countryCurrency = {
  'MA': 'MAD', 'DZ': 'DZD', 'TN': 'TND', 'EG': 'EGP', 'SA': 'SAR', //
  'AE': 'AED', 'QA': 'QAR', 'KW': 'KWD', 'JO': 'JOD', 'TR': 'TRY', //
  'ID': 'IDR', 'MY': 'MYR', 'PK': 'PKR', 'IN': 'INR', 'BD': 'BDT', //
  'GB': 'GBP', 'US': 'USD', 'CA': 'CAD', 'AU': 'AUD', 'CH': 'CHF', //
  'FR': 'EUR', 'DE': 'EUR', 'ES': 'EUR', 'IT': 'EUR', 'NL': 'EUR', //
  'BE': 'EUR', 'AT': 'EUR', 'IE': 'EUR', 'PT': 'EUR', 'SE': 'SEK', //
  'NO': 'NOK', 'DK': 'DKK', 'SG': 'SGD', 'NG': 'NGN', 'SN': 'XOF', //
};

/// More → Sadaqah. A private log of what the user gives, to whom and when,
/// with totals per week, month or year. Nurday never sends or takes money.
class SadaqahScreen extends ConsumerStatefulWidget {
  const SadaqahScreen({super.key});

  @override
  ConsumerState<SadaqahScreen> createState() => _SadaqahScreenState();
}

class _SadaqahScreenState extends ConsumerState<SadaqahScreen> {
  SadaqahPeriod _period = SadaqahPeriod.month;
  String? _currency;
  DateTime? _selected;
  bool _byGroup = false;

  /// What this screen last wrote, until the setting reads it back, so two
  /// quick changes never build on an older copy.
  ({String raw, SadaqahBook book})? _written;

  SadaqahBook get _book {
    final raw = settingsOf(ref).raw[sadaqahSettingKey];
    final w = _written;
    if (w != null && raw != w.raw) return w.book;
    _written = null;
    return decodeSadaqah(raw);
  }

  Future<void> _save(SadaqahBook b) {
    final raw = encodeSadaqah(b);
    setState(() => _written = (raw: raw, book: b));
    return ref.putSetting(sadaqahSettingKey, raw);
  }

  DateTime get _today => parseDayKey(dayKey(ref.read(clockProvider).now()));

  int get _firstWeekday {
    // MaterialLocalizations counts Sunday as 0; DateTime counts it as 7.
    final i = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    return i == 0 ? DateTime.sunday : i;
  }

  String _defaultCurrency(SadaqahBook b) {
    if (b.currencies.isNotEmpty) return b.currencies.first;
    final cc = settingsOf(ref).countryCode?.toUpperCase();
    return _countryCurrency[cc] ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    final currencies = book.currencies;
    final currency = currencies.contains(_currency)
        ? _currency!
        : (currencies.isEmpty ? '' : currencies.first);
    final money = NumberFormat.decimalPatternDigits(decimalDigits: 2);

    return ScreenBody(
      children: [
        const MoreTitle('Sadaqah'),
        if (book.gifts.isEmpty)
          NCard(
            children: [
              EmptyState(
                icon: Icons.volunteer_activism_outlined,
                title: 'Keep track of what you give',
                body: tr(
                  'Log each gift with who it went to and when. You see '
                  'totals by week, month or year. Only you can see it.',
                ),
                action: FilledButton.icon(
                  key: const Key('sadaqah-add'),
                  onPressed: () => _editGift(book),
                  icon: const Icon(Icons.add),
                  label: const Tr('Log a gift'),
                ),
              ),
            ],
          )
        else ...[
          _totalsCard(book, currency, currencies, money),
          _breakdownCard(book, currency, money),
          _recentCard(book, money),
        ],
        if (book.recipients.isNotEmpty) _recipientsCard(book),
        const Note(
          'Kept on this phone and in backups you make. Nurday does not send, '
          'take or ask for money.',
        ),
      ],
    );
  }

  Widget _totalsCard(
    SadaqahBook book,
    String currency,
    List<String> currencies,
    NumberFormat money,
  ) {
    final totals = totalsByPeriod(
      book,
      _period,
      currency,
      _today,
      firstWeekday: _firstWeekday,
    );
    final selected = totals.any((t) => t.start == _selected)
        ? _selected!
        : totals.last.start;
    final current = totals.firstWhere((t) => t.start == selected);
    return NCard(
      key: const Key('sadaqah-totals'),
      gap: 12,
      children: [
        Row(
          children: [
            const Expanded(child: Kicker('Given')),
            FilledButton.icon(
              key: const Key('sadaqah-add'),
              onPressed: () => _editGift(book),
              icon: const Icon(Icons.add, size: 18),
              label: const Tr('Log a gift'),
            ),
          ],
        ),
        SettingChoice<SadaqahPeriod>(
          key: const Key('sadaqah-period'),
          expand: true,
          value: _period,
          options: const {
            SadaqahPeriod.week: 'Week',
            SadaqahPeriod.month: 'Month',
            SadaqahPeriod.year: 'Year',
          },
          onChanged: (p) => setState(() {
            _period = p;
            _selected = null;
          }),
        ),
        if (currencies.length > 1)
          Wrap(
            spacing: 8,
            children: [
              for (final c in currencies)
                ChoiceChip(
                  key: Key('sadaqah-currency-$c'),
                  label: Text(c),
                  selected: c == currency,
                  onSelected: (_) => setState(() => _currency = c),
                ),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_longLabel(selected), style: meta(size: 13)),
            Text(
              _amount(money, current.total, currency),
              key: const Key('sadaqah-period-total'),
              style: heading(28),
            ),
            Tr(
              current.count == 1 ? '1 gift' : '{0} gifts',
              args: [current.count],
              style: meta(),
            ),
          ],
        ),
        _Bars(
          totals: totals,
          selected: selected,
          label: _shortLabel,
          onTap: (s) => setState(() => _selected = s),
        ),
        _table(totals, currency, money),
        if (currencies.length > 1)
          const Note('Each currency is counted on its own, never converted.'),
      ],
    );
  }

  Widget _table(
    List<SadaqahTotal> totals,
    String currency,
    NumberFormat money,
  ) => Column(
    key: const Key('sadaqah-table'),
    children: [
      for (final t in totals.reversed) ...[
        Divider(height: 1, color: AppColors.divider),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text(_longLabel(t.start))),
              Text(
                _amount(money, t.total, currency),
                style: titleStyle(size: 15),
              ),
            ],
          ),
        ),
      ],
    ],
  );

  Widget _breakdownCard(SadaqahBook book, String currency, NumberFormat money) {
    final start =
        _selected ?? periodStart(_today, _period, firstWeekday: _firstWeekday);
    final shares = breakdown(
      book,
      _period,
      currency,
      start,
      byGroup: _byGroup,
      ungrouped: tr('No group'),
    );
    final total = shares.fold<double>(0, (s, x) => s + x.total);
    return NCard(
      key: const Key('sadaqah-breakdown'),
      gap: 10,
      children: [
        Kicker(tr('Who received it · {0}', [_longLabel(start)])),
        if (book.groups.isNotEmpty)
          SettingChoice<bool>(
            key: const Key('sadaqah-by'),
            value: _byGroup,
            options: const {false: 'By recipient', true: 'By group'},
            onChanged: (v) => setState(() => _byGroup = v),
          ),
        if (shares.isEmpty)
          const Note('Nothing logged in this period.')
        else
          for (final s in shares)
            Column(
              key: Key('sadaqah-share-${s.label}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(s.label, style: titleStyle(size: 15))),
                    Text(_amount(money, s.total, currency)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  child: LinearProgressIndicator(
                    value: total == 0 ? 0 : s.total / total,
                    minHeight: 6,
                    color: AppColors.sage600,
                    backgroundColor: AppColors.neutral200,
                  ),
                ),
              ],
            ),
      ],
    );
  }

  Widget _recentCard(SadaqahBook book, NumberFormat money) {
    final recent = book.recent.take(20).toList();
    final date = DateFormat.yMMMd();
    return NCard(
      gap: 4,
      children: [
        const Kicker('Recent gifts'),
        for (final g in recent)
          ListTile(
            key: Key('sadaqah-gift-${g.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(book.recipient(g.recipientId)?.name ?? ''),
            subtitle: Text(
              [
                date.format(parseDayKey(g.day)),
                if (g.note != null) g.note!,
              ].join(' · '),
            ),
            trailing: Text(
              _amount(money, g.amount, g.currency),
              style: titleStyle(size: 15),
            ),
            onTap: () => _editGift(book, gift: g),
          ),
      ],
    );
  }

  Widget _recipientsCard(SadaqahBook book) => NCard(
    gap: 4,
    children: [
      const Kicker('People and groups'),
      for (final r in book.recipients)
        ListTile(
          key: Key('sadaqah-recipient-${r.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(r.name),
          subtitle: r.group == null ? null : Text(r.group!),
          trailing: const Icon(Icons.edit_outlined, size: 20),
          onTap: () => _editRecipient(book, r),
        ),
    ],
  );

  String _amount(NumberFormat money, double v, String currency) =>
      currency.isEmpty ? money.format(v) : '${money.format(v)} $currency';

  String _shortLabel(DateTime s) => switch (_period) {
    SadaqahPeriod.week => DateFormat.MMMd().format(s),
    SadaqahPeriod.month => DateFormat.MMM().format(s),
    SadaqahPeriod.year => DateFormat.y().format(s),
  };

  String _longLabel(DateTime s) => switch (_period) {
    SadaqahPeriod.week => tr('Week of {0}', [DateFormat.yMMMd().format(s)]),
    SadaqahPeriod.month => DateFormat.yMMMM().format(s),
    SadaqahPeriod.year => DateFormat.y().format(s),
  };

  Future<void> _editGift(SadaqahBook shown, {SadaqahGift? gift}) async {
    final result = await showDialog<_GiftResult>(
      context: context,
      builder: (_) => _GiftDialog(
        book: shown,
        gift: gift,
        today: _today,
        currency: gift?.currency ?? _defaultCurrency(shown),
      ),
    );
    if (result == null || !mounted) return;
    final book = _book;
    if (result.delete) {
      await _save(book.withoutGift(gift!.id));
      return;
    }
    final now = ref.read(clockProvider).now();
    var b = book;
    var recipientId = result.recipientId;
    if (recipientId == null) {
      final r = SadaqahRecipient(
        id: newSadaqahId('r', now, [for (final x in b.recipients) x.id]),
        name: result.newName!,
        group: result.newGroup,
      );
      b = b.withRecipient(r);
      recipientId = r.id;
    }
    b = b.withGift(
      SadaqahGift(
        id: gift?.id ?? newSadaqahId('g', now, [for (final x in b.gifts) x.id]),
        recipientId: recipientId,
        amount: result.amount,
        currency: result.currency,
        day: result.day,
        note: result.note,
      ),
    );
    await _save(b);
    if (mounted) setState(() => _currency = result.currency);
  }

  Future<void> _editRecipient(SadaqahBook shown, SadaqahRecipient r) async {
    final name = TextEditingController(text: r.name);
    final group = TextEditingController(text: r.group ?? '');
    final gifts = shown.gifts.where((g) => g.recipientId == r.id).length;
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Tr('Edit recipient'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('sadaqah-recipient-name'),
              controller: name,
              decoration: InputDecoration(labelText: tr('Name')),
            ),
            TextField(
              key: const Key('sadaqah-recipient-group'),
              controller: group,
              decoration: InputDecoration(
                labelText: tr('Group (optional)'),
                helperText: tr('Like Family, Mosque or Neighbours'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('sadaqah-recipient-delete'),
            onPressed: () => Navigator.pop(c, 'delete'),
            child: const Tr('Delete'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Tr('Cancel'),
          ),
          TextButton(
            key: const Key('sadaqah-recipient-save'),
            onPressed: () => Navigator.pop(c, 'save'),
            child: const Tr('Save'),
          ),
        ],
      ),
    );
    final n = name.text.trim();
    final g = group.text.trim();
    name.dispose();
    group.dispose();
    if (!mounted) return;
    if (action == 'save' && n.isNotEmpty) {
      await _save(
        _book.withRecipient(r.copyWith(name: n, group: g.isEmpty ? null : g)),
      );
    } else if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Tr('Delete {0}?', args: [r.name]),
          content: Tr(
            gifts == 0
                ? "It's removed from this phone."
                : gifts == 1
                ? "It's removed from this phone with the 1 gift logged to "
                      "them. This can't be undone."
                : "It's removed from this phone with the {0} gifts logged "
                      "to them. This can't be undone.",
            args: [gifts],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Tr('Cancel'),
            ),
            TextButton(
              key: const Key('sadaqah-recipient-delete-confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: const Tr('Delete'),
            ),
          ],
        ),
      );
      if (ok == true && mounted) await _save(_book.withoutRecipient(r.id));
    }
  }
}

/// A bar per period, oldest first (it runs right to left in Arabic and
/// Urdu, like the text). Tapping a bar shows that period.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.totals,
    required this.selected,
    required this.label,
    required this.onTap,
  });
  final List<SadaqahTotal> totals;
  final DateTime selected;
  final String Function(DateTime) label;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final max = totals.fold<double>(0, (m, t) => t.total > m ? t.total : m);
    return SizedBox(
      key: const Key('sadaqah-chart'),
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, t) in totals.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: t.start == selected,
                label: label(t.start),
                child: InkWell(
                  key: Key('sadaqah-bar-$i'),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  onTap: () => onTap(t.start),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          height: max == 0 ? 3 : 3 + 100 * t.total / max,
                          decoration: BoxDecoration(
                            color: t.start == selected
                                ? AppColors.sage600
                                : AppColors.sage300,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          label(t.start),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: meta(size: 11),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GiftResult {
  const _GiftResult({
    this.recipientId,
    this.newName,
    this.newGroup,
    this.amount = 0,
    this.currency = '',
    this.day = '',
    this.note,
    this.delete = false,
  });
  final String? recipientId;
  final String? newName;
  final String? newGroup;
  final double amount;
  final String currency;
  final String day;
  final String? note;
  final bool delete;
}

class _GiftDialog extends StatefulWidget {
  const _GiftDialog({
    required this.book,
    required this.gift,
    required this.today,
    required this.currency,
  });
  final SadaqahBook book;
  final SadaqahGift? gift;
  final DateTime today;
  final String currency;

  @override
  State<_GiftDialog> createState() => _GiftDialogState();
}

class _GiftDialogState extends State<_GiftDialog> {
  late String? _to = widget.gift?.recipientId;
  late final _name = TextEditingController();
  late final _group = TextEditingController();
  late final _amount = TextEditingController(
    text: widget.gift == null
        ? ''
        : NumberFormat.decimalPattern().format(widget.gift!.amount),
  );
  late final _currency = TextEditingController(text: widget.currency);
  late final _note = TextEditingController(text: widget.gift?.note ?? '');
  late DateTime _day = widget.gift == null
      ? widget.today
      : parseDayKey(widget.gift!.day);
  bool _tried = false;

  @override
  void dispose() {
    for (final c in [_name, _group, _amount, _currency, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  double? get _value {
    final sep = NumberFormat.decimalPattern().symbols.DECIMAL_SEP;
    final v = parseAmount(_amount.text.trim(), decimalSep: sep);
    return v == null || v <= 0 ? null : v;
  }

  bool get _newRecipient => _to == null;

  void _submit() {
    setState(() => _tried = true);
    final v = _value;
    final name = _name.text.trim();
    if (v == null || (_newRecipient && name.isEmpty)) return;
    final group = _group.text.trim();
    final note = _note.text.trim();
    Navigator.pop(
      context,
      _GiftResult(
        recipientId: _to,
        newName: _newRecipient ? name : null,
        newGroup: _newRecipient && group.isNotEmpty ? group : null,
        amount: v,
        currency: _currency.text.trim().toUpperCase(),
        day: dayKey(_day),
        note: note.isEmpty ? null : note,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    return AlertDialog(
      title: Tr(widget.gift == null ? 'Log a gift' : 'Edit gift'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Tr('To whom', style: meta(size: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final r in book.recipients)
                ChoiceChip(
                  key: Key('sadaqah-to-${r.id}'),
                  label: Text(r.name),
                  selected: _to == r.id,
                  onSelected: (_) => setState(() => _to = r.id),
                ),
              ChoiceChip(
                key: const Key('sadaqah-to-new'),
                avatar: const Icon(Icons.add, size: 18),
                label: const Tr('Someone new'),
                selected: _newRecipient,
                onSelected: (_) => setState(() => _to = null),
              ),
            ],
          ),
          if (_newRecipient) ...[
            TextField(
              key: const Key('sadaqah-new-name'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tr('Name'),
                errorText: _tried && _name.text.trim().isEmpty
                    ? tr('Enter who it went to')
                    : null,
              ),
            ),
            TextField(
              key: const Key('sadaqah-new-group'),
              controller: _group,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tr('Group (optional)'),
                helperText: tr('Like Family, Mosque or Neighbours'),
              ),
            ),
            if (book.groups.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final g in book.groups)
                    ActionChip(
                      label: Text(g),
                      onPressed: () => setState(() => _group.text = g),
                    ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const Key('sadaqah-amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Amount'),
                    errorText: _tried && _value == null
                        ? tr('Enter an amount, like 50')
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextField(
                  key: const Key('sadaqah-currency'),
                  controller: _currency,
                  maxLength: 6,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: tr('Currency'),
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('sadaqah-date'),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(2000),
                lastDate: widget.today,
                initialDate: _day.isAfter(widget.today) ? widget.today : _day,
              );
              if (picked != null) {
                setState(
                  () => _day = DateTime(
                    picked.year,
                    picked.month,
                    picked.day,
                    12,
                  ),
                );
              }
            },
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text(DateFormat.yMMMd().format(_day)),
          ),
          TextField(
            key: const Key('sadaqah-note'),
            controller: _note,
            decoration: InputDecoration(labelText: tr('Note (optional)')),
          ),
        ],
      ),
      actions: [
        if (widget.gift != null)
          TextButton(
            key: const Key('sadaqah-gift-delete'),
            onPressed: () =>
                Navigator.pop(context, const _GiftResult(delete: true)),
            child: const Tr('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Tr('Cancel'),
        ),
        TextButton(
          key: const Key('sadaqah-save'),
          onPressed: _submit,
          child: const Tr('Save'),
        ),
      ],
    );
  }
}
