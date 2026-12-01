/// Corrections are new facts. Published receipts, settlements and sale costs
/// remain immutable; replacement layers contain only the unconsumed stock.
abstract final class PurchaseCorrectionSchema {
  static Map<String, String> definitions(List<List<String>> migrations) {
    final result = <String, String>{};
    for (final sql in migrations.expand((m) => m)) {
      final text = sql.trimLeft();
      final created = RegExp(
        r'^CREATE (?:TABLE|VIEW|TRIGGER|INDEX) (\w+)\b',
      ).firstMatch(text);
      final dropped = RegExp(
        r'^DROP (?:TABLE|VIEW|TRIGGER|INDEX) (\w+)\b',
      ).firstMatch(text);
      if (dropped != null) result.remove(dropped.group(1));
      if (created != null) result[created.group(1)!] = sql;
    }
    return result;
  }

  static List<String> build(List<List<String>> migrations) {
    final old = definitions(migrations);
    String definition(String name) =>
        old[name] ?? (throw StateError('Missing $name'));
    final movement = definition('inventory_movements')
        .replaceFirst(
          "kind IN ('purchase','adjustment')",
          "kind IN ('purchase','adjustment','purchase_correction')",
        )
        .replaceFirst(
          "CHECK((kind='purchase'",
          "purchase_correction_line_id TEXT UNIQUE REFERENCES purchase_correction_lines(id) ON DELETE RESTRICT,\n  CHECK((kind='purchase'",
        )
        .replaceFirst(
          "stock_addition_id IS NULL) OR (kind='adjustment'",
          "stock_addition_id IS NULL AND purchase_correction_line_id IS NULL) OR (kind='adjustment'",
        )
        .replaceFirst(
          "stock_addition_id IS NOT NULL))",
          "stock_addition_id IS NOT NULL AND purchase_correction_line_id IS NULL) OR (kind='purchase_correction' AND purchase_line_id IS NULL AND stock_addition_id IS NULL AND purchase_correction_line_id IS NOT NULL))",
        );
    final attached = old.values
        .where(
          (sql) =>
              RegExp(
                r'^\s*CREATE (?:TRIGGER|INDEX) \w+\b',
                dotAll: true,
              ).hasMatch(sql) &&
              RegExp(r'\bON inventory_movements\b').hasMatch(sql),
        )
        .toList();
    var posting = definition('entries_validate_posting');
    const marker = "THEN RAISE(ABORT, 'A posted entry needs at least two lines";
    if (!posting.contains(marker)) {
      throw StateError('Missing zero-entry posting anchor');
    }
    posting = posting.replaceFirst(
      marker,
      "AND NOT EXISTS(SELECT 1 FROM purchase_correction_components c JOIN business_documents d ON d.id=c.document_id WHERE c.document_id=NEW.document_id AND c.amount_minor=0 AND d.status='posted' AND NEW.cost_completeness='complete' AND NOT EXISTS(SELECT 1 FROM journal_lines WHERE entry_id=NEW.id))\n    $marker",
    );
    return [
      '''CREATE TABLE purchase_correction_requests(
        command_id TEXT PRIMARY KEY NOT NULL, purchase_id TEXT NOT NULL,
        expected_revision INTEGER NOT NULL CHECK(typeof(expected_revision)='integer' AND expected_revision>=0),
        canonical_payload TEXT NOT NULL CHECK(json_valid(canonical_payload)),
        prepared_at_utc TEXT NOT NULL,
        status TEXT NOT NULL CHECK(status IN('prepared','executing','confirmed','rejected','discarded')),
        rejection_reason TEXT)''',
      '''CREATE TABLE purchase_corrections(
        document_id TEXT PRIMARY KEY NOT NULL REFERENCES business_documents(id),
        command_id TEXT NOT NULL UNIQUE REFERENCES purchase_correction_requests(command_id),
        purchase_id TEXT NOT NULL,revision INTEGER NOT NULL CHECK(typeof(revision)='integer' AND revision>0),
        before_json TEXT NOT NULL CHECK(json_valid(before_json)),after_json TEXT NOT NULL CHECK(json_valid(after_json)),
        category_name TEXT NOT NULL,payment_label TEXT NOT NULL,
        UNIQUE(purchase_id,revision))''',
      '''CREATE TABLE purchase_correction_components(
        document_id TEXT PRIMARY KEY NOT NULL REFERENCES business_documents(id),
        correction_id TEXT NOT NULL REFERENCES purchase_corrections(document_id),
        kind TEXT NOT NULL CHECK(kind IN('metadata','stock','funding')),
        account_id TEXT REFERENCES ledger_accounts(id),
        amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer'),
        counterpart_account_id TEXT REFERENCES ledger_accounts(id),
        CHECK((amount_minor=0) OR (account_id IS NOT NULL AND counterpart_account_id IS NOT NULL)))''',
      '''CREATE TABLE purchase_correction_lines(
        id TEXT PRIMARY KEY NOT NULL,correction_id TEXT NOT NULL REFERENCES purchase_corrections(document_id),
        product_id TEXT NOT NULL REFERENCES catalog_items(id),stock_document_id TEXT UNIQUE REFERENCES purchase_correction_components(document_id),
        old_quantity INTEGER NOT NULL CHECK(typeof(old_quantity)='integer' AND old_quantity>=0),
        new_quantity INTEGER NOT NULL CHECK(typeof(new_quantity)='integer' AND new_quantity>=0),
        consumed_quantity INTEGER NOT NULL CHECK(typeof(consumed_quantity)='integer' AND consumed_quantity>=0 AND consumed_quantity<=old_quantity AND consumed_quantity<=new_quantity),
        outbound_quantity INTEGER NOT NULL CHECK(typeof(outbound_quantity)='integer' AND outbound_quantity>=0),
        outbound_cost_minor INTEGER NOT NULL CHECK(typeof(outbound_cost_minor)='integer' AND outbound_cost_minor>=0),
        inbound_quantity INTEGER NOT NULL CHECK(typeof(inbound_quantity)='integer' AND inbound_quantity>=0),
        inbound_cost_minor INTEGER NOT NULL CHECK(typeof(inbound_cost_minor)='integer' AND inbound_cost_minor>=0),
        new_layer_id TEXT UNIQUE REFERENCES cost_layers(id) DEFERRABLE INITIALLY DEFERRED,
        fifo_acquired_at_utc TEXT NOT NULL,fifo_sequence INTEGER NOT NULL CHECK(typeof(fifo_sequence)='integer' AND fifo_sequence>0),
        UNIQUE(correction_id,product_id),
        CHECK((inbound_quantity=0 AND new_layer_id IS NULL AND inbound_cost_minor=0) OR(inbound_quantity>0 AND new_layer_id IS NOT NULL)))''',
      '''CREATE TABLE purchase_correction_allocations(
        id TEXT PRIMARY KEY NOT NULL,line_id TEXT NOT NULL REFERENCES purchase_correction_lines(id),
        cost_layer_id TEXT NOT NULL REFERENCES cost_layers(id),
        quantity INTEGER NOT NULL CHECK(typeof(quantity)='integer' AND quantity>0),
        cost_minor INTEGER NOT NULL CHECK(typeof(cost_minor)='integer' AND cost_minor>=0),
        UNIQUE(line_id,cost_layer_id))''',
      '''CREATE TABLE purchase_correction_prices(
        correction_id TEXT NOT NULL REFERENCES purchase_corrections(document_id),product_id TEXT NOT NULL REFERENCES catalog_items(id),
        history_id INTEGER NOT NULL UNIQUE REFERENCES product_price_history(id),PRIMARY KEY(correction_id,product_id))''',
      'CREATE INDEX purchase_corrections_root ON purchase_corrections(purchase_id,revision)',
      'CREATE INDEX purchase_correction_allocation_layer ON purchase_correction_allocations(cost_layer_id)',
      'PRAGMA defer_foreign_keys=ON',
      movement.replaceFirst(
        'CREATE TABLE inventory_movements (',
        'CREATE TABLE inventory_movements_v32_buffer (',
      ),
      'INSERT INTO inventory_movements_v32_buffer SELECT *,NULL FROM inventory_movements',
      'DROP TABLE inventory_movements',
      movement,
      'INSERT INTO inventory_movements SELECT * FROM inventory_movements_v32_buffer',
      'DROP TABLE inventory_movements_v32_buffer',
      ...attached,
      _sources,
      _current,
      _items,
      _owned,
      'DROP VIEW inventory_cost_usage',
      '${definition('inventory_cost_usage')}\n UNION ALL SELECT cost_layer_id,NULL,quantity,cost_minor FROM purchase_correction_allocations',
      'DROP VIEW inventory_effective_layers',
      '''CREATE VIEW inventory_effective_layers AS
        SELECT l.id,l.product_id,l.initial_quantity,l.total_cost_minor,
          coalesce(o.fifo_sequence,l.fifo_sequence) fifo_sequence,
          l.acquired_at_utc,'purchase' source_kind
        FROM cost_layers l JOIN inventory_movements m ON m.id=l.inbound_movement_id
        JOIN business_documents d ON d.id=m.document_id AND d.status='posted'
        JOIN journal_entries e ON e.document_id=d.id AND e.status='posted'
        LEFT JOIN purchase_owned_layers o ON o.id=l.id
        UNION ALL SELECT id,product_id,initial_quantity,total_cost_minor,fifo_sequence,acquired_at_utc,source_kind FROM inventory_opening_layers''',
      'DROP VIEW inventory_reference_costs',
      '''CREATE VIEW inventory_reference_costs AS
        SELECT l.id,l.product_id,
          coalesce(i.settlement_cost_minor,l.total_cost_minor)/coalesce(i.quantity,l.initial_quantity)+
          CASE WHEN coalesce(i.settlement_cost_minor,l.total_cost_minor)%coalesce(i.quantity,l.initial_quantity)>=coalesce(i.quantity,l.initial_quantity)/2+coalesce(i.quantity,l.initial_quantity)%2 THEN 1 ELSE 0 END unit_cost_minor,
          'purchase' source_kind,coalesce(o.acquired_at_utc,l.acquired_at_utc) acquired_at_utc,coalesce(o.fifo_sequence,l.fifo_sequence) fifo_sequence
        FROM cost_layers l JOIN inventory_movements m ON m.id=l.inbound_movement_id AND m.kind IN('purchase','purchase_correction')
        JOIN business_documents d ON d.id=m.document_id AND d.status='posted' JOIN journal_entries e ON e.document_id=d.id AND e.status='posted'
        LEFT JOIN purchase_owned_layers o ON o.id=l.id LEFT JOIN purchase_effective_items i ON i.purchase_id=o.purchase_id AND i.product_id=l.product_id
        WHERE NOT EXISTS(SELECT 1 FROM purchase_correction_allocations a WHERE a.cost_layer_id=l.id)
        UNION ALL SELECT i.id,i.product_id,i.unit_cost_minor,'opening',o.occurred_at_utc,0 FROM inventory_opening_items i
        JOIN inventory_openings o ON o.document_id=i.opening_id JOIN business_documents d ON d.id=o.document_id AND d.status='posted'
        JOIN journal_entries e ON e.document_id=d.id AND e.status='posted' ''',
      'DROP TRIGGER entries_validate_posting',
      posting,
      'DROP TRIGGER sale_cost_allocations_validate_insert',
      definition('sale_cost_allocations_validate_insert')
          .replaceAll(
            'older.fifo_sequence',
            'coalesce((SELECT fifo_sequence FROM purchase_owned_layers WHERE id=older.id),older.fifo_sequence)',
          )
          .replaceAll(
            'chosen.fifo_sequence',
            'coalesce((SELECT fifo_sequence FROM purchase_owned_layers WHERE id=chosen.id),chosen.fifo_sequence)',
          ),
      '''CREATE VIEW purchase_correction_expected_journal AS
        SELECT document_id,account_id,
          CASE WHEN amount_minor>0 THEN amount_minor ELSE 0 END debit_minor,
          CASE WHEN amount_minor<0 THEN -amount_minor ELSE 0 END credit_minor
        FROM purchase_correction_components WHERE amount_minor<>0
        UNION ALL SELECT document_id,counterpart_account_id,
          CASE WHEN amount_minor<0 THEN -amount_minor ELSE 0 END,
          CASE WHEN amount_minor>0 THEN amount_minor ELSE 0 END
        FROM purchase_correction_components WHERE amount_minor<>0''',
      for (final table in [
        'purchase_corrections',
        'purchase_correction_components',
        'purchase_correction_lines',
        'purchase_correction_allocations',
        'purchase_correction_prices',
      ])
        for (final action in ['UPDATE', 'DELETE'])
          "CREATE TRIGGER ${table}_no_${action.toLowerCase()} BEFORE $action ON $table BEGIN SELECT RAISE(ABORT,'Purchase correction facts are immutable'); END",
      ..._insertGuards,
      ...old.values
          .where(
            (sql) => RegExp(
              r'CREATE TRIGGER treasury_operation_(?:entries|lines)_',
            ).hasMatch(sql),
          )
          .map(
            (sql) => sql
                .replaceAll(
                  'treasury_operation_',
                  'purchase_correction_journal_',
                )
                .replaceAll(
                  'treasury_operations operation',
                  'purchase_correction_components operation',
                ),
          ),
      '''CREATE TRIGGER purchase_corrections_insert BEFORE INSERT ON purchase_corrections BEGIN
        SELECT CASE WHEN EXISTS(SELECT 1 FROM purchase_corrections WHERE document_id=NEW.document_id OR command_id=NEW.command_id)
          OR NOT EXISTS(SELECT 1 FROM purchase_correction_requests r JOIN command_log c ON c.id=r.command_id
            JOIN business_documents d ON d.id=NEW.document_id AND d.command_id=c.id AND d.status='draft' AND d.type='purchase_correction'
            WHERE r.command_id=NEW.command_id AND r.status='executing' AND c.command_type='purchase_correction'
              AND r.purchase_id=NEW.purchase_id AND NEW.revision=r.expected_revision+1
              AND r.expected_revision=(SELECT revision FROM purchase_effective_roots WHERE purchase_id=NEW.purchase_id)
              AND json_extract(r.canonical_payload,'\$.plan.documentId')=NEW.document_id
              AND json_extract(r.canonical_payload,'\$.plan.before')=NEW.before_json
              AND json_extract(r.canonical_payload,'\$.plan.after')=NEW.after_json
              AND json_extract(r.canonical_payload,'\$.plan.after.categoryName')=NEW.category_name
              AND json_extract(r.canonical_payload,'\$.plan.after.paymentLabel')=NEW.payment_label)
          THEN RAISE(ABORT,'Correction requires its executing command and draft source') END;
        END''',
      '''CREATE TRIGGER purchase_correction_requests_update BEFORE UPDATE ON purchase_correction_requests BEGIN
        SELECT CASE WHEN NEW.command_id IS NOT OLD.command_id OR NEW.purchase_id IS NOT OLD.purchase_id OR NEW.expected_revision IS NOT OLD.expected_revision
          OR NEW.canonical_payload IS NOT OLD.canonical_payload OR NEW.prepared_at_utc IS NOT OLD.prepared_at_utc
          OR NOT((OLD.status='prepared' AND NEW.status IN('executing','rejected','discarded')) OR(OLD.status='executing' AND NEW.status='confirmed') OR(OLD.status='rejected' AND NEW.status='discarded'))
          THEN RAISE(ABORT,'Invalid correction request transition') END;
        SELECT CASE WHEN NEW.status='confirmed' AND NOT EXISTS(SELECT 1 FROM purchase_corrections c JOIN business_documents d ON d.id=c.document_id AND d.status='posted'
          JOIN journal_entries e ON e.document_id=d.id AND e.status='posted' WHERE c.command_id=NEW.command_id)
          THEN RAISE(ABORT,'Correction requires its posted facts') END;
        END''',
      '''CREATE TRIGGER purchase_correction_requests_no_delete BEFORE DELETE ON purchase_correction_requests BEGIN SELECT RAISE(ABORT,'Correction requests are durable'); END''',
      '''CREATE TRIGGER purchase_correction_document_posting BEFORE UPDATE OF status ON business_documents
        WHEN NEW.status='posted' AND NEW.type IN('purchase_correction','purchase_correction_stock','purchase_correction_funding') BEGIN
          SELECT CASE WHEN OLD.status<>'draft' OR date(NEW.occurred_at_utc,'-5 hours') IS NOT NEW.business_date
            OR NOT EXISTS(SELECT 1 FROM purchase_correction_components p JOIN purchase_corrections c ON c.document_id=p.correction_id
              JOIN purchase_correction_requests r ON r.command_id=c.command_id AND r.status='executing'
              JOIN command_log l ON l.id=r.command_id AND l.command_type='purchase_correction'
              WHERE p.document_id=NEW.id AND NEW.command_id=c.command_id
              AND json_extract(l.response_json,'\$.canonicalPayload')=r.canonical_payload)
            THEN RAISE(ABORT,'Invalid purchase correction document') END;
          SELECT CASE WHEN EXISTS(SELECT account_id,sum(debit_minor) d,sum(credit_minor) c FROM journal_lines WHERE entry_id=(SELECT id FROM journal_entries WHERE document_id=NEW.id) GROUP BY account_id
            EXCEPT SELECT account_id,sum(debit_minor),sum(credit_minor) FROM purchase_correction_expected_journal WHERE document_id=NEW.id GROUP BY account_id)
            OR EXISTS(SELECT account_id,sum(debit_minor),sum(credit_minor) FROM purchase_correction_expected_journal WHERE document_id=NEW.id GROUP BY account_id
            EXCEPT SELECT account_id,sum(debit_minor),sum(credit_minor) FROM journal_lines WHERE entry_id=(SELECT id FROM journal_entries WHERE document_id=NEW.id) GROUP BY account_id)
            THEN RAISE(ABORT,'Correction journal differs from its funding and inventory facts') END;
          SELECT CASE WHEN NEW.type='purchase_correction' AND (
            EXISTS(SELECT 1 FROM purchase_correction_components p LEFT JOIN business_documents d ON d.id=p.document_id LEFT JOIN journal_entries e ON e.document_id=d.id
              WHERE p.correction_id=NEW.id AND p.document_id<>NEW.id AND (d.status<>'posted' OR e.status IS NOT 'posted'))
            OR (SELECT count(*) FROM purchase_correction_lines WHERE correction_id=NEW.id)<>
              (SELECT json_array_length(r.canonical_payload,'\$.plan.lines') FROM purchase_correction_requests r WHERE r.command_id=NEW.command_id)
            OR (SELECT count(*) FROM purchase_correction_components WHERE correction_id=NEW.id)<>
              1+(SELECT json_array_length(r.canonical_payload,'\$.plan.funding') FROM purchase_correction_requests r WHERE r.command_id=NEW.command_id)+
              (SELECT count(*) FROM purchase_correction_lines WHERE correction_id=NEW.id AND stock_document_id IS NOT NULL)
            OR EXISTS(SELECT 1 FROM purchase_correction_lines p WHERE p.correction_id=NEW.id AND (
              p.outbound_quantity<>(SELECT coalesce(sum(quantity),0) FROM purchase_correction_allocations WHERE line_id=p.id)
              OR p.outbound_cost_minor<>(SELECT coalesce(sum(cost_minor),0) FROM purchase_correction_allocations WHERE line_id=p.id)
              OR (p.inbound_quantity>0 AND NOT EXISTS(SELECT 1 FROM cost_layers l JOIN inventory_movements m ON m.id=l.inbound_movement_id
                WHERE l.id=p.new_layer_id AND l.initial_quantity=p.inbound_quantity AND l.total_cost_minor=p.inbound_cost_minor
                  AND m.purchase_correction_line_id=p.id AND m.product_id=p.product_id AND m.document_id=p.stock_document_id
                  AND m.quantity_delta=p.inbound_quantity AND m.value_delta_minor=p.inbound_cost_minor)))))
            THEN RAISE(ABORT,'Purchase correction facts are incomplete') END;
          END''',
      'DROP VIEW purchase_spending',
      _spending(definition('purchase_spending')),
      'DROP VIEW purchase_item_costs',
      _itemCosts(definition('purchase_item_costs')),
    ];
  }

