part of 'schema.dart';

abstract final class CardSchema {
  static final released = [
    ...DatabaseSchema.through31,
    DatabaseSchema.migration32Statements,
    DatabaseSchema.migration33Statements,
    DatabaseSchema.migration34Statements,
  ];
  static final old = PurchaseCorrectionSchema.definitions(released);
  static const view = 'treasury_operation_expected_lines';
  static const posting = [
    'treasury_operations_validate_document_posting',
    'treasury_operations_validate_entry_posting',
  ];
  static const guards = ['debtor_document_posting', ...posting];
  static const card =
      "SELECT cash_account_id FROM quick_payment_options WHERE id='quick-default:DATAFONO'";

  // Reattach the trailing columns in their original order. Preserve row ids,
  // references and even locked drafts while widening the JSON array check.
  static List<String> splits({required bool four}) {
    const prefix = 'ALTER TABLE quick_sales_lines ADD COLUMN ';
    final adds = released
        .expand((m) => m)
        .where(
          (s) => s.startsWith(prefix) && !s.startsWith('${prefix}is_credit '),
        )
        .toList();
    final cols = adds
        .map((s) => s.substring(prefix.length).split(' ').first)
        .toList();
    final triggers = old.entries
        .where(
          (e) =>
              e.value.trimLeft().startsWith('CREATE TRIGGER ') &&
              (e.key == 'quick_sales_lines_locked_no_update' ||
                  cols.any((c) => e.value.contains(c))),
        )
        .toList();
    return [
      for (final e in triggers) 'DROP TRIGGER ${e.key}',
      'CREATE TEMP TABLE saved_parts AS SELECT id,${cols.join(",")} FROM quick_sales_lines',
      'CREATE UNIQUE INDEX saved_parts_id ON saved_parts(id)',
      for (final c in cols.reversed)
        'ALTER TABLE quick_sales_lines DROP COLUMN $c',
      for (final s in adds)
        four
            ? s.replaceFirst('payment_split_json)<=3', 'payment_split_json)<=4')
            : s,
      'UPDATE quick_sales_lines SET (${cols.join(",")})=(SELECT ${cols.join(",")} FROM saved_parts WHERE saved_parts.id=quick_sales_lines.id)',
      'DROP TABLE saved_parts',
      for (final e in triggers)
        four && e.key.startsWith('split_draft_') ? allowCard(e.value) : e.value,
    ];
  }

  static String allowCard(String sql) => SplitPaymentSchema.replace(
    sql,
    "'quick-default:NEQUI'",
    "'quick-default:NEQUI','quick-default:DATAFONO'",
  );
  static List<String> build() => [
    ...splits(four: true),
    '''CREATE TRIGGER card_ledger_route BEFORE INSERT ON journal_lines
WHEN NEW.account_id IN (SELECT ledger_account_id FROM cash_accounts WHERE id IN ($card))
AND NOT EXISTS (
 SELECT 1 FROM journal_entries e JOIN business_documents d ON d.id=e.document_id
 WHERE e.id=NEW.entry_id AND (
 (NEW.debit_minor>0 AND d.type IN ('customer_collection','debtor_collection'))
 OR (NEW.credit_minor>0 AND d.type='cash_transfer' AND EXISTS (
 SELECT 1 FROM treasury_operations o WHERE o.document_id=d.id AND o.source_account_id IN ($card)))))
BEGIN SELECT RAISE(ABORT,'Invalid card movement'); END''',
    'ALTER TABLE treasury_operations ADD COLUMN fee_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(fee_minor)=\'integer\' AND fee_minor BETWEEN 0 AND amount_minor)',
    '''CREATE TRIGGER card_settlement_input BEFORE INSERT ON treasury_operation_requests BEGIN
 SELECT CASE WHEN json_extract(NEW.canonical_payload,'\$.destinationAccountId') IN ($card)
 OR CASE WHEN json_extract(NEW.canonical_payload,'\$.sourceAccountId') IN ($card) THEN
 json_extract(NEW.canonical_payload,'\$.kind') IS NOT 'transfer'
 OR json_type(NEW.canonical_payload,'\$.feeMinor') IS NOT 'integer'
 OR json_extract(NEW.canonical_payload,'\$.feeMinor') NOT BETWEEN 0 AND json_extract(NEW.canonical_payload,'\$.amountMinor')
 ELSE json_type(NEW.canonical_payload,'\$.feeMinor') IS NOT NULL END
 THEN RAISE(ABORT,'Invalid card settlement') END; END''',
    '''CREATE TRIGGER card_settlement_amount BEFORE INSERT ON treasury_operations BEGIN
 SELECT CASE WHEN NEW.fee_minor IS NOT coalesce((SELECT json_extract(canonical_payload,'\$.feeMinor') FROM treasury_operation_requests WHERE command_id=NEW.request_id),0)
 THEN RAISE(ABORT,'Incorrect card fee') END; END''',
    for (final name in guards) 'DROP TRIGGER $name',
    allowCard(old['debtor_document_posting']!),
    'DROP VIEW $view',
    '''${old[view]!.trim().replaceFirst('cash.ledger_account_id, operation.amount_minor, 0', 'cash.ledger_account_id, operation.amount_minor-operation.fee_minor, 0')}
 AND operation.amount_minor>operation.fee_minor
 UNION ALL SELECT document_id, 'treasury:operating-expenses', fee_minor, 0 FROM treasury_operations WHERE fee_minor>0''',
    for (final name in posting)
      SplitPaymentSchema.replace(
        old[name]!,
        ') <> 2\n    OR EXISTS (SELECT 1 FROM $view',
        ') <> (SELECT count(*) FROM $view WHERE document_id=${name.contains("document_posting") ? "NEW.id" : "NEW.document_id"})\n    OR EXISTS (SELECT 1 FROM $view',
      ),
  ];
}
