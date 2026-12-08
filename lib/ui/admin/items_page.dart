import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/admin_data.dart';
import '../../data/models.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'item_import_dialog.dart';
import 'layout.dart';
import 'scope.dart';
import 'widgets.dart';

/// Unos artikala i njihovih početnih stanja.

/// Polja "Minimum" i "Naručiti do" su zasad sakrivena. Već upisane vrijednosti ostaju
/// sačuvane uz artikal, pa ih lista za narudžbu i dalje koristi.
const _showMinimum = false;

class ItemsPage extends StatelessWidget {
  const ItemsPage({super.key});

  Future<void> _remove(BuildContext context, Item item) async {
    final ok = await confirm(
      context,
      title: 'Obrisati artikal?',
      action: 'Obriši',
      content: Text(
        '${item.name} se više neće pojavljivati u novim smjenama. Stari obračuni ostaju.',
      ),
    );
    if (ok && context.mounted) {
      await guard(context, () => AdminScope.of(context).removeItem(item.id));
    }
  }

  Future<void> _edit(
    BuildContext context,
    Item item,
    List<CatalogImage> catalog,
  ) async {
    late final bool hasHistory;
    final ok = await guard(
      context,
      () async =>
          hasHistory = await AdminScope.of(context).itemHasHistory(item.id),
    );
    if (!ok || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) =>
          _ItemDialog(item: item, hasHistory: hasHistory, catalog: catalog),
    );
  }

  Widget _row(
    BuildContext context,
    int index,
    Item item,
    List<CatalogImage> catalog,
  ) {
    final image = catalog.where((c) => c.id == item.imageId).firstOrNull;
    final compact = isCompact(context);
    // U listi su samo slika i naziv; ostalo se vidi i mijenja u izmjeni artikla.
    return InkWell(
      onTap: () => _edit(context, item, catalog),
      child: Padding(
        padding: EdgeInsets.fromLTRB(compact ? 14 : 20, 8, 10, 8),
        child: Row(
          children: [
            _Thumb(bytes: image?.bytes, size: compact ? 44 : 40),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                item.name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dodaj na stanje',
              icon: const Icon(Icons.add_box_outlined, size: 22),
              color: SankoColors.navy,
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _AddStockDialog(item: item),
              ),
            ),
            IconButton(
              tooltip: 'Uredi',
              icon: const Icon(Icons.edit_outlined, size: 20),
              color: SankoColors.muted,
              onPressed: () => _edit(context, item, catalog),
            ),
            IconButton(
              tooltip: 'Izbriši',
              icon: const Icon(Icons.delete_outline, size: 20),
              color: SankoColors.muted,
              onPressed: () => _remove(context, item),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminLoader<(List<Item>, List<CatalogImage>)>(
      load: (data) async => (await data.items(), await data.catalogImages()),
      builder: (context, loaded) => _page(context, loaded.$1, loaded.$2),
    );
  }

  Widget _page(
    BuildContext context,
    List<Item> items,
    List<CatalogImage> catalog,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          title: 'Artikli',
          children: [
            const Spacer(),
            SizedBox(
              height: 46,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('Uvezi iz Excela'),
                onPressed: () => importItemsFromExcel(
                  context,
                  existing: items,
                  catalog: catalog,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Novi artikal'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _ItemDialog(catalog: catalog),
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: items.isEmpty
              ? EmptyState(
                  text: 'Još nema artikala',
                  // Na telefonu dugmad idu jedno ispod drugog.
                  action: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('Uvezi iz Excela'),
                        onPressed: () => importItemsFromExcel(
                          context,
                          existing: items,
                          catalog: catalog,
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => AdminScope.of(context).seedDemoItems(),
                        child: const Text('Učitaj primjer artikala'),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: pagePadding(context),
                  children: [
                    Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (final (i, item) in items.indexed) ...[
                                if (i > 0) const Divider(),
                                _row(context, i, item, catalog),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Sličica artikla; bez slike stoji neutralan kvadrat.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.bytes, required this.size});

  final Uint8List? bytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.24),
      child: bytes == null
          ? Container(
              width: size,
              height: size,
              color: SankoColors.paper,
              child: Icon(
                Icons.image_outlined,
                size: size * 0.5,
                color: SankoColors.line,
              ),
            )
          : Image.memory(
              bytes!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
    );
  }
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({
    this.item,
    this.hasHistory = false,
    required this.catalog,
  });

  final List<CatalogImage> catalog;

  final Item? item;
  final bool hasHistory;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

/// Vrsta artikla u formi: na komad, kafa u gramima ili točeno piće u mililitrima.
enum _Type {
  komadi(ItemKind.stock, ItemUnit.g),
  grami(ItemKind.counter, ItemUnit.g),
  toceno(ItemKind.counter, ItemUnit.ml);

  const _Type(this.kind, this.unit);

  final ItemKind kind;
  final ItemUnit unit;

  static _Type of(Item? item) => item == null || item.kind == ItemKind.stock
      ? komadi
      : item.unit == ItemUnit.ml
      ? toceno
      : grami;
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name);
  late final _price = TextEditingController(
    text: widget.item == null ? '' : fmtMoney(widget.item!.price),
  );
  late final _cost = TextEditingController(
    text: widget.item?.cost == null ? '' : fmtMoney(widget.item!.cost!),
  );
  late _Type _type = _Type.of(widget.item);

  /// Točeno piće se upisuje u litrima ("0,03"), a vodi u mililitrima.
  bool get _liters => _type == _Type.toceno;

  late final _qty = TextEditingController(
    text: widget.item == null
        ? ''
        : _liters
        ? litersText(widget.item!.initialQty)
        : '${widget.item!.initialQty}',
  );
  late final _min = TextEditingController(text: '${widget.item?.minQty ?? ''}');
  late final _par = TextEditingController(text: '${widget.item?.parQty ?? ''}');
  // Novi artikal nema porciju; polje se tada pravi tek kad gazda izabere vrstu.
  late final _portion = TextEditingController(
    text: widget.item == null || _type == _Type.komadi
        ? ''
        : _liters
        ? litersText(widget.item!.portion)
        : '${widget.item!.portion}',
  );
  late final _pack = TextEditingController(
    text: widget.item?.pack == null ? '' : litersText(widget.item!.pack!),
  );
  late String? _imageId = widget.item?.imageId;

  // Dok gazda sam ne izabere sliku, nudi se ona čiji naziv odgovara nazivu artikla.
  late bool _imagePicked = widget.item != null;

  void _onNameChanged(String name) {
    if (_imagePicked) return;
    final match = widget.catalog
        .where((c) => c.name == name.trim().toUpperCase())
        .firstOrNull;
    setState(() => _imageId = match?.id);
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _cost.dispose();
    _qty.dispose();
    _min.dispose();
    _par.dispose();
    _portion.dispose();
    _pack.dispose();
    super.dispose();
  }

  /// Količina porcije u gramima ili mililitrima; null ako nije ispravna.
  int? get _portionQty {
    if (_type == _Type.komadi) return 1;
    final v = _liters
        ? parseLiters(_portion.text)
        : int.tryParse(_portion.text.trim());
    return v == null || v <= 0 ? null : v;
  }

  /// Iz flaše od [pack] mililitara izađe ovoliko porcija; tekst za pomoć ispod polja.
  String _packHelp() {
    final pack = parseLiters(_pack.text);
    final portion = _portionQty;
    if (_pack.text.trim().isEmpty) {
      return 'Nije obavezno. Sa njom konobar prima robu na flaše; '
          'bez nje upisuje mililitre.';
    }
    if (pack == null || pack == 0) return 'Primjer: 1 ili 0,7';
    if (portion == null) return 'Unesite i porciju.';
    return 'Iz jedne flaše izađe ${pack ~/ portion} porcija.';
  }

  Future<void> _save() async {
    final price = parseMoney(_price.text);
    if (price == null) {
      showError(context, 'Cijena nije ispravna. Primjer: 3,50');
      return;
    }
    // Nabavna cijena nije obavezna; bez nje se zarada artikla ne računa.
    final cost = _cost.text.trim().isEmpty ? null : parseMoney(_cost.text);
    if (_cost.text.trim().isNotEmpty && cost == null) {
      showError(context, 'Nabavna cijena nije ispravna. Primjer: 1,20');
      return;
    }
    final qtyText = _qty.text.trim().isEmpty ? '0' : _qty.text.trim();
    final qty = _liters ? parseLiters(qtyText) : int.tryParse(qtyText);
    if (qty == null) {
      showError(
        context,
        _liters
            ? 'Početno stanje upišite u litrima, npr. 10 ili 4,2.'
            : 'Početno stanje mora biti cijeli broj.',
      );
      return;
    }
    // Kafa i točeno piće se vode u gramima ili mililitrima i ne naručuju se kroz minimum.
    final counter = _type.kind == ItemKind.counter;
    final portion = _portionQty;
    if (portion == null) {
      showError(
        context,
        _liters
            ? 'Unesite koliko se toči u jednoj porciji, u litrima: npr. 0,03.'
            : 'Unesite gramažu jedne porcije, npr. 20.',
      );
      return;
    }
    final pack = _liters && _pack.text.trim().isNotEmpty
        ? parseLiters(_pack.text)
        : null;
    if (_liters &&
        _pack.text.trim().isNotEmpty &&
        (pack == null || pack == 0)) {
      showError(context, 'Veličinu flaše upišite u litrima, npr. 1 ili 0,7.');
      return;
    }
    if (pack != null && pack < portion) {
      showError(context, 'Flaša ne može biti manja od jedne porcije.');
      return;
    }
    final min = counter ? null : int.tryParse(_min.text.trim());
    final par = counter ? null : int.tryParse(_par.text.trim());
    if (par != null && min == null) {
      showError(
        context,
        'Unesite i minimum; bez njega se artikal ne naručuje.',
      );
      return;
    }
    if (par != null && par <= min!) {
      showError(context, '"Naručiti do" mora biti veće od minimuma.');
      return;
    }
    final data = AdminScope.of(context);
    final existing = widget.item;
    final saved = await guard(
      context,
      () => existing == null
          ? data.addItem(
              name: _name.text,
              kind: _type.kind,
              price: price,
              initialQty: qty,
              imageId: _imageId,
              minQty: min,
              parQty: par,
              portion: portion,
              cost: cost,
              unit: _type.unit,
              pack: pack,
            )
          : data.updateItem(
              Item(
                id: existing.id,
                name: _name.text,
                kind: _type.kind,
                price: price,
                initialQty: qty,
                imageId: _imageId,
                minQty: min,
                parQty: par,
                portion: portion,
                cost: cost,
                unit: _type.unit,
                pack: pack,
              ),
            ),
    );
    if (saved && mounted) Navigator.pop(context);
  }

  /// Zarada po komadu ili porciji dok gazda kuca cijene.
  String _marginText(bool counter) {
    final price = parseMoney(_price.text);
    final cost = parseMoney(_cost.text);
    if (_cost.text.trim().isEmpty) {
      return 'Nije obavezno; bez nje se zarada artikla ne računa.';
    }
    if (price == null || cost == null) return 'Primjer: 1,20';
    final portion = _portionQty;
    if (portion == null) {
      return _liters ? 'Unesite porciju.' : 'Unesite gramažu porcije.';
    }
    final unitCost = counter ? (cost * portion / 1000).round() : cost;
    final margin = price - unitCost;
    final pct = price == 0 ? 0 : (margin * 100 / price).round();
    final per = counter ? 'porciji' : 'komadu';
    return '${counter ? 'Porcija košta ${fmtKm(unitCost)}. ' : ''}'
        'Zarada po $per: ${fmtKm(margin)} ($pct %)';
  }

  @override
  Widget build(BuildContext context) {
    final counter = _type.kind == ItemKind.counter;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.item == null ? 'Novi artikal' : 'Izmjena artikla'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Naziv'),
              onChanged: _onNameChanged,
            ),
            const SizedBox(height: 16),
            SegmentedButton<_Type>(
              // Kratke oznake, da tri vrste stanu u jedan red i na telefonu.
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: _Type.komadi, label: Text('Komadi')),
                ButtonSegment(value: _Type.grami, label: Text('Kafa (g)')),
                ButtonSegment(value: _Type.toceno, label: Text('Točeno (l)')),
              ],
              selected: {_type},
              // Vrsta se ne mijenja poslije, jer bi stari obračuni izgubili smisao.
              onSelectionChanged: widget.item != null
                  ? null
                  : (s) => setState(() {
                      _type = s.first;
                      _portion.clear();
                      _qty.clear();
                    }),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: counter
                    ? 'Prodajna cijena porcije'
                    : 'Prodajna cijena',
                suffixText: 'KM',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cost,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: counter
                    ? 'Nabavna cijena za 1 ${_type.unit.large}'
                    : 'Nabavna cijena komada',
                suffixText: 'KM',
                helperMaxLines: 3,
                helperText: _marginText(counter),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _qty,
              enabled: !widget.hasHistory,
              keyboardType: _liters
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.number,
              inputFormatters: _liters
                  ? null
                  : [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: switch (_type) {
                  _Type.komadi => 'Početno stanje (komada)',
                  _Type.grami => 'Početno stanje (grama)',
                  _Type.toceno => 'Početno stanje (litara)',
                },
                suffixText: _liters ? 'l' : null,
                helperMaxLines: 3,
                helperText: widget.hasHistory
                    ? 'Artikal je već bio u smjeni; stanje se vodi kroz smjene.'
                    : null,
              ),
            ),
            if (_type == _Type.grami) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _portion,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Gramaža jedne porcije',
                  suffixText: 'g',
                  helperMaxLines: 3,
                  helperText:
                      'Konobar upisuje prodane porcije; svaka skida ovoliko grama sa zalihe.',
                ),
              ),
            ],
            if (_liters) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _portion,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Koliko se toči u jednoj porciji',
                  suffixText: 'l',
                  helperMaxLines: 3,
                  helperText: _portionQty == null
                      ? 'Npr. 0,03 za rakiju, 0,5 za točeno pivo.'
                      : '${_portionQty!} ml. Konobar upisuje prodane porcije; '
                            'svaka skida ovoliko sa zalihe.',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _pack,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Flaša ili bure',
                  suffixText: 'l',
                  helperMaxLines: 3,
                  helperText: _packHelp(),
                ),
              ),
            ],
            if (_showMinimum && !counter) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Minimum',
                        helperMaxLines: 2,
                        helperText: 'Na ovoj zalihi ide u narudžbu',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _par,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Naručiti do',
                        helperMaxLines: 2,
                        helperText: 'Prazno: dvostruki minimum',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (widget.catalog.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Slika',
                style: TextStyle(color: SankoColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 132,
                child: GridView(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 6,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  children: [
                    for (final image in widget.catalog)
                      Tooltip(
                        message: image.name,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => setState(() {
                            _imagePicked = true;
                            _imageId = _imageId == image.id ? null : image.id;
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                width: 2,
                                color: _imageId == image.id
                                    ? SankoColors.navy
                                    : Colors.transparent,
                              ),
                            ),
                            child: _Thumb(bytes: image.bytes, size: 48),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (widget.item != null)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Izmjene važe od sljedeće smjene.'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Odustani'),
        ),
        FilledButton(onPressed: _save, child: const Text('Sačuvaj')),
      ],
    );
  }
}