  static List<String> get _insertGuards => [
    '''CREATE TRIGGER purchase_correction_request_insert BEFORE INSERT ON purchase_correction_requests BEGIN
      SELECT CASE WHEN NEW.status<>'prepared' OR EXISTS(SELECT 1 FROM purchase_correction_requests WHERE command_id=NEW.command_id)
        OR EXISTS(SELECT 1 FROM command_log WHERE id=NEW.command_id)
        OR NOT EXISTS(SELECT 1 FROM purchase_effective_roots WHERE purchase_id=NEW.purchase_id AND revision=NEW.expected_revision)
        THEN RAISE(ABORT,'Invalid or reused correction request') END; END''',
    for (final spec in [
      ('purchase_correction_components', 'document_id', 'NEW.correction_id'),
      ('purchase_correction_lines', 'id', 'NEW.correction_id'),
      ('purchase_correction_prices', 'history_id', 'NEW.correction_id'),
      (
        'purchase_correction_allocations',
        'id',
        '(SELECT correction_id FROM purchase_correction_lines WHERE id=NEW.line_id)',
      ),
    ])
      '''CREATE TRIGGER ${spec.$1}_insert BEFORE INSERT ON ${spec.$1} BEGIN
        SELECT CASE WHEN EXISTS(SELECT 1 FROM ${spec.$1} WHERE ${spec.$2}=NEW.${spec.$2})
          OR NOT EXISTS(SELECT 1 FROM purchase_corrections c JOIN purchase_correction_requests r ON r.command_id=c.command_id AND r.status='executing'
            JOIN business_documents d ON d.id=c.document_id AND d.status='draft' WHERE c.document_id=${spec.$3})
          THEN RAISE(ABORT,'Correction facts require an executing draft') END; END''',
    '''CREATE TRIGGER purchase_correction_component_plan BEFORE INSERT ON purchase_correction_components BEGIN
      SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM purchase_corrections c JOIN purchase_correction_requests r ON r.command_id=c.command_id
        WHERE c.document_id=NEW.correction_id AND (
          (NEW.kind='metadata' AND NEW.document_id=c.document_id AND NEW.amount_minor=0 AND NEW.account_id IS NULL AND NEW.counterpart_account_id IS NULL)
          OR (NEW.kind='stock' AND EXISTS(SELECT 1 FROM json_each(r.canonical_payload,'\$.plan.lines') j
            WHERE json_extract(j.value,'\$.stockDocumentId')=NEW.document_id
            AND NEW.amount_minor=json_extract(j.value,'\$.inCost')-json_extract(j.value,'\$.outCost') AND NEW.account_id='system:inventory'))
          OR (NEW.kind='funding' AND EXISTS(SELECT 1 FROM json_each(r.canonical_payload,'\$.plan.funding') j
            WHERE json_extract(j.value,'\$.documentId')=NEW.document_id AND NEW.amount_minor=json_extract(j.value,'\$.debitDelta') AND NEW.account_id=json_extract(j.value,'\$.ledger')))))
        OR (NEW.amount_minor<>0 AND NEW.counterpart_account_id IS NOT 'purchase:correction-expense')
        THEN RAISE(ABORT,'Correction component differs from its plan') END; END''',
    '''CREATE TRIGGER purchase_correction_line_plan BEFORE INSERT ON purchase_correction_lines BEGIN
      SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM purchase_corrections c JOIN purchase_correction_requests r ON r.command_id=c.command_id,
        json_each(r.canonical_payload,'\$.plan.lines') j WHERE c.document_id=NEW.correction_id
          AND json_extract(j.value,'\$.id')=NEW.id
          ${[('product_id', 'productId'), ('stock_document_id', 'stockDocumentId'), ('old_quantity', 'oldQuantity'), ('new_quantity', 'newQuantity'), ('consumed_quantity', 'consumed'), ('outbound_quantity', 'outQuantity'), ('outbound_cost_minor', 'outCost'), ('inbound_quantity', 'inQuantity'), ('inbound_cost_minor', 'inCost'), ('new_layer_id', 'layerId'), ('fifo_acquired_at_utc', 'fifoDate'), ('fifo_sequence', 'fifoSequence')].map((p) => "AND NEW.${p.$1} IS json_extract(j.value,'\$.${p.$2}')").join('\n')})
        THEN RAISE(ABORT,'Correction inventory differs from its plan') END; END''',
    '''CREATE TRIGGER purchase_correction_allocation_plan BEFORE INSERT ON purchase_correction_allocations BEGIN
      SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM purchase_correction_lines p JOIN purchase_corrections c ON c.document_id=p.correction_id
        JOIN purchase_correction_requests r ON r.command_id=c.command_id,json_each(r.canonical_payload,'\$.plan.lines') j,
        json_each(j.value,'\$.allocations') a WHERE p.id=NEW.line_id AND json_extract(j.value,'\$.id')=p.id
          AND json_extract(a.value,'\$.id')=NEW.id AND json_extract(a.value,'\$.layerId')=NEW.cost_layer_id
          AND json_extract(a.value,'\$.quantity')=NEW.quantity AND json_extract(a.value,'\$.cost')=NEW.cost_minor)
        THEN RAISE(ABORT,'Correction allocation differs from its plan') END; END''',
  ];

