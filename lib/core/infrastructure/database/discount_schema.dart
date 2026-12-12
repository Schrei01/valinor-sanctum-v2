part of 'schema.dart';

/// Discounted checkouts retain released gross sale/FIFO facts. The allowance
/// clears only that sale's receivable, atomically, without cash or real credit.
abstract final class DiscountSchema {
  static List<String> build() {
    String trigger(List<String> statements, String name) => statements
        .lastWhere((s) => RegExp('CREATE TRIGGER $name\\b').hasMatch(s));
    String replace(String sql, String from, String to) =>
        SplitPaymentSchema.replace(sql, from, to);
    final old = [
      for (final migration in [
        ...DatabaseSchema.through31,
        DatabaseSchema.migration32Statements,
        DatabaseSchema.migration33Statements,
      ])
        ...migration,
    ];
    var input = SplitPaymentSchema.input();
    const credit = "json_extract(NEW.canonical_payload,'\$.creditMinor')";
    const discount = "json_extract(NEW.canonical_payload,'\$.discountMinor')";
    input = input
        .replaceAll('$credit=0 AND', '$credit-$discount=0 AND')
        .replaceAll('$credit>0 AND', '$credit-$discount>0 AND');
    var confirmed = SplitPaymentSchema.confirmed();
    confirmed = replace(
      confirmed,
      "json_extract(OLD.canonical_payload,'\$.creditMinor')=0 OR EXISTS",
      "json_extract(OLD.canonical_payload,'\$.creditMinor')=json_extract(OLD.canonical_payload,'\$.discountMinor') OR EXISTS",
    );
    var update = trigger(old, 'quick_sale_requests_validate_update');
    update = replace(
      update,
      "CASE WHEN json_extract(OLD.canonical_payload,'\$.version')=4",
      "CASE WHEN json_extract(OLD.canonical_payload,'\$.version')=5 THEN ($confirmed) WHEN json_extract(OLD.canonical_payload,'\$.version')=4",
    );
    final accountGuard = trigger(old, 'account_payment_prepare_guard').replaceFirst(
      'NOT EXISTS(SELECT 1 FROM membership_voucher_plans WHERE request_id=NEW.command_id)',
      'NOT EXISTS(SELECT 1 FROM membership_voucher_plans WHERE request_id=NEW.command_id) AND NOT EXISTS(SELECT 1 FROM sale_discount_plans WHERE request_id=NEW.command_id)',
    );
    final collectionGuard =
        trigger(old, 'collections_validate_document_posting').replaceFirst(
          'NOT EXISTS(SELECT 1 FROM membership_voucher_collections WHERE document_id=NEW.id)',
          'NOT EXISTS(SELECT 1 FROM membership_voucher_collections WHERE document_id=NEW.id) AND NOT EXISTS(SELECT 1 FROM sale_discount_redemptions WHERE document_id=NEW.id)',
        );
    return [
      '''CREATE TABLE admin_credentials(
        id INTEGER PRIMARY KEY CHECK(id=1), algorithm TEXT NOT NULL CHECK(algorithm='pbkdf2-hmac-sha256-v1'),
        iterations INTEGER NOT NULL CHECK(typeof(iterations)='integer' AND iterations BETWEEN 600000 AND 2000000),
        salt_hex TEXT NOT NULL CHECK(length(salt_hex)=64 AND salt_hex NOT GLOB '*[^0-9a-f]*'),
        hash_hex TEXT NOT NULL CHECK(length(hash_hex)=64 AND hash_hex NOT GLOB '*[^0-9a-f]*'),
        revision INTEGER NOT NULL CHECK(typeof(revision)='integer' AND revision>0),
        changed_at_utc TEXT NOT NULL CHECK(${DatabaseSchema._collectionUtc('changed_at_utc')}))''',
      '''CREATE TABLE discount_codes(
        id TEXT PRIMARY KEY NOT NULL CHECK(length(trim(id))>0),
        code TEXT NOT NULL UNIQUE CHECK(length(code) BETWEEN 3 AND 40 AND code=upper(trim(code)) AND substr(code,1,1) GLOB '[A-Z0-9]' AND code NOT GLOB '*[^A-Z0-9_-]*'),
        kind TEXT NOT NULL CHECK(kind IN('percentage','fixed')),
        value INTEGER NOT NULL CHECK(typeof(value)='integer' AND value>0 AND (kind<>'percentage' OR value<=100)),
        category_ids_json TEXT NOT NULL CHECK(json_valid(category_ids_json) AND json_type(category_ids_json)='array' AND json_array_length(category_ids_json)>0),
        starts_at_utc TEXT CHECK(starts_at_utc IS NULL OR (${DatabaseSchema._collectionUtc('starts_at_utc')})),
        ends_at_utc TEXT CHECK(ends_at_utc IS NULL OR (${DatabaseSchema._collectionUtc('ends_at_utc')})),
        max_uses INTEGER CHECK(max_uses IS NULL OR(typeof(max_uses)='integer' AND max_uses>0)),
        is_active INTEGER NOT NULL CHECK(typeof(is_active)='integer' AND is_active IN(0,1)),
        revision INTEGER NOT NULL CHECK(typeof(revision)='integer' AND revision>0),
        CHECK(starts_at_utc IS NULL OR ends_at_utc IS NULL OR julianday(ends_at_utc)>julianday(starts_at_utc)))''',
      '''CREATE TRIGGER discount_code_categories BEFORE INSERT ON discount_codes BEGIN
        SELECT CASE WHEN EXISTS(SELECT 1 FROM json_each(NEW.category_ids_json) c
          WHERE c.type<>'text' OR NOT EXISTS(SELECT 1 FROM categories WHERE id=c.value AND is_active=1))
          OR json_array_length(NEW.category_ids_json)<>(SELECT count(DISTINCT value) FROM json_each(NEW.category_ids_json))
          THEN RAISE(ABORT,'Discount categories must be distinct active categories') END; END''',
      '''CREATE TRIGGER discount_code_rules_immutable BEFORE UPDATE ON discount_codes
        WHEN NEW.id IS NOT OLD.id OR NEW.code IS NOT OLD.code OR NEW.kind IS NOT OLD.kind OR NEW.value IS NOT OLD.value
          OR NEW.category_ids_json IS NOT OLD.category_ids_json OR NEW.starts_at_utc IS NOT OLD.starts_at_utc
          OR NEW.ends_at_utc IS NOT OLD.ends_at_utc OR NEW.max_uses IS NOT OLD.max_uses OR NEW.revision<>OLD.revision+1
        BEGIN SELECT RAISE(ABORT,'Discount rules are immutable; only activation may change with a new revision'); END''',
      "CREATE TRIGGER discount_code_no_delete BEFORE DELETE ON discount_codes BEGIN SELECT RAISE(ABORT,'Discount codes retain their history'); END",
      "CREATE TRIGGER discount_code_no_replace BEFORE INSERT ON discount_codes WHEN EXISTS(SELECT 1 FROM discount_codes WHERE id=NEW.id OR code=NEW.code) BEGIN SELECT RAISE(ABORT,'Discount identities cannot be replaced'); END",
      "ALTER TABLE quick_sales_accounts ADD COLUMN discount_json TEXT CHECK(discount_json IS NULL OR(json_valid(discount_json) AND json_type(discount_json)='object'))",
      "ALTER TABLE quick_sales_lines ADD COLUMN discount_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(discount_minor)='integer' AND discount_minor>=0)",
      for (final action in ['INSERT', 'UPDATE'])
        '''CREATE TRIGGER discount_line_${action.toLowerCase()} BEFORE $action ON quick_sales_lines
          WHEN (NEW.discount_minor>0 AND (NEW.voucher_minor<>0 OR NEW.voucher_selected<>0 OR NEW.discount_minor>CAST(NEW.quantity_text AS INTEGER)*NEW.unit_price_minor))
            OR ((NEW.voucher_selected<>0 OR NEW.voucher_minor<>0) AND EXISTS(SELECT 1 FROM quick_sales_accounts WHERE id=NEW.account_id AND discount_json IS NOT NULL))
          BEGIN SELECT RAISE(ABORT,'Discount and voucher cannot combine or exceed the line'); END''',
      '''CREATE TRIGGER discount_account_locked BEFORE UPDATE OF discount_json ON quick_sales_accounts
        WHEN NEW.discount_json IS NOT OLD.discount_json AND (OLD.status<>'open' OR NEW.status<>'open'
          OR EXISTS(SELECT 1 FROM quick_sale_requests WHERE account_id=OLD.id AND status<>'cancelled'))
        BEGIN SELECT RAISE(ABORT,'Prepared account discount is immutable'); END''',
      '''CREATE TABLE sale_discount_plans(
        request_id TEXT PRIMARY KEY NOT NULL REFERENCES quick_sale_requests(command_id) DEFERRABLE INITIALLY DEFERRED,
        account_id TEXT NOT NULL REFERENCES quick_sales_accounts(id), code_id TEXT NOT NULL REFERENCES discount_codes(id),
        command_id TEXT NOT NULL UNIQUE, occurred_at_utc TEXT NOT NULL CHECK(${DatabaseSchema._collectionUtc('occurred_at_utc')}),
        amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor>0),
        rule_json TEXT NOT NULL CHECK(json_valid(rule_json) AND json_type(rule_json)='object'),
        allocations_json TEXT NOT NULL CHECK(json_valid(allocations_json) AND json_type(allocations_json)='array'))''',
      '''CREATE TABLE sale_discount_redemptions(
        document_id TEXT PRIMARY KEY NOT NULL REFERENCES business_documents(id),
        request_id TEXT NOT NULL UNIQUE REFERENCES sale_discount_plans(request_id),
        code_id TEXT NOT NULL REFERENCES discount_codes(id),
        receivable_id TEXT NOT NULL REFERENCES customer_receivables(id),
        amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor>0))''',
      'CREATE INDEX idx_discount_redemptions_code ON sale_discount_redemptions(code_id)',
      'DROP VIEW all_receivable_settlements',
      '''CREATE VIEW all_receivable_settlements AS
        SELECT id,receivable_id,collection_id,amount_minor FROM receivable_settlements
        UNION ALL SELECT id,receivable_id,collection_id,amount_minor FROM debtor_payment_allocations
        UNION ALL SELECT document_id,receivable_id,document_id,amount_minor FROM membership_voucher_collections
        UNION ALL SELECT document_id,receivable_id,document_id,amount_minor FROM sale_discount_redemptions''',
      'DROP TRIGGER collections_validate_document_posting',
      collectionGuard,
      'DROP TRIGGER account_payment_prepare_guard',
      accountGuard,
      trigger(old, 'voucher_request_input')
          .replaceAll('voucher_request_input', 'discount_single_payment_input')
          .replaceAll('voucherMinor', 'discountMinor')
          .replaceAll('voucher_minor', 'discount_minor')
          .replaceAll('membership_voucher_plans', 'sale_discount_plans'),
      'DROP TRIGGER quick_sale_requests_validate_update',
      update,
      'DROP TRIGGER quick_credit_requests_validate_insert',
      trigger(
        old,
        'quick_credit_requests_validate_insert',
      ).replaceFirst('<>4', 'NOT IN(4,5)'),
      'DROP TRIGGER split_request_required',
      trigger(old, 'split_request_required').replaceFirst('<>4', 'NOT IN(4,5)'),
      'DROP TRIGGER split_tender_insert',
      trigger(
        old,
        'split_tender_insert',
      ).replaceAll("'\$.version') IS 4", "'\$.version') IN(4,5)"),
      'DROP TRIGGER debtor_receivable_validate',
      trigger(
        old,
        'debtor_receivable_validate',
      ).replaceAll('IN(3,4)', 'IN(3,4,5)'),
      for (final table in [
        'quick_sale_line_payments',
        'quick_sale_line_tenders',
      ]) ...[
        'DROP TRIGGER ${table}_reject_split',
        trigger(
          old,
          '${table}_reject_split',
        ).replaceFirst("'\$.version')=4", "'\$.version') IN(4,5)"),
      ],
      '''CREATE TRIGGER discount_request_input BEFORE INSERT ON quick_sale_requests
        WHEN json_extract(NEW.canonical_payload,'\$.version')=5 BEGIN
        SELECT CASE WHEN NOT ($input) OR NOT EXISTS(SELECT 1 FROM sale_discount_plans p WHERE p.request_id=NEW.command_id
          AND p.account_id=NEW.account_id AND p.amount_minor=$discount AND p.amount_minor<=$credit
          AND json_extract(NEW.canonical_payload,'\$.discountCode')=json_extract(p.rule_json,'\$.code'))
          THEN RAISE(ABORT,'Discount checkout must match saved consumption and its exact allowance') END; END''',
      '''CREATE TRIGGER discount_request_execute BEFORE UPDATE ON quick_sale_requests
        WHEN NEW.status='executing' AND json_extract(NEW.canonical_payload,'\$.version')=5 BEGIN
        SELECT CASE WHEN NOT ($input) THEN RAISE(ABORT,'Discount checkout changed after preparation') END; END''',
      '''CREATE TRIGGER discount_required BEFORE INSERT ON quick_sale_requests
        WHEN (EXISTS(SELECT 1 FROM quick_sales_accounts WHERE id=NEW.account_id AND discount_json IS NOT NULL)
          OR EXISTS(SELECT 1 FROM quick_sales_lines WHERE account_id=NEW.account_id AND discount_minor>0))
          AND coalesce(json_extract(NEW.canonical_payload,'\$.version'),0)<>5
        BEGIN SELECT RAISE(ABORT,'Discounted accounts require a discounted checkout'); END''',
      '''CREATE TRIGGER discount_plan_input BEFORE INSERT ON sale_discount_plans BEGIN
        SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM quick_sales_accounts a JOIN discount_codes c ON c.id=NEW.code_id
          WHERE a.id=NEW.account_id AND a.status='open' AND a.discount_json=NEW.rule_json AND ${ruleMatches('NEW.rule_json', 'c')}
          AND ${available('c')} AND(c.starts_at_utc IS NULL OR julianday(NEW.occurred_at_utc)>=julianday(c.starts_at_utc))
          AND(c.ends_at_utc IS NULL OR julianday(NEW.occurred_at_utc)<julianday(c.ends_at_utc)))
          OR EXISTS(SELECT 1 FROM quick_sales_lines WHERE account_id=NEW.account_id AND(voucher_selected<>0 OR voucher_minor<>0))
          OR json_array_length(NEW.allocations_json)=0
          OR NEW.amount_minor<>(SELECT sum(discount_minor) FROM quick_sales_lines WHERE account_id=NEW.account_id)
          OR NEW.amount_minor<>(SELECT sum(json_extract(value,'\$.amountMinor')) FROM json_each(NEW.allocations_json))
          OR json_array_length(NEW.allocations_json)<>(SELECT count(*) FROM quick_sales_lines WHERE account_id=NEW.account_id AND discount_minor>0)
          OR EXISTS(SELECT 1 FROM json_each(NEW.allocations_json) p WHERE json_type(p.value,'\$.amountMinor')<>'integer'
            OR json_type(p.value,'\$.lineId')<>'text' OR json_type(p.value,'\$.productId')<>'text' OR NOT EXISTS(
            SELECT 1 FROM quick_sales_lines l JOIN catalog_items item ON item.id=l.product_id
            WHERE l.id=json_extract(p.value,'\$.lineId') AND l.account_id=NEW.account_id
            AND l.product_id=json_extract(p.value,'\$.productId') AND l.discount_minor=json_extract(p.value,'\$.amountMinor')
            AND l.discount_minor>0 AND l.discount_minor<=CAST(l.quantity_text AS INTEGER)*l.unit_price_minor
            AND EXISTS(SELECT 1 FROM json_each(NEW.rule_json,'\$.categoryIds') WHERE value=item.category_id)))
          OR (SELECT count(DISTINCT json_extract(value,'\$.lineId')) FROM json_each(NEW.allocations_json))<>json_array_length(NEW.allocations_json)
          OR NEW.amount_minor<>(${expectedAmount('NEW.account_id', 'NEW.rule_json')})
          THEN RAISE(ABORT,'Discount plan must match its active rule and exact eligible allocation') END; END''',
      '''CREATE TRIGGER discount_document_posting BEFORE UPDATE OF status ON business_documents
        WHEN OLD.status='draft' AND NEW.status='posted' AND EXISTS(SELECT 1 FROM sale_discount_redemptions WHERE document_id=NEW.id)
        BEGIN SELECT CASE WHEN NOT (${redemption('NEW.id')}) OR NOT (${journal('NEW.id')})
          THEN RAISE(ABORT,'Discount requires its own confirmed sale, available code and exact non-cash journal') END; END''',
      '''CREATE TRIGGER discount_entry_posting BEFORE UPDATE OF status ON journal_entries
        WHEN OLD.status='draft' AND NEW.status='posted' AND EXISTS(SELECT 1 FROM sale_discount_redemptions WHERE document_id=NEW.document_id)
        BEGIN SELECT CASE WHEN NOT (${redemption('NEW.document_id')}) OR NOT (${journal('NEW.document_id')})
          THEN RAISE(ABORT,'Discount journal must retain its exact available allowance') END; END''',
      '''CREATE TRIGGER discount_redemption_input BEFORE INSERT ON sale_discount_redemptions
        WHEN NOT EXISTS(SELECT 1 FROM business_documents WHERE id=NEW.document_id AND status='draft' AND type='customer_collection')
        BEGIN SELECT RAISE(ABORT,'Create the discount allowance as a draft document'); END''',
      for (final table in [
        'sale_discount_plans',
        'sale_discount_redemptions',
      ]) ...[
        for (final action in ['UPDATE', 'DELETE'])
          "CREATE TRIGGER ${table}_no_${action.toLowerCase()} BEFORE $action ON $table BEGIN SELECT RAISE(ABORT,'Discount facts are immutable'); END",
        '''CREATE TRIGGER ${table}_no_replace BEFORE INSERT ON $table
          WHEN EXISTS(SELECT 1 FROM $table WHERE request_id=NEW.request_id OR ${table == 'sale_discount_plans' ? 'command_id=NEW.command_id' : 'document_id=NEW.document_id'})
          BEGIN SELECT RAISE(ABORT,'Discount request identities cannot be replaced'); END''',
      ],
    ];
  }

