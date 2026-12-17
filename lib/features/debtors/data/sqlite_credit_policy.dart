import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../domain/credit_policy.dart';

/// Replay committed commands, not draft totals or backdated business dates.
/// The fixed migration baseline intentionally starts existing debt on Dec 1.
abstract final class SqliteCreditPolicy {
  static Future<CreditBlock?> block(
    DatabaseExecutor db,
    String debtorId, {
    DateTime? nowUtc,
  }) async {
    final people = await db.query(
      'debtors',
      where: 'id=?',
      whereArgs: [debtorId],
    );
    if (people.isEmpty) return null;
    final status = await load(db, debtorId, nowUtc: nowUtc);
    return status.blocked
        ? CreditBlock(people.single['name'] as String, status)
        : null;
  }

  static Future<CreditStatus> load(
    DatabaseExecutor db,
    String debtorId, {
    DateTime? nowUtc,
  }) async {
    final baseline = await db.query(
      'credit_policy_baselines',
      where: 'debtor_id=?',
      whereArgs: [debtorId],
    );
    final profile = (await db.query('app_profile', where: 'id=1')).single;
    final limit = 250000 * _power10(profile['money_scale'] as int);
    final events = await _events(db, debtorId);
    final status = CreditPolicy.evaluate(
      initialMinor: baseline.isEmpty
          ? 0
          : baseline.single['balance_minor'] as int,
      limitMinor: limit,
      nowUtc: nowUtc ?? DateTime.now().toUtc(),
      movements: events.map(
        (e) => CreditMovement(
          e['delta'] as int,
          DateTime.parse(e['committed_at_utc'] as String),
        ),
      ),
    );
    final actual =
        (await db.rawQuery(
              '''SELECT coalesce(sum(b.remaining_minor),0) balance
      FROM debtor_receivables l JOIN customer_receivable_balances b ON b.id=l.receivable_id
      WHERE l.debtor_id=?''',
              [debtorId],
            )).single['balance']
            as int;
    if (actual != status.balanceMinor) {
      throw StateError(
        'No se pudo conciliar el historial de crédito. Actualiza antes de fiar.',
      );
    }
    return status;
  }

  // Replay the same posted movements for the whole list in one query.
  static Future<Map<String, DateTime>> deadlines(DatabaseExecutor db) async {
    final initial = {
      for (final r in await db.query('credit_policy_baselines'))
        r['debtor_id'] as String: r['balance_minor'] as int,
    };
    final byPerson = <String, List<CreditMovement>>{};
    for (final row in await _events(db, null)) {
      (byPerson[row['debtor_id'] as String] ??= []).add(
        CreditMovement(
          row['delta'] as int,
          DateTime.parse(row['committed_at_utc'] as String),
        ),
      );
    }
    final profile = (await db.query('app_profile', where: 'id=1')).single;
    final limit = 250000 * _power10(profile['money_scale'] as int);
    final now = DateTime.now().toUtc();
    final result = <String, DateTime>{};
    for (final id in {...initial.keys, ...byPerson.keys}) {
      final status = CreditPolicy.evaluate(
        initialMinor: initial[id] ?? 0,
        limitMinor: limit,
        movements: byPerson[id] ?? const [],
        nowUtc: now,
      );
      if (status.deadline case final end?) {
        result[id] = end;
      }
    }
    return result;
  }

  static Future<List<Map<String, Object?>>> _events(
    DatabaseExecutor db,
    String? debtorId,
  ) async {
    final cutoff =
        (await db.query('credit_policy_start')).single['command_order'] as int;
    final hasDiscounts =
        (await db.rawQuery('PRAGMA user_version')).single.values.single
            as int >=
        34;
    final events = await db.rawQuery(
      '''
SELECT l.debtor_id,c.rowid command_order,c.committed_at_utc,
 CASE WHEN q.command_id IS NOT NULL THEN
   coalesce(json_extract(q.canonical_payload,'\$.creditMinor'),0)-coalesce(json_extract(q.canonical_payload,'\$.voucherMinor'),0)-coalesce(json_extract(q.canonical_payload,'\$.discountMinor'),0)
 ELSE r.initial_minor-coalesce((SELECT sum(s.amount_minor) FROM all_receivable_settlements s
   JOIN business_documents d ON d.id=s.collection_id AND d.status='posted'
   JOIN journal_entries j ON j.document_id=d.id AND j.status='posted'
   JOIN command_log paid ON paid.id=d.command_id
   WHERE s.receivable_id=r.id AND paid.rowid<=c.rowid),0) END delta
FROM debtor_receivables l JOIN customer_receivable_balances r ON r.id=l.receivable_id
JOIN command_log c ON c.id=l.command_id
LEFT JOIN quick_sale_requests q ON q.command_id=l.command_id AND q.status='confirmed'
WHERE ${debtorId == null ? '' : 'l.debtor_id=? AND'} c.rowid>?
UNION ALL
SELECT l.debtor_id,paid.rowid,paid.committed_at_utc,-sum(s.amount_minor)
FROM all_receivable_settlements s JOIN debtor_receivables l ON l.receivable_id=s.receivable_id
JOIN command_log linked ON linked.id=l.command_id
JOIN business_documents d ON d.id=s.collection_id AND d.status='posted'
JOIN journal_entries j ON j.document_id=d.id AND j.status='posted'
JOIN command_log paid ON paid.id=d.command_id
WHERE ${debtorId == null ? '' : 'l.debtor_id=? AND'} paid.rowid>? AND paid.rowid>linked.rowid
AND NOT EXISTS(SELECT 1 FROM quick_sale_requests q WHERE q.collection_command_id=d.command_id)
AND NOT EXISTS(SELECT 1 FROM membership_voucher_collections v WHERE v.document_id=d.id)
${hasDiscounts ? 'AND NOT EXISTS(SELECT 1 FROM sale_discount_redemptions v WHERE v.document_id=d.id)' : ''}
GROUP BY l.debtor_id,paid.rowid,paid.committed_at_utc
ORDER BY command_order
''',
      [?debtorId, cutoff, ?debtorId, cutoff],
    );
    return events;
  }

  static int _power10(int scale) {
    var value = 1;
    for (var n = 0; n < scale; n++) {
      value *= 10;
    }
    return value;
  }
}