  static const _sources = '''CREATE VIEW purchase_edit_sources AS
    SELECT r.command_id purchase_id,'batch' origin_kind,r.category_name_snapshot category_name,r.payment_label_snapshot payment_label,
      r.occurred_at_utc,r.canonical_payload body_json
    FROM purchase_batch_requests r WHERE r.status='confirmed'
    UNION ALL SELECT r.command_id,'single',e.category_name_snapshot,e.payment_option_label_snapshot,r.occurred_at_utc,
      json_object('version',1,'commandId',r.command_id,'categoryId',e.category_id,'paymentOptionId',coalesce(e.payment_option_id,'investment'),
        'totalPaidMinor',e.total_cost_minor,'occurredAtUtc',r.occurred_at_utc,'items',json_array(json_object(
          'input',json_set(json_extract(r.canonical_payload,'\$.input'),'\$.commandId','edit-line:'||r.command_id,'\$.supplierId',e.supplier_id),
          'declaredCostMinor',e.total_cost_minor,'settlementCostMinor',e.total_cost_minor)))
    FROM paid_purchase_requests r JOIN paid_purchase_entries e ON e.request_id=r.command_id AND r.status='confirmed'
    WHERE NOT EXISTS(SELECT 1 FROM purchase_batch_items b WHERE b.child_command_id=r.command_id)''';