  static String ruleMatches(String json, String code) =>
      '''
    json_extract($json,'\$.id')=$code.id AND json_extract($json,'\$.code')=$code.code
    AND json_extract($json,'\$.kind')=$code.kind AND json_extract($json,'\$.value')=$code.value
    AND json_extract($json,'\$.revision')=$code.revision AND json_extract($json,'\$.isActive')=$code.is_active
    AND json_extract($json,'\$.startsAtUtc') IS $code.starts_at_utc AND json_extract($json,'\$.endsAtUtc') IS $code.ends_at_utc
    AND json_extract($json,'\$.maxUses') IS $code.max_uses AND json(json_extract($json,'\$.categoryIds'))=json($code.category_ids_json)''';
  static String available(String code) =>
      '''$code.is_active=1
    AND($code.starts_at_utc IS NULL OR julianday('now')>=julianday($code.starts_at_utc))
    AND($code.ends_at_utc IS NULL OR julianday('now')<julianday($code.ends_at_utc))
    AND($code.max_uses IS NULL OR (SELECT count(*) FROM sale_discount_redemptions used WHERE used.code_id=$code.id)<$code.max_uses)''';
  static String expectedAmount(String account, String rule) {
    final subtotal =
        '''(SELECT coalesce(sum(CAST(l.quantity_text AS INTEGER)*l.unit_price_minor),0)
      FROM quick_sales_lines l JOIN catalog_items p ON p.id=l.product_id
      WHERE l.account_id=$account AND EXISTS(SELECT 1 FROM json_each($rule,'\$.categoryIds') WHERE value=p.category_id))''';
    return "CASE json_extract($rule,'\$.kind') WHEN 'percentage' THEN ($subtotal/100)*json_extract($rule,'\$.value')+(($subtotal%100)*json_extract($rule,'\$.value')+50)/100 ELSE min($subtotal,json_extract($rule,'\$.value')) END";
  }

