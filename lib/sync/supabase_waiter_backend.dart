import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/kasa.dart';
import '../data/models.dart';
import '../data/orders.dart';
import '../data/repository.dart';
import 'remote_shift.dart';
import 'supabase_errors.dart';
import 'waiter_backend.dart';

const _deviceIdKey = 'device_id';
const _tokenKey = 'session_token';

/// Telefon nema Supabase nalog. Prijava kodom lokala i PIN-om vraća tajni token,
/// koji se čuva na telefonu i šalje uz svaki sljedeći poziv.
class SupabaseWaiterBackend implements WaiterBackend {
  SupabaseWaiterBackend(this._client, this._repo);

  final SupabaseClient _client;
  final Repository _repo;

  /// Slučajna oznaka ovog telefona, napravljena pri prvoj prijavi.
  Future<String> _deviceId() async {
    var id = await _repo.meta(_deviceIdKey);
    if (id == null) {
      id = const Uuid().v4();
      await _repo.setMeta(_deviceIdKey, id);
    }
    return id;
  }

  @override
  Future<LoginResult> login(String venueCode, String pin) =>
      supabaseCall(() async {
        final r =
            await _client.rpc(
                  'waiter_login',
                  params: {
                    'p_venue_code': venueCode,
                    'p_pin': pin,
                    'p_device_id': await _deviceId(),
                  },
                )
                as Map<String, dynamic>;
        if (r['ok'] != true) {
          return LoginResult.rejected(
            r['error'] as String,
            code: r['code'] as String?,
          );
        }
        await _repo.setMeta(_tokenKey, r['token'] as String);
        return LoginResult.ok(
          workerId: r['worker']['id'] as String,
          workerName: r['worker']['name'] as String,
          venueName: r['venue']['name'] as String,
          role: WorkerRole.parse(r['worker']['role']),
        );
      });

  @override
  Future<RemoteShift> startShift(String newShiftId) => supabaseCall(() async {
    final shift = await _client.rpc(
      'start_shift',
      params: {
        'p_token': await _repo.meta(_tokenKey),
        'p_shift_id': newShiftId,
      },
    );
    return RemoteShift.fromJson(shift as Map<String, dynamic>);
  });

  @override
  Future<RemoteShift> startShiftStandIn(String newShiftId) =>
      supabaseCall(() async {
        final shift = await _client.rpc(
          'start_shift_stand_in',
          params: {
            'p_token': await _repo.meta(_tokenKey),
            'p_shift_id': newShiftId,
          },
        );
        return RemoteShift.fromJson(shift as Map<String, dynamic>);
      });

  @override
  Future<RemoteShift> fetchShift(String shiftId) => supabaseCall(() async {
    final shift = await _client.rpc(
      'fetch_shift',
      params: {'p_token': await _repo.meta(_tokenKey), 'p_shift_id': shiftId},
    );
    return RemoteShift.fromJson(shift as Map<String, dynamic>);
  });

  @override
  Future<DateTime?> shiftClosedAt(String shiftId) => supabaseCall(() async {
    final status = await _client.rpc(
      'shift_status',
      params: {'p_token': await _repo.meta(_tokenKey), 'p_shift_id': shiftId},
    );
    if (status == null) return DateTime.now();
    final closedAt = (status as Map<String, dynamic>)['closed_at'];
    return closedAt == null ? null : DateTime.parse(closedAt as String);
  });

  @override
  Future<bool> shiftExists(String shiftId) => supabaseCall(() async {
    final status = await _client.rpc(
      'shift_status',
      params: {'p_token': await _repo.meta(_tokenKey), 'p_shift_id': shiftId},
    );
    return status != null;
  });

  @override
  Future<List<CatalogImage>> fetchImages(List<String> ids) =>
      supabaseCall(() async {
        final rows = await _client.rpc(
          'fetch_images',
          params: {'p_token': await _repo.meta(_tokenKey), 'p_ids': ids},
        );
        return [
          for (final r in rows as List)
            CatalogImage(
              id: r['id'] as String,
              name: r['name'] as String,
              bytes: base64Decode(r['data'] as String),
            ),
        ];
      });

  @override
  Future<void> pushShift(Map<String, Object?> payload) => supabaseCall(
    () async => _client.rpc(
      'sync_shift',
      params: {'p_token': await _repo.meta(_tokenKey), 'p_shift': payload},
    ),
  );

  @override
  Future<Menu> fetchMenu() => supabaseCall(() async {
    final menu = await _client.rpc(
      'waiter_menu',
      params: {'p_token': await _repo.meta(_tokenKey)},
    );
    return Menu.fromJson(menu as Map<String, dynamic>);
  });

  @override
  Future<Order> placeOrder(NewOrder order) => supabaseCall(() async {
    final placed = await _client.rpc(
      'place_order',
      params: {
        'p_token': await _repo.meta(_tokenKey),
        'p_order': order.toPayload(),
      },
    );
    return Order.fromJson(placed as Map<String, dynamic>);
  });