  static const _current = '''CREATE VIEW purchase_effective_roots AS
    SELECT s.purchase_id,s.origin_kind,coalesce(c.category_name,s.category_name) category_name,
      coalesce(c.payment_label,s.payment_label) payment_label,s.occurred_at_utc,
      coalesce(c.after_json,s.body_json) body_json,coalesce(c.revision,0) revision
    FROM purchase_edit_sources s LEFT JOIN purchase_corrections c ON c.purchase_id=s.purchase_id
      AND c.revision=(SELECT max(p.revision) FROM purchase_corrections p
        JOIN business_documents d ON d.id=p.document_id AND d.status='posted'
        JOIN purchase_correction_requests r ON r.command_id=p.command_id AND r.status='confirmed'
        WHERE p.purchase_id=s.purchase_id)''';

  static const _items = '''CREATE VIEW purchase_effective_items AS
    SELECT r.purchase_id,r.origin_kind,r.occurred_at_utc,r.revision,
      json_extract(r.body_json,'\$.categoryId') category_id,r.category_name,
      json_extract(j.value,'\$.input.productId') product_id,json_extract(j.value,'\$.input.productName') product_name,
      coalesce(json_extract(j.value,'\$.input.supplierId'),e.supplier_id) supplier_id,
      json_extract(j.value,'\$.input.supplierName') supplier_name,
      json_extract(j.value,'\$.input.quantity') quantity,
      json_extract(j.value,'\$.declaredCostMinor') cost_minor,
      json_extract(j.value,'\$.settlementCostMinor') settlement_cost_minor
    FROM purchase_effective_roots r,json_each(r.body_json,'\$.items') j
    LEFT JOIN paid_purchase_entries e ON e.request_id=json_extract(j.value,'\$.input.commandId')''';

