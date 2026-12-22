import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../common.dart';
import '../theme.dart';
import 'layout.dart';
import 'scope.dart';
import 'widgets.dart';
import 'worker_stats_page.dart';

/// Dodavanje i brisanje radnika i njihove uloge: konobar ili šank.
class WorkersPage extends StatelessWidget {
  const WorkersPage({super.key});

  Future<void> _remove(BuildContext context, Worker worker) async {
    final ok = await confirm(
      context,
      title: 'Obrisati radnika?',
      action: 'Obriši',
      content: Text(
        '${worker.name} se više neće moći prijaviti. Stare smjene ostaju.',
      ),
    );
    if (ok && context.mounted) {
      await guard(
        context,
        () => AdminScope.of(context).removeWorker(worker.id),
      );
    }
  }

  /// Odjava sa svih uređaja: npr. radniku se u smjeni pokvario telefon, a na
  /// drugom ga server ne pušta dok je prijavljen na prvom.
  Future<void> _logout(BuildContext context, Worker worker) async {
    final ok = await confirm(
      context,
      title: 'Odjaviti sa uređaja?',
      action: 'Odjavi',
      content: Text(
        '${worker.name} se odjavljuje sa svih telefona i računara. Može se odmah '
        'ponovo prijaviti svojim PIN-om, na bilo kojem uređaju.\n\n'
        'Unosi koje telefon još nije poslao šalju se tek kad se na njemu neko '
        'ponovo prijavi.',
      ),
    );
    if (!ok || !context.mounted) return;
    final data = AdminScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    var count = 0;
    final done = await guard(
      context,
      () async => count = await data.logoutWorker(worker.id),
    );
    if (!done) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          count == 0
              ? '${worker.name} nije bio prijavljen ni na jednom uređaju.'
              : '${worker.name} je odjavljen.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          title: 'Radnici',
          children: [
            const Spacer(),
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Novi radnik'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const _WorkerDialog(),
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: AdminLoader<(List<Worker>, bool, bool)>(
            load: (data) async => (
              await data.workers(),
              await data.multiWaiter(),
              await data.kitchenMode(),
            ),
            builder: (context, loaded) {
              final (workers, multiWaiter, kitchen) = loaded;
              if (workers.isEmpty) {
                return const EmptyState(
                  text: 'Još nema radnika. Dodajte prvog i dajte mu PIN.',
                );
              }
              return ListView(
                padding: pagePadding(context),
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Card(
                        child: Column(
                          children: [
                            for (final (i, w) in workers.indexed) ...[
                              if (i > 0) const Divider(),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  10,
                                  10,
                                  10,
                                ),
                                child: _WorkerRow(
                                  worker: w,
                                  multiWaiter: multiWaiter,
                                  kitchen: kitchen,
                                  menu: _WorkerMenu(
                                    onPin: () => showDialog<void>(
                                      context: context,
                                      builder: (_) => _PinDialog(worker: w),
                                    ),
                                    onLogout: () => _logout(context, w),
                                    onRemove: () => _remove(context, w),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Radnik u listi. Na računaru je sve u jednom redu; na telefonu su uloga i oznaka
/// šefa ispod imena, da ime uvijek ima mjesta.
class _WorkerRow extends StatelessWidget {
  const _WorkerRow({
    required this.worker,
    required this.multiWaiter,
    required this.kitchen,
    required this.menu,
  });

  final Worker worker;
  final bool multiWaiter;
  final bool kitchen;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
    final waiter = worker.role == WorkerRole.konobar;
    final avatar = CircleAvatar(
      radius: 18,
      backgroundColor: SankoColors.navy,
      child: Text(
        worker.name.substring(0, 1).toUpperCase(),
        style: const TextStyle(
          color: SankoColors.brass,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    final name = waiter
        ? _StatsLink(worker: worker)
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              worker.name,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          );
    final controls = [
      if (multiWaiter && waiter) _LeadChip(worker: worker),
      _RoleButton(worker: worker, kitchen: kitchen),
    ];
    if (!isCompact(context)) {
      return Row(
        children: [
          avatar,
          const SizedBox(width: 8),
          Expanded(child: name),
          ...controls,
          menu,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            avatar,
            const SizedBox(width: 8),
            Expanded(child: name),
            menu,
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 42),
          child: Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            // Uloga prva, pa oznaka šefa.
            children: controls.reversed.toList(),
          ),
        ),
      ],
    );
  }
}

/// Ime konobara sa vezom na njegovu statistiku.
class _StatsLink extends StatelessWidget {
  const _StatsLink({required this.worker});

  final Worker worker;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => WorkerStatsPage.open(context, worker),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                worker.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.insights_outlined,
                    size: 15,
                    color: WaiterColors.brassText,
                  ),
                  SizedBox(width: 4),
                  Text(
                    'Statistika',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: WaiterColors.brassText,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rjeđe radnje nad radnikom, u meniju da red ostane pregledan i na telefonu.
class _WorkerMenu extends StatelessWidget {
  const _WorkerMenu({
    required this.onPin,
    required this.onLogout,
    required this.onRemove,
  });

  final VoidCallback onPin;
  final VoidCallback onLogout;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    PopupMenuItem<VoidCallback> item(
      VoidCallback action,
      IconData icon,
      String label, {
      Color color = SankoColors.ink,
    }) => PopupMenuItem(
      value: action,
      height: 46,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Još',
      icon: const Icon(Icons.more_vert, color: SankoColors.muted),
      position: PopupMenuPosition.under,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        item(onPin, Icons.pin_outlined, 'Novi PIN'),
        item(onLogout, Icons.phonelink_erase_outlined, 'Odjavi sa uređaja'),
        const PopupMenuDivider(),
        item(
          onRemove,
          Icons.delete_outline,
          'Obriši radnika',
          color: Theme.of(context).colorScheme.error,
        ),
      ],
    );
  }
}

/// Kasa način: oznaka šefa smjene. Šef otvara smjenu i broji pare; može je i
/// preuzeti od drugog. Lokal bez kasa načina je ne koristi.
class _LeadChip extends StatelessWidget {
  const _LeadChip({required this.worker});

  final Worker worker;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message:
            'Šef smjene otvara smjenu, broji stanje i pare. '
            'Važi za lokal sa više konobara u smjeni.',
        child: FilterChip(
          label: const Text('Šef smjene'),
          selected: worker.canLead,
          onSelected: (lead) => guard(
            context,
            () => AdminScope.of(context).setWorkerLead(worker.id, lead),
          ),
        ),
      ),
    );
  }
}

/// Uloga radnika; klik je mijenja.
class _RoleButton extends StatelessWidget {
  const _RoleButton({required this.worker, this.kitchen = false});

  final Worker worker;

  /// Lokal sa kuhinjom nudi i ulogu kuhar.
  final bool kitchen;

  Future<void> _change(BuildContext context, WorkerRole role) async {
    if (role == worker.role) return;
    final ok = await confirm(
      context,
      title: '${worker.name}: ${role.label}?',
      action: 'Promijeni',
      content: const Text(
        'Radnik se odjavljuje sa telefona i pri sljedećoj prijavi vidi ekran nove uloge.',
      ),
    );
    if (ok && context.mounted) {
      await guard(
        context,
        () => AdminScope.of(context).setWorkerRole(worker.id, role),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<WorkerRole>(
      tooltip: 'Uloga',
      onSelected: (role) => _change(context, role),
      itemBuilder: (_) => [
        for (final role in WorkerRole.values)
          if (role != WorkerRole.kuhar || kitchen || worker.role == role)
            CheckedPopupMenuItem(
              value: role,
              checked: role == worker.role,
              child: Text(role.label),
            ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tag(worker.role.label),
            const Icon(Icons.arrow_drop_down, color: SankoColors.muted),
          ],
        ),
      ),
    );
  }
}

/// Radnik je zaboravio PIN: gazda mu daje novi. Stari se ne može vidjeti, jer se
/// čuva samo šifrovan.
class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.worker});

  final Worker worker;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();
  String? _saved;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pin = _pin.text;
    final ok = await guard(
      context,
      () => AdminScope.of(context).setWorkerPin(widget.worker.id, pin),
    );
    if (ok && mounted) setState(() => _saved = pin);
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    if (saved != null) {
      return AlertDialog(
        title: Text('Novi PIN: ${widget.worker.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              saved,
              style: const TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w800,
                letterSpacing: 10,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Recite ga radniku. Poslije zatvaranja se više ne vidi.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Gotovo'),
          ),
        ],
      );
    }
    return AlertDialog(
      scrollable: true,
      title: Text('Novi PIN: ${widget.worker.name}'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Stari PIN se ne može vidjeti: čuva se samo šifrovan. Dajte radniku '
              'novi. Radnik se odjavljuje sa telefona i prijavljuje novim PIN-om.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pin,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 4,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Novi PIN (4 cifre)',
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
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
          onPressed: _pin.text.length == 4 ? _save : null,
          child: const Text('Postavi PIN'),
        ),
      ],
    );
  }
}

class _WorkerDialog extends StatefulWidget {
  const _WorkerDialog();