  static String redemption(String doc) =>
      '''EXISTS(SELECT 1 FROM sale_discount_redemptions v
    JOIN sale_discount_plans p ON p.request_id=v.request_id JOIN discount_codes c ON c.id=p.code_id
    JOIN quick_sale_requests request ON request.command_id=p.request_id AND request.status='confirmed'
    JOIN command_log parent ON parent.id=request.command_id JOIN business_documents d ON d.id=v.document_id
    JOIN command_log cmd ON cmd.id=d.command_id AND cmd.command_type='sale_discount'
    JOIN customer_receivables r ON r.id=v.receivable_id
    WHERE v.document_id=$doc AND d.type='customer_collection' AND d.command_sequence=0 AND d.command_id=p.command_id
      AND d.occurred_at_utc=p.occurred_at_utc AND d.actor_id=cmd.actor_id
      AND d.business_date=date(d.occurred_at_utc,'-5 hours') AND cmd.authorization_policy_version='development-single-user-v1'
      AND v.code_id=p.code_id AND v.amount_minor=p.amount_minor AND ${ruleMatches('p.rule_json', 'c')}
      AND c.is_active=1 AND(c.starts_at_utc IS NULL OR julianday('now')>=julianday(c.starts_at_utc))
      AND(c.ends_at_utc IS NULL OR julianday('now')<julianday(c.ends_at_utc))
      AND(c.starts_at_utc IS NULL OR julianday(p.occurred_at_utc)>=julianday(c.starts_at_utc))
      AND(c.ends_at_utc IS NULL OR julianday(p.occurred_at_utc)<julianday(c.ends_at_utc))
      AND(c.max_uses IS NULL OR (SELECT count(*) FROM sale_discount_redemptions used WHERE used.code_id=c.id AND used.document_id<>v.document_id)<c.max_uses)
      AND r.origin_document_id=json_extract(parent.response_json,'\$.result.saleDocumentId')
      AND v.amount_minor<=r.initial_minor-coalesce((SELECT sum(s.amount_minor) FROM all_receivable_settlements s
        JOIN business_documents sd ON sd.id=s.collection_id AND sd.status='posted'
        JOIN journal_entries se ON se.document_id=sd.id AND se.status='posted'
        WHERE s.receivable_id=r.id AND s.collection_id<>v.document_id),0))''';
  static String journal(String doc) =>
      '''
    (SELECT count(*) FROM journal_lines l JOIN journal_entries e ON e.id=l.entry_id WHERE e.document_id=$doc)=2
    AND EXISTS(SELECT 1 FROM sale_discount_redemptions v JOIN journal_entries e ON e.document_id=v.document_id
      JOIN journal_lines l ON l.entry_id=e.id JOIN ledger_accounts a ON a.id=l.account_id
      WHERE v.document_id=$doc AND a.id='sales:discount-allowance' AND a.class='revenue' AND a.role='sales_discount' AND a.is_active=1
      AND l.debit_minor=v.amount_minor AND l.credit_minor=0)
    AND EXISTS(SELECT 1 FROM sale_discount_redemptions v JOIN customer_receivables r ON r.id=v.receivable_id
      JOIN journal_entries e ON e.document_id=v.document_id JOIN journal_lines l ON l.entry_id=e.id
      WHERE v.document_id=$doc AND l.account_id=r.control_account_id AND l.credit_minor=v.amount_minor AND l.debit_minor=0)''';
}