  static const _owned = '''CREATE VIEW purchase_owned_layers AS
    SELECT coalesce(b.batch_id,e.request_id) purchase_id,l.id,l.product_id,l.acquired_at_utc,l.fifo_sequence
    FROM cost_layers l JOIN inventory_movements m ON m.id=l.inbound_movement_id AND m.kind='purchase'
    JOIN paid_purchase_entries e ON e.purchase_document_id=m.document_id LEFT JOIN purchase_batch_items b ON b.child_command_id=e.request_id
    UNION ALL SELECT c.purchase_id,l.id,l.product_id,p.fifo_acquired_at_utc,p.fifo_sequence
    FROM purchase_correction_lines p JOIN purchase_corrections c ON c.document_id=p.correction_id
    JOIN cost_layers l ON l.id=p.new_layer_id''';

  static String _spending(String old) => '''$old
    UNION ALL SELECT c.purchase_id,json_extract(c.before_json,'\$.categoryId'),coalesce(json_extract(c.before_json,'\$.categoryName'),s.category_name),
      json_extract(c.before_json,'\$.paymentOptionId'),'Corrección de compra',-json_extract(c.before_json,'\$.totalPaidMinor'),d.occurred_at_utc
      FROM purchase_corrections c JOIN purchase_edit_sources s ON s.purchase_id=c.purchase_id JOIN business_documents d ON d.id=c.document_id AND d.status='posted'
    UNION ALL SELECT c.purchase_id,json_extract(c.after_json,'\$.categoryId'),c.category_name,
      json_extract(c.after_json,'\$.paymentOptionId'),c.payment_label,json_extract(c.after_json,'\$.totalPaidMinor'),d.occurred_at_utc
      FROM purchase_corrections c JOIN business_documents d ON d.id=c.document_id AND d.status='posted' ''';

