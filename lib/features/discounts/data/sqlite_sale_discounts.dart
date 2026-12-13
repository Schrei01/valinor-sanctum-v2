import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../../core/infrastructure/database/app_database.dart';
import '../../../core/infrastructure/database/schema.dart';
import '../../inventory/domain/inventory_store.dart';
import '../../memberships/domain/membership.dart';
import '../../quick_sales/domain/account_voucher.dart';
import '../../quick_sales/domain/quick_sales_store.dart';
import '../domain/discount_store.dart';

abstract final class SqliteSaleDiscounts {
  static Never fail(String message) =>
      throw QuickSalesValidationException(message);
  static Map<String, Object?> ruleFact(DiscountCode code) =>
      {...code.toJson()}..remove('usedCount');

  static Future<DiscountCode> read(DatabaseExecutor txn, String id) async {
    final rows = await txn.rawQuery(
      '''SELECT c.*, (SELECT count(*) FROM sale_discount_redemptions WHERE code_id=c.id) used_count
      FROM discount_codes c WHERE c.id=?''',
      [id],
    );
    if (rows.length != 1) fail('El código de descuento ya no existe.');
    final r = rows.single;
    return DiscountCode(
      id: r['id'] as String,
      code: r['code'] as String,
      kind: DiscountKind.values.byName(r['kind'] as String),
      value: r['value'] as int,
      categoryIds: (jsonDecode(r['category_ids_json'] as String) as List)
          .cast<String>(),
      startsAtUtc: r['starts_at_utc'] == null
          ? null
          : DateTime.parse(r['starts_at_utc'] as String).toUtc(),
      endsAtUtc: r['ends_at_utc'] == null
          ? null
          : DateTime.parse(r['ends_at_utc'] as String).toUtc(),
      maxUses: r['max_uses'] as int?,
      isActive: r['is_active'] == 1,
      revision: r['revision'] as int,
      usedCount: r['used_count'] as int,
    );
  }

  static Future<void> validateRule(
    DatabaseExecutor txn,
    DiscountCode snapshot,
    DateTime occurred,
  ) async {
    final current = await read(txn, snapshot.id);
    if (jsonEncode(ruleFact(current)) != jsonEncode(ruleFact(snapshot))) {
      fail(
        'El código de descuento cambió. Quita el código y vuelve a aplicarlo.',
      );
    }
    if (!current.availableAt(DateTime.now().toUtc()) ||
        !current.availableAt(occurred)) {
      fail(
        'El código de descuento está inactivo, vencido, aún no inicia o agotó sus usos.',
      );
    }
  }

  static Future<void> prepare(
    DatabaseExecutor txn,
    QuickSaleAccount account,
    String requestId,
    DateTime at,
  ) async {
    final rule = account.discount;
    if (rule == null) {
      if (account.lines.any((l) => l.discountMinor != 0)) {
        fail('Revisa el descuento de la cuenta.');
      }
      return;
    }
    if (account.lines.any((l) => l.useVoucher || l.voucherMinor > 0)) {
      fail('Usa un código de descuento o el bono de membresía en esta cuenta.');
    }
    await validateRule(txn, rule, at);
    final items = {
      for (final r in await txn.query('catalog_items'))
        r['id'] as String: r['category_id'] as String?,
    };
    final expected = allocateDiscount(rule, [
      for (final l in account.lines)
        DiscountLine(
          id: l.id,
          categoryId: items[l.productId],
          grossMinor: lineGross(l),
        ),
    ]);
    if (account.lines.any((l) => l.discountMinor != (expected[l.id] ?? 0))) {
      fail(
        'El descuento cambió con los productos de la cuenta. Vuelve a aplicarlo.',
      );
    }
    final total = account.lines.fold(0, (n, l) => n + l.discountMinor);
    if (total <= 0) fail('El código no aplica a los productos de esta cuenta.');
    await txn.insert('sale_discount_plans', {
      'request_id': requestId,
      'account_id': account.id,
      'code_id': rule.id,
      'command_id': InventoryIds.next(),
      'occurred_at_utc': at.toIso8601String(),
      'amount_minor': total,
      'rule_json': jsonEncode(rule.toJson()),
      'allocations_json': jsonEncode([
        for (final l in account.lines)
          if (l.discountMinor > 0)
            {
              'lineId': l.id,
              'productId': l.productId,
              'amountMinor': l.discountMinor,
            },
      ]),
    });
  }

  static Future<void> validatePrepared(
    DatabaseExecutor txn,
    String requestId,
  ) async {
    final plans = await txn.query(
      'sale_discount_plans',
      where: 'request_id=?',
      whereArgs: [requestId],
    );
    if (plans.isEmpty) return;
    final p = plans.single;
    final rule = DiscountCode.fromJson(
      jsonDecode(p['rule_json'] as String) as Map<String, dynamic>,
    );
    await validateRule(
      txn,
      rule,
      DateTime.parse(p['occurred_at_utc'] as String).toUtc(),
    );
    final lines = await txn.rawQuery(
      '''SELECT l.*,p.category_id FROM quick_sales_lines l
      LEFT JOIN catalog_items p ON p.id=l.product_id WHERE l.account_id=? ORDER BY l.sequence''',
      [p['account_id']],
    );
    final expected = allocateDiscount(rule, [
      for (final l in lines)
        DiscountLine(
          id: l['id'] as String,
          categoryId: l['category_id'] as String?,
          grossMinor:
              BigInt.from(l['unit_price_minor'] as int) *
              BigInt.parse(l['quantity_text'] as String),
        ),
    ]);
    if (lines.any((l) => l['discount_minor'] != (expected[l['id']] ?? 0))) {
      fail(
        'Cambió la categoría de un producto. Libera y revisa el descuento de la cuenta.',
      );
    }
  }

