import 'investment_schema.dart';
import 'purchase_correction_schema.dart';

/// Owner-paid operating expenses debit expenses and credit owner financing.
/// They never create cash accounts, purchases, stock or supplier liabilities.
abstract final class InvestmentExpenseSchema {
  static List<String> build(List<List<String>> released) {
    final definitions = PurchaseCorrectionSchema.definitions(released);
    final requests = <String, List<String>>{};
    for (final item in definitions.entries) {
      if (!item.key.endsWith('_requests') && item.key != 'sale_confirmations') {
        continue;
      }
      if (!item.value.trimLeft().startsWith('CREATE TABLE ')) continue;
      final columns = RegExp(
        r'\b(\w*command_id)\s+TEXT\b',
      ).allMatches(item.value).map((m) => m.group(1)!).toList();
      if (columns.isNotEmpty) requests[item.key] = columns;
    }
    final priorIds = requests.entries.map(
      (r) =>
          'EXISTS(SELECT 1 FROM ${r.key} WHERE NEW.command_id IN (${r.value.join(',')}))',
    );
    final proof = _proof;
    return [
      '''CREATE TABLE investment_expense_requests(
        command_id TEXT PRIMARY KEY NOT NULL CHECK(length(trim(command_id)) BETWEEN 1 AND 128),
        canonical_payload TEXT NOT NULL CHECK(json_valid(canonical_payload)),
        occurred_at_utc TEXT NOT NULL CHECK(julianday(occurred_at_utc) IS NOT NULL AND substr(occurred_at_utc,-1)='Z'),
        prepared_at_utc TEXT NOT NULL CHECK(julianday(prepared_at_utc) IS NOT NULL AND substr(prepared_at_utc,-1)='Z'),
        status TEXT NOT NULL CHECK(status IN('prepared','executing','confirmed','rejected','discarded')),
        rejection_reason TEXT,
        CHECK((status IN('prepared','executing','confirmed') AND rejection_reason IS NULL)
          OR(status IN('rejected','discarded') AND length(trim(rejection_reason))>0 AND rejection_reason IS NOT NULL))
      )''',
      '''CREATE TABLE investment_expenses(
        document_id TEXT PRIMARY KEY NOT NULL REFERENCES business_documents(id) ON DELETE RESTRICT,
        request_id TEXT NOT NULL UNIQUE REFERENCES investment_expense_requests(command_id) ON DELETE RESTRICT,
        amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor>0),
        reason TEXT NOT NULL CHECK(reason IN('Arriendo','Aseo','Agua','Energía','Envíos','Otro','Servicios')),
        note TEXT CHECK(note IS NULL OR length(trim(note)) BETWEEN 1 AND 500)
      )''',
      '''CREATE TRIGGER investment_expense_request_insert BEFORE INSERT ON investment_expense_requests BEGIN
        SELECT CASE WHEN NEW.status<>'prepared' OR EXISTS(SELECT 1 FROM investment_expense_requests WHERE command_id=NEW.command_id)
          OR EXISTS(SELECT 1 FROM command_log WHERE id=NEW.command_id) OR ${priorIds.join(' OR ')}
          THEN RAISE(ABORT,'Investment expense identifier is already reserved') END;
        SELECT CASE WHEN json_type(NEW.canonical_payload) IS NOT 'object'
          OR json_extract(NEW.canonical_payload,'\$.version') IS NOT 1
          OR json_extract(NEW.canonical_payload,'\$.sourceAccountId') IS NOT 'investment'
          OR json_extract(NEW.canonical_payload,'\$.sourceLedgerAccountId') IS NOT 'investment:owner-payable'
          OR json_extract(NEW.canonical_payload,'\$.sourceAccountName') IS NOT 'Inversión'
          OR json_extract(NEW.canonical_payload,'\$.occurredAtUtc') IS NOT NEW.occurred_at_utc
          OR json_type(NEW.canonical_payload,'\$.amountMinor') IS NOT 'integer'
          OR json_extract(NEW.canonical_payload,'\$.amountMinor')<=0
          OR json_type(NEW.canonical_payload,'\$.reason') IS NOT 'text'
          OR json_extract(NEW.canonical_payload,'\$.reason') NOT IN('Arriendo','Aseo','Agua','Energía','Envíos','Otro','Servicios')
          OR json_type(NEW.canonical_payload,'\$.note') IS NULL
          OR json_type(NEW.canonical_payload,'\$.note') NOT IN('null','text')
          OR(json_type(NEW.canonical_payload,'\$.note')='text' AND length(trim(json_extract(NEW.canonical_payload,'\$.note'))) NOT BETWEEN 1 AND 500)
          OR NOT EXISTS(SELECT 1 FROM app_profile p WHERE p.profile_id=json_extract(NEW.canonical_payload,'\$.profileId')
            AND p.currency_code=json_extract(NEW.canonical_payload,'\$.currency') AND p.money_scale=json_extract(NEW.canonical_payload,'\$.scale'))
          THEN RAISE(ABORT,'Invalid investment expense input') END;
      END''',
      for (final r in requests.entries)
        '''CREATE TRIGGER ${r.key}_respect_investment_expense BEFORE INSERT ON ${r.key}
          WHEN EXISTS(SELECT 1 FROM investment_expense_requests WHERE command_id IN(${r.value.map((c) => 'NEW.$c').join(',')}))
          BEGIN SELECT RAISE(ABORT,'Investment expense identifier is reserved'); END''',
      '''CREATE TRIGGER investment_expense_request_update BEFORE UPDATE ON investment_expense_requests BEGIN
        SELECT CASE WHEN NEW.command_id IS NOT OLD.command_id OR NEW.canonical_payload IS NOT OLD.canonical_payload
          OR NEW.occurred_at_utc IS NOT OLD.occurred_at_utc OR NEW.prepared_at_utc IS NOT OLD.prepared_at_utc
          OR NOT((OLD.status='prepared' AND NEW.status IN('executing','rejected')) OR(OLD.status='executing' AND NEW.status='confirmed')
            OR(OLD.status='rejected' AND NEW.status='discarded' AND NEW.rejection_reason IS OLD.rejection_reason))
          THEN RAISE(ABORT,'Investment expense request is immutable') END;
        SELECT CASE WHEN NEW.status IN('rejected','discarded') AND EXISTS(SELECT 1 FROM command_log WHERE id=NEW.command_id)
          THEN RAISE(ABORT,'Committed expense cannot be rejected') END;
        SELECT CASE WHEN NEW.status='confirmed' AND NOT EXISTS(SELECT 1 FROM investment_expenses f
          JOIN business_documents d ON d.id=f.document_id AND d.status='posted'
          JOIN journal_entries e ON e.document_id=d.id AND e.status='posted' WHERE f.request_id=NEW.command_id)
          THEN RAISE(ABORT,'Post expense before confirming') END;
      END''',
      '''CREATE TRIGGER investment_expense_request_no_delete BEFORE DELETE ON investment_expense_requests
        BEGIN SELECT RAISE(ABORT,'Investment expense requests are durable'); END''',
      '''CREATE TRIGGER investment_expense_command_insert BEFORE INSERT ON command_log
        WHEN NEW.command_type='investment_expense' OR EXISTS(SELECT 1 FROM investment_expense_requests WHERE command_id=NEW.id) BEGIN
        SELECT CASE WHEN NEW.command_type<>'investment_expense' OR NEW.response_version<>1
          OR NEW.authorization_policy_version<>'development-single-user-v1'
          OR NOT EXISTS(SELECT 1 FROM investment_expense_requests r WHERE r.command_id=NEW.id AND r.status='executing'
            AND json_extract(NEW.response_json,'\$.canonicalPayload') IS r.canonical_payload
            AND json_extract(NEW.response_json,'\$.result.amountMinor') IS json_extract(r.canonical_payload,'\$.amountMinor')
            AND json_type(NEW.response_json,'\$.result.documentId')='text')
          THEN RAISE(ABORT,'Expense command must match its executing request') END;
      END''',
      '''CREATE TRIGGER investment_expense_document_insert BEFORE INSERT ON business_documents
        WHEN NEW.type='investment_expense' OR EXISTS(SELECT 1 FROM investment_expense_requests WHERE command_id=NEW.command_id) BEGIN
        SELECT CASE WHEN NEW.type<>'investment_expense' OR NEW.status<>'draft' OR NEW.command_sequence<>0
          OR NOT EXISTS(SELECT 1 FROM investment_expense_requests r JOIN command_log c ON c.id=r.command_id
            WHERE r.command_id=NEW.command_id AND r.status='executing' AND c.command_type='investment_expense'
              AND json_extract(c.response_json,'\$.result.documentId')=NEW.id)
          THEN RAISE(ABORT,'Expense requires its draft document') END;
      END''',
      '''CREATE TRIGGER investment_expenses_insert BEFORE INSERT ON investment_expenses BEGIN
        SELECT CASE WHEN EXISTS(SELECT 1 FROM investment_expenses WHERE document_id=NEW.document_id OR request_id=NEW.request_id)
          OR NOT EXISTS(SELECT 1 FROM investment_expense_requests r JOIN business_documents d ON d.command_id=r.command_id AND d.status='draft' AND d.type='investment_expense'
            WHERE d.id=NEW.document_id AND r.command_id=NEW.request_id AND r.status='executing'
              AND NEW.amount_minor IS json_extract(r.canonical_payload,'\$.amountMinor')
              AND NEW.reason IS json_extract(r.canonical_payload,'\$.reason') AND NEW.note IS json_extract(r.canonical_payload,'\$.note'))
          THEN RAISE(ABORT,'Expense fact must match its request') END;
      END''',
      for (final action in ['UPDATE', 'DELETE'])
        '''CREATE TRIGGER investment_expenses_no_${action.toLowerCase()} BEFORE $action ON investment_expenses
          BEGIN SELECT RAISE(ABORT,'Investment expense facts are immutable'); END''',
      '''CREATE TRIGGER investment_expense_post_document BEFORE UPDATE OF status ON business_documents
        WHEN NEW.status='posted' AND (NEW.type='investment_expense' OR EXISTS(SELECT 1 FROM investment_expenses WHERE document_id=NEW.id)) BEGIN
        SELECT CASE WHEN NEW.id IS NOT OLD.id OR NEW.command_id IS NOT OLD.command_id OR NEW.type IS NOT OLD.type
          OR NEW.occurred_at_utc IS NOT OLD.occurred_at_utc OR NEW.reason IS NOT OLD.reason OR NEW.profile_id IS NOT OLD.profile_id
          OR NEW.actor_id IS NOT OLD.actor_id OR NEW.recorded_at_utc IS NOT OLD.recorded_at_utc
          THEN RAISE(ABORT,'Expense posting cannot rewrite document') END;
        ${proof.replaceAll('DOCUMENT_ID', 'NEW.id')}
      END''',
      '''CREATE TRIGGER investment_expense_post_entry BEFORE UPDATE OF status ON journal_entries
        WHEN NEW.status='posted' AND EXISTS(SELECT 1 FROM investment_expenses WHERE document_id IN(OLD.document_id,NEW.document_id)) BEGIN
        SELECT CASE WHEN NEW.id IS NOT OLD.id OR NEW.document_id IS NOT OLD.document_id
          THEN RAISE(ABORT,'Expense posting cannot rewrite entry') END;
        ${proof.replaceAll('DOCUMENT_ID', 'NEW.document_id')}
      END''',
      // Reuse the released journal immutability rules for the new fact table.
      for (final sql in definitions.values.where(
        (s) =>
            s.trimLeft().startsWith('CREATE TRIGGER treasury_operation_') &&
            (s.contains('ON journal_lines') ||
                s.contains('ON journal_entries')) &&
            !s.contains('validate_entry_posting'),
      ))
        sql
            .replaceAll('treasury_operation_', 'investment_expense_')
            .replaceAll('treasury_operations', 'investment_expenses'),
    ];
  }