  @override
  State<_WorkerDialog> createState() => _WorkerDialogState();
}

class _WorkerDialogState extends State<_WorkerDialog> {
  final _name = TextEditingController();
  final _pin = TextEditingController();
  var _role = WorkerRole.konobar;

  /// Lokal sa kuhinjom nudi i ulogu kuhar.
  bool _kitchen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final kitchen = await AdminScope.of(context).kitchenMode();
      if (mounted) setState(() => _kitchen = kitchen);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final saved = await guard(
      context,
      () => AdminScope.of(
        context,
      ).addWorker(name: _name.text, pin: _pin.text, role: _role),
    );
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Novi radnik'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Ime'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _pin,
              keyboardType: TextInputType.number,
              maxLength: 4,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'PIN (4 cifre)',
                helperMaxLines: 2,
                helperText: 'PIN se kasnije ne može vidjeti; zapišite ga.',
              ),
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<WorkerRole>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(
                    value: WorkerRole.konobar,
                    label: Text('Konobar'),
                  ),
                  const ButtonSegment(
                    value: WorkerRole.sank,
                    label: Text('Šank'),
                  ),
                  if (_kitchen)
                    const ButtonSegment(
                      value: WorkerRole.kuhar,
                      label: Text('Kuhar'),
                    ),
                ],
                selected: {_role},
                onSelectionChanged: (v) => setState(() => _role = v.single),
              ),
            ),
            const SizedBox(height: 6),
            Text(switch (_role) {
              WorkerRole.konobar =>
                'Kuca narudžbe za stolom i vodi knjigu šanka.',
              WorkerRole.sank =>
                'Na šanku prima narudžbe i označava ih kao gotove.',
              WorkerRole.kuhar =>
                'U kuhinji prima jela iz narudžbi i javlja konobaru kad su '
                    'gotova. Pića i dalje idu na šank.',
            }, style: const TextStyle(color: SankoColors.muted, fontSize: 13)),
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
