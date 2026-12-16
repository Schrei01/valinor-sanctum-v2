import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../domain/monthly_balance.dart';
import '../domain/reports_store.dart';

/// Replay the same layers and outflows as Catalog, using the last PVP
/// recorded before each local cutoff, never today's price for an old month.
Future<void> loadMonthlyStock(
  DatabaseExecutor db,
  List<BalanceBuilder> builders,
) async {
  final rows = await db.rawQuery('''
 WITH movements(doc,product,units,cost) AS (
 SELECT m.document_id,m.product_id,m.quantity_delta,l.total_cost_minor
 FROM inventory_movements m JOIN cost_layers l ON l.inbound_movement_id=m.id
 UNION ALL SELECT document_id,product_id,initial_quantity,total_cost_minor FROM inventory_opening_layers
 UNION ALL SELECT document_id,product_id,-quantity,-cost_minor FROM sale_outflows
 UNION ALL SELECT event_id,product_id,-quantity,-cost_minor FROM event_products
 UNION ALL SELECT document_id,product_id,-quantity,-cost_minor FROM stock_adjustments
 UNION ALL SELECT correction_id,product_id,-outbound_quantity,-outbound_cost_minor FROM purchase_correction_lines
 )
 SELECT d.occurred_at_utc stamp,m.product,m.units,m.cost,NULL price,0 seq
 FROM movements m JOIN business_documents d ON d.id=m.doc AND d.status='posted'
 JOIN journal_entries j ON j.document_id=d.id AND j.status='posted'
 UNION ALL SELECT recorded_at_utc,product_id,0,0,price_minor,id FROM product_price_history
 ORDER BY stamp,seq
 ''');
  final events =
      rows
          .map((r) => (bogotaTime(DateTime.parse(r['stamp'] as String)), r))
          .toList()
        ..sort((a, b) {
          final t = a.$1.compareTo(b.$1);
          return t != 0
              ? t
              : (a.$2['seq'] as int).compareTo(b.$2['seq'] as int);
        });
  for (final builder in builders) {
    final units = <String, int>{}, prices = <String, int>{};
    var i = 0, cost = BigInt.zero;
    bool seen = false;
    for (final month in builder.months.values) {
      final end = month.current
          ? DateTime.utc(
              builder.now.year,
              builder.now.month,
              builder.now.day,
              builder.now.hour,
              builder.now.minute + 1,
            )
          : DateTime.utc(month.date.year, month.date.month + 1);
      while (i < events.length && events[i].$1.isBefore(end)) {
        final r = events[i++].$2;
        final id = r['product'] as String;
        if (r['price'] != null) {
          prices[id] = r['price'] as int;
          continue;
        }
        seen = true;
        units[id] = (units[id] ?? 0) + (r['units'] as int);
        cost += BigInt.from(r['cost'] as int);
      }
      if (!seen ||
          !month.tracked ||
          cost.isNegative ||
          units.values.any((n) => n < 0)) {
        continue;
      }
      month.stockCost = reportMinor(cost);
      if (units.keys.any((id) => units[id]! > 0 && !prices.containsKey(id))) {
        continue;
      }
      month.stockRetail = reportMinor(
        units.entries.fold(
          BigInt.zero,
          (total, e) =>
              total + BigInt.from(e.value) * BigInt.from(prices[e.key] ?? 0),
        ),
      );
    }
  }
}