  static Future<int> settle(
    AppDatabase app,
    Transaction txn,
    String requestId,
    QuickSaleResult sale, {
    required bool synthetic,
  }) async {
    final plans = await txn.query(
      'sale_discount_plans',
      where: 'request_id=?',
      whereArgs: [requestId],
    );
    if (plans.isEmpty) return 0;
    final p = plans.single, amount = p['amount_minor'] as int;
    final prior = await txn.query(
      'sale_discount_redemptions',
      where: 'request_id=?',
      whereArgs: [requestId],
    );
    if (prior.isNotEmpty) return amount;
    await validatePrepared(txn, requestId);
    final receivable = (await txn.query(
      'customer_receivables',
      where: 'origin_document_id=?',
      whereArgs: [sale.saleDocumentId],
    )).single;
    final now = DateTime.now().toUtc().toIso8601String(),
        cmd = p['command_id'] as String;
    if ((await txn.query(
      'command_log',
      where: 'id=?',
      whereArgs: [cmd],
    )).isNotEmpty) {
      fail('El identificador del descuento pertenece a otra operación.');
    }
    final accounts = await txn.query(
      'ledger_accounts',
      where: "id='sales:discount-allowance'",
    );
    if (accounts.isEmpty) {
      await txn.insert('ledger_accounts', {
        'id': 'sales:discount-allowance',
        'code': 'SALES:DISCOUNT',
        'name': 'Descuentos sobre ventas',
        'class': 'revenue',
        'role': 'sales_discount',
        'is_active': 1,
      });
    } else if (accounts.single['class'] != 'revenue' ||
        accounts.single['role'] != 'sales_discount' ||
        accounts.single['is_active'] != 1) {
      fail('La cuenta contable de descuentos no está disponible.');
    }
    final doc = InventoryIds.next(),
        entry = InventoryIds.next(),
        profile = (await txn.query('app_profile')).single;
    await txn.insert('command_log', {
      'id': cmd,
      'command_type': 'sale_discount',
      'payload_hash': DatabaseSchema.checksum(jsonEncode(p)),
      'actor_id': 'system:local-operator',
      'response_json': jsonEncode({
        'requestId': requestId,
        'documentId': doc,
        'amountMinor': amount,
      }),
      'response_version': 1,
      'committed_at_utc': now,
      'authorization_policy_version': 'development-single-user-v1',
    });
    final at = DateTime.parse(p['occurred_at_utc'] as String).toUtc();
    await txn.insert('business_documents', {
      'id': doc,
      'command_id': cmd,
      'command_sequence': 0,
      'profile_id': profile['profile_id'],
      'actor_id': 'system:local-operator',
      'type': 'customer_collection',
      'status': 'draft',
      'occurred_at_utc': at.toIso8601String(),
      'business_date': membershipDay(at).toIso8601String().substring(0, 10),
      'recorded_at_utc': now,
      'source_kind': synthetic ? 'synthetic' : 'native',
      'date_quality': 'documented',
    });
    await txn.insert('sale_discount_redemptions', {
      'document_id': doc,
      'request_id': requestId,
      'code_id': p['code_id'],
      'receivable_id': receivable['id'],
      'amount_minor': amount,
    });
    await txn.insert('journal_entries', {
      'id': entry,
      'document_id': doc,
      'status': 'draft',
      'cost_completeness': 'not_applicable',
    });
    for (final part in [
      ('sales:discount-allowance', amount, 0),
      (receivable['control_account_id'] as String, 0, amount),
    ].indexed) {
      await txn.insert('journal_lines', {
        'id': InventoryIds.next(),
        'entry_id': entry,
        'sequence': part.$1,
        'account_id': part.$2.$1,
        'debit_minor': part.$2.$2,
        'credit_minor': part.$2.$3,
      });
    }
    await txn.update(
      'business_documents',
      {'status': 'posted'},
      where: 'id=?',
      whereArgs: [doc],
    );
    await txn.update(
      'journal_entries',
      {'status': 'posted', 'posted_at_utc': now},
      where: 'id=?',
      whereArgs: [entry],
    );
    return amount;
  }

  static QuickSaleResult visible(
    QuickSaleResult raw,
    int amount,
    String? code,
  ) => QuickSaleResult(
    commandId: raw.commandId,
    saleDocumentId: raw.saleDocumentId,
    collectionDocumentId: raw.collectionDocumentId,
    totalMinor: raw.totalMinor - amount,
    totalCostMinor: raw.totalCostMinor,
    creditMinor: raw.creditMinor - amount,
    voucherMinor: raw.voucherMinor,
    customerName: raw.customerName,
    debtorId: raw.debtorId,
    discountMinor: amount,
    discountCode: code,
  );
}