  static String get _proof =>
      r'''
    SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM investment_expenses f
      JOIN investment_expense_requests r ON r.command_id=f.request_id AND r.status='executing'
      JOIN business_documents d ON d.id=f.document_id AND d.type='investment_expense' AND d.command_id=r.command_id
      JOIN command_log c ON c.id=r.command_id AND c.command_type='investment_expense' AND c.actor_id=d.actor_id
      JOIN actors actor ON actor.id=d.actor_id AND actor.is_active=1
      JOIN app_profile p ON p.profile_id=d.profile_id AND p.business_timezone='America/Bogota'
      JOIN ledger_accounts expense ON expense.id='treasury:operating-expenses' AND expense.code='TREASURY:EXPENSE' AND expense.class='expense' AND expense.role='operating_expense' AND expense.is_active=1
      JOIN ledger_accounts owner ON owner.id='investment:owner-payable' AND owner.code='INVESTMENT:OWNER' AND owner.class='liability' AND owner.role='owner_payable' AND owner.is_active=1
      WHERE f.document_id=DOCUMENT_ID AND d.command_sequence=0 AND d.original_document_id IS NULL
        AND d.date_quality='documented' AND d.source_kind IN('native','synthetic')
        AND d.reason IS f.reason AND d.occurred_at_utc IS r.occurred_at_utc AND date(d.occurred_at_utc,'-5 hours') IS d.business_date
        AND d.recorded_at_utc IS c.committed_at_utc
        AND c.authorization_policy_version='development-single-user-v1' AND c.response_version=1
        AND json_extract(c.response_json,'$.canonicalPayload') IS r.canonical_payload
        AND json_extract(c.response_json,'$.result.documentId') IS d.id
        AND json_extract(r.canonical_payload,'$.profileId') IS p.profile_id
        AND json_extract(r.canonical_payload,'$.currency') IS p.currency_code AND json_extract(r.canonical_payload,'$.scale') IS p.money_scale
        AND json_extract(r.canonical_payload,'$.amountMinor') IS f.amount_minor
        AND json_extract(r.canonical_payload,'$.reason') IS f.reason AND json_extract(r.canonical_payload,'$.note') IS f.note)
      THEN RAISE(ABORT,'Expense posting requires exact input, profile and active ledgers') END;
    SELECT CASE WHEN (SELECT count(*) FROM journal_lines l JOIN journal_entries e ON e.id=l.entry_id WHERE e.document_id=DOCUMENT_ID)<>2
      OR NOT EXISTS(SELECT 1 FROM journal_entries WHERE document_id=DOCUMENT_ID AND cost_completeness='not_applicable' AND reversal_of_id IS NULL)
      OR NOT EXISTS(SELECT 1 FROM journal_lines l JOIN journal_entries e ON e.id=l.entry_id JOIN investment_expenses f ON f.document_id=e.document_id
        WHERE e.document_id=DOCUMENT_ID AND l.account_id='treasury:operating-expenses' AND l.debit_minor=f.amount_minor AND l.credit_minor=0)
      OR NOT EXISTS(SELECT 1 FROM journal_lines l JOIN journal_entries e ON e.id=l.entry_id JOIN investment_expenses f ON f.document_id=e.document_id
        WHERE e.document_id=DOCUMENT_ID AND l.account_id='investment:owner-payable' AND l.credit_minor=f.amount_minor AND l.debit_minor=0)
      THEN RAISE(ABORT,'Expense requires exactly expense debit and investment credit') END;
    SELECT CASE WHEN EXISTS(SELECT 1 FROM journal_lines l JOIN journal_entries e ON e.id=l.entry_id AND e.status='posted'
      JOIN business_documents d ON d.id=e.document_id AND d.status='posted'
      WHERE l.account_id='investment:owner-payable' AND d.id<>DOCUMENT_ID
        AND julianday(d.occurred_at_utc)>julianday((SELECT occurred_at_utc FROM business_documents WHERE id=DOCUMENT_ID)))
      THEN RAISE(ABORT,'Expense cannot precede investment movements') END;
    SELECT CASE WHEN INVESTMENT_BALANCE IS NULL OR INVESTMENT_BALANCE > 9223372036854775807-(SELECT amount_minor FROM investment_expenses WHERE document_id=DOCUMENT_ID)
      THEN RAISE(ABORT,'Investment expense exceeds monetary capacity') END;
  '''
          .replaceAll(
            'INVESTMENT_BALANCE',
            InvestmentSchema.balanceSql(
              "'investment:owner-payable'",
              creditNormal: true,
            ),
          );
}