  static String _itemCosts(String old) => '''$old
    UNION ALL SELECT c.purchase_id,json_extract(j.value,'\$.input.productId'),json_extract(j.value,'\$.input.productName'),
      json_extract(c.before_json,'\$.categoryId'),coalesce(json_extract(c.before_json,'\$.categoryName'),s.category_name),json_extract(j.value,'\$.input.supplierName'),
      -json_extract(j.value,'\$.input.quantity'),-json_extract(j.value,'\$.declaredCostMinor'),d.occurred_at_utc
      FROM purchase_corrections c JOIN purchase_edit_sources s ON s.purchase_id=c.purchase_id JOIN business_documents d ON d.id=c.document_id AND d.status='posted',json_each(c.before_json,'\$.items') j
    UNION ALL SELECT c.purchase_id,json_extract(j.value,'\$.input.productId'),json_extract(j.value,'\$.input.productName'),
      json_extract(c.after_json,'\$.categoryId'),c.category_name,json_extract(j.value,'\$.input.supplierName'),
      json_extract(j.value,'\$.input.quantity'),json_extract(j.value,'\$.declaredCostMinor'),d.occurred_at_utc
      FROM purchase_corrections c JOIN business_documents d ON d.id=c.document_id AND d.status='posted',json_each(c.after_json,'\$.items') j ''';
}
