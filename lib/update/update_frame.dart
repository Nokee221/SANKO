import 'package:flutter/material.dart';

import '../ui/theme.dart';
import 'app_updater.dart';

/// Daje početnim ekranima ažuriranje; postoji samo u instaliranoj aplikaciji na računaru.
class UpdateScope extends InheritedNotifier<AppUpdater> {
  const UpdateScope({
    super.key,
    required AppUpdater updater,
    required super.child,
  }) : super(notifier: updater);

  static AppUpdater? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UpdateScope>()?.notifier;
}

/// Traka „Nova verzija je spremna” ispod početnog ekrana. Ekrani prijavljenog radnika
/// se otvaraju iznad početnog, pa je konobar ne vidi dok radi.
class UpdateFrame extends StatelessWidget {
  const UpdateFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final updater = UpdateScope.maybeOf(context);
    if (updater == null) return child;
    final release = updater.offer;
    final blocked = release != null && updater.required;
    return Column(
      children: [
        // Ekran ostaje na istom mjestu u stablu, da traka ne obriše ono što je ukucano.
        Expanded(
          child: ExcludeFocus(
            excluding: blocked,
            child: AbsorbPointer(absorbing: blocked, child: child),
          ),
        ),
        if (release != null) _UpdateBar(updater: updater, release: release),
      ],
    );
  }
}

class _UpdateBar extends StatelessWidget {
  const _UpdateBar({required this.updater, required this.release});

  final AppUpdater updater;
  final AppRelease release;

  @override
  Widget build(BuildContext context) {
    final detail =
        updater.error ??
        (updater.installing
            ? 'Aplikacija će se zatvoriti i sama ponovo otvoriti.'
            : updater.required
            ? 'Ova verzija više ne radi sa serverom. Ažurirajte da nastavite.'
            : release.notes.isEmpty
            ? 'Traje manje od minute. Podaci ostaju sačuvani.'
            : release.notes);
    return Material(
      color: SankoColors.navyRaised,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
        child: Row(
          children: [
            const Icon(Icons.system_update_alt, color: SankoColors.brass),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Nova verzija ${release.version} je spremna',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: updater.error == null
                          ? Colors.white70
                          : SankoColors.failed,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (!updater.required && !updater.installing)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
                onPressed: updater.postpone,
                child: const Text('Kasnije'),
              ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: SankoColors.brass,
                foregroundColor: SankoColors.navy,
              ),
              onPressed: updater.installing ? null : updater.install,
              child: Text(updater.installing ? 'Ažuriranje…' : 'Ažuriraj'),
            ),
          ],
        ),
      ),
    );
  }
}