  @override
  Future<List<Order>> fetchOrders({required bool mine}) => supabaseCall(
    () async {
      final rows = await _client.rpc(
        'waiter_orders',
        params: {'p_token': await _repo.meta(_tokenKey), 'p_mine': mine},
      );
      return [
        for (final r in rows as List) Order.fromJson(r as Map<String, dynamic>),
      ];
    },
  );

  @override
  Future<Map<String, int>> fetchShiftOrdered(String shiftId) => supabaseCall(
    () async {
      final rows = await _client.rpc(
        'shift_ordered',
        params: {'p_token': await _repo.meta(_tokenKey), 'p_shift_id': shiftId},
      );
      return {
        for (final e in (rows as Map<String, dynamic>).entries)
          e.key: (e.value as num).toInt(),
      };
    },
  );

  @override
  Future<void> setOrderDone(String orderId, {required bool done}) =>
      supabaseCall(
        () async => _client.rpc(
          'set_order_done',
          params: {
            'p_token': await _repo.meta(_tokenKey),
            'p_order_id': orderId,
            'p_done': done,
          },
        ),
      );

  @override
  Future<List<Order>> fetchKitchenOrders() => supabaseCall(() async {
    return [
      for (final r in await _rpc('kitchen_orders') as List)
        Order.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<void> setKitchenDone(String orderId, {required bool done}) =>
      _rpc('set_kitchen_done', {'p_order_id': orderId, 'p_done': done});

  /// Baza bez skripte za kuhara nema „Nema danas”.
  @override
  Future<Set<String>> fetchSoldOut() async {
    try {
      return {for (final id in await _rpc('sold_out_items') as List) '$id'};
    } on SankoException {
      return const {};
    }
  }

  @override
  Future<void> setSoldOut(String itemId, {required bool soldOut}) =>
      _rpc('set_sold_out', {'p_item_id': itemId, 'p_sold_out': soldOut});

  @override
  Future<Order> claimOrder(String orderId, {required bool claim}) =>
      supabaseCall(() async {
        final row = await _client.rpc(
          'claim_order',
          params: {
            'p_token': await _repo.meta(_tokenKey),
            'p_order_id': orderId,
            'p_claim': claim,
          },
        );
        return Order.fromJson(row as Map<String, dynamic>);
      });

  @override
  Future<Order> cancelOrder(String orderId, String reason) =>
      supabaseCall(() async {
        final row = await _client.rpc(
          'cancel_order',
          params: {
            'p_token': await _repo.meta(_tokenKey),
            'p_order_id': orderId,
            'p_reason': reason,
          },
        );
        return Order.fromJson(row as Map<String, dynamic>);
      });

  Future<Object?> _rpc(String name, [Map<String, Object?> params = const {}]) =>
      supabaseCall(
        () async => _client.rpc(
          name,
          params: {'p_token': await _repo.meta(_tokenKey), ...params},
        ),
      );

  @override
  Future<VenueShift> fetchVenueShift() async =>
      VenueShift.fromJson(await _rpc('venue_shift') as Map<String, dynamic>);

  @override
  Future<VenueShift> joinShift() async =>
      VenueShift.fromJson(await _rpc('join_shift') as Map<String, dynamic>);

  @override
  Future<void> logout() async {
    await _rpc('waiter_logout');
    await _repo.setMeta(_tokenKey, null);
  }

  @override
  Future<void> memberFinish(String shiftId) =>
      _rpc('member_finish', {'p_shift_id': shiftId});

  @override
  Future<void> takeOverShift(String shiftId) =>
      _rpc('take_over_shift', {'p_shift_id': shiftId});

  @override
  Future<List<Order>> fetchMyShiftOrders(String shiftId) async => [
    for (final o
        in await _rpc('my_shift_orders', {'p_shift_id': shiftId}) as List)
      Order.fromJson(o as Map<String, dynamic>),
  ];

  @override
  Future<List<ShiftWorker>> fetchShiftWorkers(String shiftId) async => [
    for (final w
        in await _rpc('shift_members_status', {'p_shift_id': shiftId}) as List)
      ShiftWorker.fromJson(w as Map<String, dynamic>),
  ];

  @override
  Future<List<Order>> fetchCancelledSince(DateTime since) async {
    try {
      return [
        for (final o
            in await _rpc('bar_cancelled', {
                  'p_since': since.toUtc().toIso8601String(),
                })
                as List)
          Order.fromJson(o as Map<String, dynamic>),
      ];
    } on SankoException catch (e) {
      // Baza još bez migracije 20261208020000: šank ne javlja storno, kao do sada.
      if (e.code == 'PGRST202') return const [];
      rethrow;
    }
  }

  @override
  Future<bool> shiftOnThisDevice(String shiftId) async {
    try {
      return await _rpc('shift_on_this_device', {'p_shift_id': shiftId})
          as bool;
    } on SankoException catch (e) {
      // Baza još bez migracije 20261208010000: kao do sada, telefon to sazna pri slanju.
      if (e.code == 'PGRST202') return true;
      rethrow;
    }
  }

  @override
  Future<Map<String, int>> fetchStock() async {
    final rows = await _rpc('waiter_stock') as Map<String, dynamic>;
    return {for (final e in rows.entries) e.key: (e.value as num).toInt()};
  }
}
