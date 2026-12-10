import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../common.dart';
import '../format.dart';
import 'home_tiles.dart';
import 'kasa_screens.dart';
import 'narudzba_screen.dart';
import 'sank_screen.dart';
import 'scope.dart';
import 'waiter_gate.dart';

/// Prvi ekran nakon prijave: šank vidi narudžbe. Konobar prvo započinje smjenu,
/// pa onda bira narudžbu ili obračun. Bez narudžbi odmah ide obračun.
class WorkerHome extends StatelessWidget {
  const WorkerHome({super.key, required this.worker});

  final Worker worker;

  @override
  Widget build(BuildContext context) {
    // Bez narudžbi (računar) i konobar i šank vode samo obračun smjene.
    if (!WaiterOptions.ordersOf(context)) return WaiterGate(worker: worker);
    if (worker.role == WorkerRole.sank) return SankScreen(worker: worker);
    // Kuhar vidi samo jela iz narudžbi.
    if (worker.role == WorkerRole.kuhar) {
      return SankScreen(worker: worker, kitchen: true);
    }
    return Loader<Shift?>(
      load: (repo) => repo.openShift(),
      builder: (context, shift) {
        // Telefon ne vodi smjenu ovog konobara: u kasa načinu se pridružuje šefu.
        if (shift == null || shift.workerId != worker.id) {
          return KasaGate(worker: worker, local: shift);
        }
        return _ChiefHome(worker: worker, shift: shift);
      },
    );
  }
}

/// Početna konobara koji vodi smjenu: nova narudžba, moje narudžbe i obračun; u
/// kasa načinu i konobari u smjeni.
class _ChiefHome extends StatefulWidget {
  const _ChiefHome({required this.worker, required this.shift});

  final Worker worker;
  final Shift shift;

  @override
  State<_ChiefHome> createState() => _ChiefHomeState();
}

class _ChiefHomeState extends State<_ChiefHome> {
  /// Lokal radi sa više konobara u smjeni; tada šef vidi pločicu Konobari.
  bool _kasa = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final sync = SyncScope.of(context);
      final repo = RepoScope.of(context);
      final shift = await sync.venueShift(widget.worker);
      if (!mounted || !(shift?.kasaMode ?? false)) return;
      // Smjenu je u međuvremenu preuzeo drugi šef: telefon je pušta.
      if (shift!.shiftId == widget.shift.id && !shift.chief) {
        final local = await repo.shiftById(widget.shift.id);
        if (mounted) await sync.releaseIfTakenOver(widget.worker, local);
        return;
      }
      setState(() => _kasa = true);
    });
  }

  void _open(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final worker = widget.worker;
    final hasBar = SyncScope.of(context).hasBar;
    return Scaffold(
      body: Column(
        children: [
          WaiterHeader(
            name: worker.name,
            children: [
              const SizedBox(height: 4),
              Text(
                'Smjena ${widget.shift.seq} · od ${fmtTime(widget.shift.openedAt)}',
                style: const TextStyle(color: Colors.white70, fontSize: 15),
              ),
              HomeStats(worker: worker, shiftId: widget.shift.id),
            ],
          ),
          ReadableExpanded(
            child: SafeArea(
              top: false,
              child: HomeGrid(
                hero: HeroTile(
                  title: 'Nova narudžba',
                  subtitle: hasBar
                      ? 'Kucanje za stolom, šalje se na šank'
                      : 'Kucanje za stolom; gotove označavate sami',
                  icon: Icons.receipt_long_outlined,
                  color: ModeColors.narudzba,
                  onTap: () => _open(
                    NarudzbaScreen(worker: worker, shiftId: widget.shift.id),
                  ),
                ),
                tiles: [
                  SmallTile(
                    title: 'Moje narudžbe',
                    subtitle: 'U toku, gotove, storno',
                    icon: Icons.list_alt_outlined,
                    color: ModeColors.narudzba,
                    onTap: () => _open(
                      MojeNarudzbeScreen(
                        worker: worker,
                        shiftId: widget.shift.id,
                      ),
                    ),
                  ),
                  SmallTile(
                    title: 'Obračun',
                    subtitle: 'Rashod, stanje, predaja',
                    icon: Icons.calculate_outlined,
                    color: ModeColors.stanje,
                    onTap: () => _open(WaiterGate(worker: worker)),
                  ),
                  if (_kasa)
                    SmallTile(
                      title: 'Konobari',
                      subtitle: 'Ko radi i koliko je prodao',
                      icon: Icons.groups_outlined,
                      color: ModeColors.rashod,
                      onTap: () => _open(
                        ShiftWorkersScreen(
                          worker: worker,
                          shiftId: widget.shift.id,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
