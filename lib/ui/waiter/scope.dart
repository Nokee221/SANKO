import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/repository.dart';
import '../../sync/waiter_sync.dart';
import '../common.dart';

/// Daje lokalnu bazu telefona stablu i ponovo gradi zavisne widgete kad se podaci promijene.
class RepoScope extends InheritedNotifier<Repository> {
  const RepoScope({super.key, required Repository repo, required super.child})
    : super(notifier: repo);

  static Repository of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RepoScope>()!.notifier!;
}

/// Daje vezu sa serverom stablu; zavisni widgeti prate stanje prijave i slanja.
class SyncScope extends InheritedNotifier<WaiterSync> {
  const SyncScope({super.key, required WaiterSync sync, required super.child})
    : super(notifier: sync);

  static WaiterSync of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SyncScope>()!.notifier!;
}

/// Šta aplikacija za radnike nudi na ovom uređaju.
class WaiterOptions extends InheritedWidget {
  const WaiterOptions({super.key, required this.orders, required super.child});

  /// Narudžbe sa stola na šank. Na računaru ih nema: radnik vodi samo obračun.
  final bool orders;

  static bool ordersOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WaiterOptions>()?.orders ??
      true;

  @override
  bool updateShouldNotify(WaiterOptions oldWidget) =>
      orders != oldWidget.orders;
}

/// Učitava podatke iz lokalne baze telefona.
class Loader<T> extends ScopedLoader<Repository, T> {
  const Loader({super.key, required super.load, required super.builder});

  @override
  Repository sourceOf(BuildContext context) => RepoScope.of(context);
}

/// Osvježava sa servera i kratko javi ishod.
Future<void> refreshWithMessage(
  BuildContext context, {
  bool quiet = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final error = await SyncScope.of(context).refresh(images: true);
  if (quiet && error == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(error ?? 'Artikli su osvježeni'),
      ),
    );
}

/// Odjava radnika: nazad na ekran za PIN, a prijava se briše i na serveru, da se
/// radnik može prijaviti na drugom uređaju.
void logOut(BuildContext context, {String? message}) {
  final sync = SyncScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  Navigator.popUntil(context, (r) => r.isFirst);
  unawaited(sync.logout());
  if (message != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Odjava na dugme: kad nešto sa telefona nije stiglo na server, radnik to vidi i
/// odluči prije odjave (bug 5 iz izvještaja 07.12.).
Future<void> askLogOut(BuildContext context) async {
  final unsent = await SyncScope.of(context).unsentBeforeLogout();
  if (!context.mounted) return;
  if (unsent != null) {
    final ok = await confirm(
      context,
      title: 'Nije sve poslano',
      action: 'Odjavi se ipak',
      content: Text(unsent),
    );
    if (!ok || !context.mounted) return;
  }
  logOut(context);
}
