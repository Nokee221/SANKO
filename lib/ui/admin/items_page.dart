import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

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

  Future<void> _edit(BuildContext context, Item item, _Loaded loaded) async {
    late final bool hasHistory;
    var recipe = const <RecipeLine>[];
    final data = AdminScope.of(context);
    final ok = await guard(context, () async {
      hasHistory = await data.itemHasHistory(item.id);
      if (item.kind == ItemKind.jelo) recipe = await data.recipe(item.id);
    });
    if (!ok || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _ItemDialog(
        item: item,
        hasHistory: hasHistory,
        catalog: loaded.catalog,
        kitchen: loaded.kitchen,
        ingredients: loaded.ingredients,
        recipe: recipe,
      ),
    );
  }

  Widget _row(BuildContext context, Item item, _Loaded loaded) {
    final image = loaded.catalog.where((c) => c.id == item.imageId).firstOrNull;
    final compact = isCompact(context);
    final kitchenNote = switch (item.kind) {
      ItemKind.jelo => 'Jelo · ${fmtKm(item.price)}',
      ItemKind.namirnica => 'Namirnica · vodi se u: ${item.unit.symbol}',
      _ => null,
    };
    // U listi su samo slika i naziv; ostalo se vidi i mijenja u izmjeni artikla.
    return InkWell(
      onTap: () => _edit(context, item, loaded),
      child: Padding(
        padding: EdgeInsets.fromLTRB(compact ? 14 : 20, 8, 10, 8),
        child: Row(
          children: [
            _Thumb(bytes: image?.bytes, size: compact ? 44 : 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (kitchenNote != null)
                    Text(
                      kitchenNote,
                      style: const TextStyle(
                        color: SankoColors.muted,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            // Jelo nema svoje stanje.
            if (item.kind != ItemKind.jelo)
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
              onPressed: () => _edit(context, item, loaded),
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
    return AdminLoader<_Loaded>(
      load: (data) async => _Loaded(
        await data.items(),
        await data.catalogImages(),
        await data.kitchenMode(),
      ),
      builder: _page,
    );
  }

  /// Artikli po grupama: šank, pa jela i namirnice kad lokal ima kuhinju.
  List<Widget> _groups(BuildContext context, _Loaded loaded) {
    final groups = [
      ('Šank', loaded.items.where((i) => i.kind.isBar).toList()),
      ('Jela', loaded.items.where((i) => i.kind == ItemKind.jelo).toList()),
      ('Namirnice', loaded.ingredients),
    ].where((g) => g.$2.isNotEmpty).toList();
    final titled = groups.length > 1;
    return [
      for (final (title, list) in groups) ...[
        if (titled)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
            child: Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, item) in list.indexed) ...[
                if (i > 0) const Divider(),
                _row(context, item, loaded),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  Widget _page(BuildContext context, _Loaded loaded) {
    final items = loaded.items;
    final catalog = loaded.catalog;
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
                // Na telefonu kraće, da uz njega stane cijelo „Novi artikal”.
                label: Text(
                  isCompact(context) ? 'Iz Excela' : 'Uvezi iz Excela',
                ),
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
                  builder: (_) => _ItemDialog(
                    catalog: catalog,
                    kitchen: loaded.kitchen,
                    ingredients: loaded.ingredients,
                  ),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _groups(context, loaded),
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

class _Loaded {
  const _Loaded(this.items, this.catalog, this.kitchen);

  final List<Item> items;
  final List<CatalogImage> catalog;

  /// Lokal ima kuhinju: mogu se dodavati jela i namirnice.
  final bool kitchen;

  List<Item> get ingredients =>
      items.where((i) => i.kind == ItemKind.namirnica).toList();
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
    this.kitchen = false,
    this.ingredients = const [],
    this.recipe = const [],
  });

  final List<CatalogImage> catalog;

  /// Lokal ima kuhinju: nude se i jelo i namirnica.
  final bool kitchen;

  /// Namirnice lokala, za normativ jela.
  final List<Item> ingredients;

  /// Postojeći normativ jela koje se mijenja.
  final List<RecipeLine> recipe;

  final Item? item;
  final bool hasHistory;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

/// Vrsta artikla u formi: na komad, kafa u gramima ili točeno piće u mililitrima;
/// u lokalu sa kuhinjom još jelo i namirnica (jedinicu namirnice gazda bira posebno).
enum _Type {
  komadi(ItemKind.stock, ItemUnit.g),
  grami(ItemKind.counter, ItemUnit.g),
  toceno(ItemKind.counter, ItemUnit.ml),
  jelo(ItemKind.jelo, ItemUnit.g),
  namirnica(ItemKind.namirnica, ItemUnit.g);

  const _Type(this.kind, this.unit);

  final ItemKind kind;
  final ItemUnit unit;

  static _Type of(Item? item) => switch (item?.kind) {
    null || ItemKind.stock => komadi,
    ItemKind.counter => item!.unit == ItemUnit.ml ? toceno : grami,
    ItemKind.jelo => jelo,
    ItemKind.namirnica => namirnica,
  };
}

/// Tri grupe vrsta koje gazda bira na vrhu forme u lokalu sa kuhinjom.
enum _Group {
  pice(
    Icons.local_bar_outlined,
    'Piće',
    'Šank: broji se i prodaje',
    _Type.komadi,
  ),
  jelo(
    Icons.restaurant_outlined,
    'Jelo',
    'Kuhinja: pravi se od namirnica',
    _Type.jelo,
  ),
  namirnica(
    Icons.egg_outlined,
    'Namirnica',
    'Kuhinja: troši se u jelima',
    _Type.namirnica,
  );

  const _Group(this.icon, this.title, this.subtitle, this.first);

  final IconData icon;
  final String title;
  final String subtitle;

  /// Vrsta koja se izabere kad gazda klikne grupu.
  final _Type first;
}

extension on _Type {
  _Group get group => switch (this) {
    _Type.komadi || _Type.grami || _Type.toceno => _Group.pice,
    _Type.jelo => _Group.jelo,
    _Type.namirnica => _Group.namirnica,
  };
}

/// Velike kartice na vrhu forme: Piće, Jelo ili Namirnica.
class _KindPicker extends StatelessWidget {
  const _KindPicker({required this.selected, required this.onPick});

  final _Group selected;
  final ValueChanged<_Group> onPick;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, g) in _Group.values.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _card(g)),
        ],
      ],
    );
  }

  Widget _card(_Group g) {
    final on = g == selected;
    return Material(
      color: on ? SankoColors.navy : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: on ? SankoColors.navy : SankoColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onPick(g),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(g.icon, color: on ? SankoColors.brass : SankoColors.muted),
              const SizedBox(height: 8),
              Text(
                g.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: on ? Colors.white : SankoColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                g.subtitle,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.25,
                  color: on ? Colors.white70 : SankoColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kod izmjene: vrsta artikla, koja se više ne mijenja.
class _TypeNote extends StatelessWidget {
  const _TypeNote({required this.type, required this.unit});

  final _Type type;
  final ItemUnit unit;

  @override
  Widget build(BuildContext context) {
    final text = switch (type) {
      _Type.komadi => 'Piće na komad',
      _Type.grami => 'Kafa, vodi se u gramima',
      _Type.toceno => 'Točeno piće, vodi se u litrima',
      _Type.jelo => 'Jelo iz kuhinje',
      _Type.namirnica => 'Namirnica, vodi se u: ${unit.symbol}',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: SankoColors.paper,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(type.group.icon, size: 20, color: SankoColors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const Text(
            'vrsta se ne mijenja',
            style: TextStyle(color: SankoColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Naslov dijela forme (Cijena, Zaliha, Normativ).
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: SankoColors.muted,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// Red normativa u formi: namirnica i količina u njenoj jedinici.
class _RecipeRow {
  _RecipeRow(this.ingredientId, int? qty)
    : qty = TextEditingController(text: qty == null ? '' : '$qty');

  String? ingredientId;
  final TextEditingController qty;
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

  /// Jedinica namirnice: grami, mililitri ili komadi.
  late ItemUnit _unit = widget.item?.unit ?? ItemUnit.g;

  late final List<_RecipeRow> _recipe = [
    for (final l in widget.recipe) _RecipeRow(l.ingredientId, l.qty),
  ];

  bool get _kitchenType => _type == _Type.jelo || _type == _Type.namirnica;

  /// Točeno piće (i namirnica u mililitrima) se upisuje u litrima ("0,03"), a vodi u
  /// mililitrima.
  bool get _liters =>
      _type == _Type.toceno ||
      (_type == _Type.namirnica && _unit == ItemUnit.ml);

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
    text: widget.item == null || _type == _Type.komadi || _kitchenType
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
    for (final r in _recipe) {
      r.qty.dispose();
    }
    super.dispose();
  }

  /// Količina porcije u gramima ili mililitrima; null ako nije ispravna.
  int? get _portionQty {
    if (_type == _Type.komadi || _kitchenType) return 1;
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
    if (_type == _Type.jelo) return _saveDish();
    if (_type == _Type.namirnica) return _saveIngredient();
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

  /// Jelo: cijena i normativ; nema stanje ni nabavnu cijenu (ona je zbir namirnica).
  Future<void> _saveDish() async {
    final price = parseMoney(_price.text);
    if (price == null) {
      showError(context, 'Cijena nije ispravna. Primjer: 12,00');
      return;
    }
    final lines = <RecipeLine>[];
    for (final r in _recipe) {
      final qty = int.tryParse(r.qty.text.trim());
      if (r.ingredientId == null && r.qty.text.trim().isEmpty) continue;
      if (r.ingredientId == null) {
        showError(context, 'Izaberite namirnicu u svakom redu normativa.');
        return;
      }
      if (qty == null || qty <= 0) {
        showError(
          context,
          'Količina namirnice mora biti cijeli broj veći od nule.',
        );
        return;
      }
      lines.add(RecipeLine(ingredientId: r.ingredientId!, qty: qty));
    }
    final data = AdminScope.of(context);
    final existing = widget.item;
    final id = existing?.id ?? const Uuid().v4();
    final saved = await guard(context, () async {
      if (existing == null) {
        await data.addItem(
          id: id,
          name: _name.text,
          kind: ItemKind.jelo,
          price: price,
          imageId: _imageId,
        );
      } else {
        await data.updateItem(
          Item(
            id: id,
            name: _name.text,
            kind: ItemKind.jelo,
            price: price,
            imageId: _imageId,
          ),
        );
      }
      await data.setRecipe(id, lines);
    });
    if (saved && mounted) Navigator.pop(context);
  }

  /// Namirnica: jedinica, nabavna cijena i početno stanje; ne prodaje se.
  Future<void> _saveIngredient() async {
    final cost = _cost.text.trim().isEmpty ? null : parseMoney(_cost.text);
    if (_cost.text.trim().isNotEmpty && cost == null) {
      showError(context, 'Nabavna cijena nije ispravna. Primjer: 18,50');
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
    final data = AdminScope.of(context);
    final existing = widget.item;
    final saved = await guard(
      context,
      () => existing == null
          ? data.addItem(
              name: _name.text,
              kind: ItemKind.namirnica,
              price: 0,
              initialQty: qty,
              cost: cost,
              unit: _unit,
            )
          : data.updateItem(
              Item(
                id: existing.id,
                name: _name.text,
                kind: ItemKind.namirnica,
                price: 0,
                initialQty: qty,
                imageId: existing.imageId,
                cost: cost,
                unit: _unit,
              ),
            ),
    );
    if (saved && mounted) Navigator.pop(context);
  }

  /// Koliko koštaju namirnice jedne porcije jela, iz njihovih nabavnih cijena.
  String _dishCostText() {
    var total = 0;
    var missing = false;
    for (final r in _recipe) {
      final item = widget.ingredients
          .where((i) => i.id == r.ingredientId)
          .firstOrNull;
      final qty = int.tryParse(r.qty.text.trim());
      if (item == null || qty == null) continue;
      if (item.cost == null) {
        missing = true;
        continue;
      }
      total += (item.cost! * qty / item.unit.perLarge).round();
    }
    final price = parseMoney(_price.text);
    final margin = price == null ? '' : ' Zarada: ${fmtKm(price - total)}.';
    return 'Namirnice koštaju ${fmtKm(total)}.$margin'
        '${missing ? ' Nekim namirnicama nije upisana nabavna cijena.' : ''}';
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

  void _pickType(Set<_Type> picked) {
    if (picked.isEmpty) return;
    setState(() {
      _type = picked.first;
      _portion.clear();
      _qty.clear();
    });
  }

  /// Polja jela (cijena i normativ) ili namirnice (jedinica, cijena, stanje).
  List<Widget> _kitchenFields() {
    if (_type == _Type.namirnica) {
      final unitName = switch (_unit) {
        ItemUnit.g => 'grama',
        ItemUnit.ml => 'litara',
        ItemUnit.kom => 'komada',
      };
      return [
        const _SectionLabel('Vodi se u'),
        SegmentedButton<ItemUnit>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ItemUnit.g, label: Text('Grami')),
            ButtonSegment(value: ItemUnit.ml, label: Text('Litri')),
            ButtonSegment(value: ItemUnit.kom, label: Text('Komadi')),
          ],
          selected: {_unit},
          // Jedinica se ne mijenja poslije, jer bi se stanje pogrešno pročitalo.
          onSelectionChanged: widget.item != null
              ? null
              : (u) => setState(() {
                  _unit = u.first;
                  _qty.clear();
                }),
        ),
        const _SectionLabel('Cijena i zaliha'),
        TextField(
          controller: _cost,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Nabavna cijena za 1 ${_unit.large}',
            suffixText: 'KM',
            helperMaxLines: 2,
            helperText: 'Nije obavezno; sa njom se vidi koliko koštaju jela.',
          ),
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
            labelText: 'Početno stanje ($unitName)',
            suffixText: _liters ? 'l' : null,
            helperMaxLines: 3,
            helperText: widget.hasHistory
                ? 'Stanje se vodi kroz smjene; dopuna ide kroz ULAZ ili '
                      '„Dodaj na stanje”.'
                : 'Namirnica se ne broji svaku smjenu: prodano jelo je skida '
                      'po normativu.',
          ),
        ),
      ];
    }
    return [
      const _SectionLabel('Cijena'),
      TextField(
        controller: _price,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Prodajna cijena',
          suffixText: 'KM',
        ),
        onChanged: (_) => setState(() {}),
      ),
      const _SectionLabel('Normativ: šta ide u jednu porciju'),
      if (widget.ingredients.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'Prvo dodajte namirnice (vrsta „Namirnica”), pa ih ovdje izaberite.',
            style: TextStyle(color: SankoColors.muted, fontSize: 13),
          ),
        ),
      for (final (i, r) in _recipe.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('namirnica-$i'),
                  initialValue: r.ingredientId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Namirnica'),
                  items: [
                    for (final item in widget.ingredients)
                      DropdownMenuItem(
                        value: item.id,
                        child: Text(item.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => r.ingredientId = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  key: ValueKey('kolicina-$i'),
                  controller: r.qty,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Količina',
                    suffixText: widget.ingredients
                        .where((x) => x.id == r.ingredientId)
                        .firstOrNull
                        ?.unit
                        .symbol,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                tooltip: 'Ukloni namirnicu',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () =>
                    setState(() => _recipe.removeAt(i).qty.dispose()),
              ),
            ],
          ),
        ),
      if (widget.ingredients.isNotEmpty) ...[
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Dodaj namirnicu'),
            onPressed: () =>
                setState(() => _recipe.add(_RecipeRow(null, null))),
          ),
        ),
        Text(
          _dishCostText(),
          style: const TextStyle(color: SankoColors.muted, fontSize: 13),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final counter = _type.kind == ItemKind.counter;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.item == null ? 'Novi artikal' : 'Izmjena artikla'),
      content: SizedBox(
        width: widget.kitchen ? 440 : 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Lokal sa kuhinjom: prvo šta se dodaje, pa tek polja za tu vrstu.
            // Vrsta se ne mijenja poslije, jer bi stari obračuni izgubili smisao.
            if (widget.item == null && widget.kitchen) ...[
              _KindPicker(
                selected: _type.group,
                onPick: (g) =>
                    _pickType({if (g == _type.group) _type else g.first}),
              ),
              const SizedBox(height: 18),
            ] else if (widget.item != null) ...[
              _TypeNote(type: _type, unit: _unit),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: switch (_type) {
                  _Type.jelo => 'Naziv jela',
                  _Type.namirnica => 'Naziv namirnice',
                  _ => 'Naziv',
                },
              ),
              onChanged: _onNameChanged,
            ),
            if (!_kitchenType && widget.item == null) ...[
              const _SectionLabel('Kako se vodi'),
              SegmentedButton<_Type>(
                // Kratke oznake, da tri vrste stanu u jedan red i na telefonu.
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _Type.komadi, label: Text('Komadi')),
                  ButtonSegment(value: _Type.grami, label: Text('Kafa (g)')),
                  ButtonSegment(value: _Type.toceno, label: Text('Točeno (l)')),
                ],
                selected: {_type},
                onSelectionChanged: _pickType,
              ),
            ],
            if (_kitchenType)
              ..._kitchenFields()
            else ...[
              const _SectionLabel('Cijena'),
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
              const _SectionLabel('Zaliha'),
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
                    _Type.jelo || _Type.namirnica => '',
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
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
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
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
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
            ],
            if (widget.catalog.isNotEmpty && _type != _Type.namirnica) ...[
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
  bool get _liters => _item.kind.usesUnit && _item.unit == ItemUnit.ml;

  String get _unitLabel => !_item.kind.usesUnit
      ? 'komada'
      : switch (_item.unit) {
          ItemUnit.ml => 'litara',
          ItemUnit.g => 'grama',
          ItemUnit.kom => 'komada',
        };

  String _fmt(int qty) =>
      _item.kind.usesUnit ? fmtQty(qty, _item.unit) : '$qty kom';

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
                helperMaxLines: 2,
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
