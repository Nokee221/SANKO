import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/errors.dart';
import '../common.dart';
import '../role_screen.dart';
import '../theme.dart';
import 'number_pad.dart';
import 'scope.dart';
import 'worker_home.dart';

/// Prijava konobara PIN-om od 4 cifre, u lokal čiji je kod unesen na ovom telefonu.
class PinScreen extends StatefulWidget {
  const PinScreen({super.key});

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  String _pin = '';
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// PIN sa tastature računara, bez obzira na fokus (bug 16 iz izvještaja 07.12.);
  /// samo dok je ovaj ekran na vrhu (ne iza prijavljenog radnika ili dijaloga).
  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent || !mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final char = event.character;
    final digit =
        numpadDigits[event.logicalKey] ??
        (char != null && RegExp(r'^[0-9]$').hasMatch(char) ? char : null);
    if (digit != null) {
      _onDigit(digit);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _backspace();
      return true;
    }
    return false;
  }

  void _backspace() => setState(() {
    if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
  });

  Future<void> _onDigit(String d) async {
    if (_busy || _pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < 4) return;

    setState(() => _busy = true);
    try {
      final worker = await SyncScope.of(context).login(_pin);
      if (!mounted) return;
      setState(() {
        _pin = '';
        _busy = false;
      });
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => WorkerHome(worker: worker)));
    } on SankoException catch (e) {
      if (!mounted) return;
      setState(() {
        _pin = '';
        _busy = false;
        _error = e.message;
      });
    }
  }

  Future<void> _changeVenue() async {
    final sync = SyncScope.of(context);
    final ok = await confirm(
      context,
      title: 'Promijeniti lokal?',
      action: 'Promijeni',
      content: const Text('Telefon će tražiti novi kod lokala.'),
    );
    if (ok) await sync.setVenueCode(null);
  }

  @override
  Widget build(BuildContext context) {
    final sync = SyncScope.of(context);
    // Nizak ekran telefona (npr. 16:9): manji razmak iznad PIN-a, da tipke stanu.
    final compact = MediaQuery.sizeOf(context).height < 740;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Svijetle ikone statusne trake na tamnoj podlozi.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: SankoColors.navy,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 16,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Wordmark(),
                    const SizedBox(height: 6),
                    Text(
                      sync.venueName ?? 'Lokal ${sync.venueCode}',
                      style: const TextStyle(
                        color: SankoColors.brass,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: compact ? 12 : 36),
                    const Text(
                      'Unesite svoj PIN',
                      style: TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < 4; i++)
                          Container(
                            width: 16,
                            height: 16,
                            margin: const EdgeInsets.symmetric(horizontal: 11),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length ? SankoColors.brass : null,
                              border: Border.all(
                                color: i < _pin.length
                                    ? SankoColors.brass
                                    : Colors.white38,
                                width: 1.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(
                      height: compact ? 48 : 60,
                      child: Center(
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: SankoColors.brass,
                                ),
                              )
                            : Text(
                                _error ?? '',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: SankoColors.failed,
                                  fontSize: 15,
                                ),
                              ),
                      ),
                    ),
                    NumberPad(
                      dark: true,
                      keyboard: false,
                      onDigit: _onDigit,
                      onBackspace: _backspace,
                    ),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: _busy ? null : _changeVenue,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white54,
                      ),
                      child: Text('Promijeni lokal (${sync.venueCode})'),
                    ),
                    // Isti uređaj koristi i gazda (npr. jedan računar na šanku).
                    if (PhoneRoleScope.maybeOf(context) case final roles?)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => roles.switchTo(PhoneRole.owner),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white54,
                        ),
                        child: const Text('Gazda? Prijava e-mailom'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Znak i naziv aplikacije na tamnoj podlozi.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/brand/logo.png',
          width: 84,
          height: 84,
          filterQuality: FilterQuality.medium,
        ),
        const SizedBox(height: 14),
        const Text(
          'Šanko',
          style: TextStyle(
            color: Colors.white,
            fontSize: 44,
            height: 1.1,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.5,
          ),
        ),
      ],
    );
  }
}