/// Gazda dodaje robu koja je stigla; količina se sabira sa stanjem artikla.
class _AddStockDialog extends StatefulWidget {
  const _AddStockDialog({required this.item});

  final Item item;

  @override
  State<_AddStockDialog> createState() => _AddStockDialogState();
}

class _AddStockDialogState extends State<_AddStockDialog> {
  final _qty = TextEditingController();
  late final Future<PreviousStock> _stock = AdminScope.of(
    context,
  ).previousStock();
  bool _busy = false;

  Item get _item => widget.item;

  /// Točeno piće se upisuje u litrima, kafa u gramima, ostalo na komad.
  bool get _liters =>
      _item.kind == ItemKind.counter && _item.unit == ItemUnit.ml;

  String get _unitLabel => _item.kind != ItemKind.counter
      ? 'komada'
      : _liters
      ? 'litara'
      : 'grama';

  String _fmt(int qty) =>
      _item.kind == ItemKind.counter ? fmtQty(qty, _item.unit) : '$qty kom';

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _qty.text.trim();
    final qty = _liters ? parseLiters(text) : int.tryParse(text);
    if (qty == null || qty <= 0) {
      await showError(
        context,
        _liters
            ? 'Upišite koliko litara je stiglo, npr. 10 ili 4,5.'
            : 'Upišite koliko $_unitLabel je stiglo, cijelim brojem.',
      );
      return;
    }
    setState(() => _busy = true);
    final data = AdminScope.of(context);
    final ok = await guard(context, () => data.addStock(_item, qty));
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(content: Text('Dodano ${_fmt(qty)} na stanje: ${_item.name}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Dodaj na stanje'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _item.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            FutureBuilder<PreviousStock>(
              future: _stock,
              builder: (context, snap) {
                final row = snap.data?.rows
                    .where((r) => r.itemId == _item.id)
                    .firstOrNull;
                return Text(
                  // Početno stanje smjene: prodano u smjeni u toku nije oduzeto (bug 18).
                  row == null
                      ? ' '
                      : 'Po zadnjem brojanju: ${_fmt(row.qty)} '
                            '(prodano u smjeni u toku nije oduzeto)',
                  style: const TextStyle(color: SankoColors.muted),
                );
              },
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _qty,
              autofocus: true,
              keyboardType: TextInputType.numberWithOptions(decimal: _liters),
              decoration: InputDecoration(
                labelText: 'Koliko je stiglo ($_unitLabel)',
                helperText: 'Sabira se sa stanjem koje artikal već ima.',
              ),
              onSubmitted: (_) => _busy ? null : _save(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Odustani'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Dodaj'),
        ),
      ],
    );
  }
}
