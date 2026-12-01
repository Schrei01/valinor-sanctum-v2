part of 'sqlite_stock_intake_store.dart';

CatalogProduct _correctionProduct(Map<String, dynamic> p) => CatalogProduct(
  id: p['id'] as String,
  name: p['name'] as String,
  sku: p['sku'] as String?,
  categoryId: p['categoryId'] as String?,
  listPriceMinor: p['listPriceMinor'] as int,
  isActive: p['isActive'] as bool,
  isEvent: p['isEvent'] as bool? ?? false,
  isService: p['isService'] as bool? ?? false,
  isVariablePrice: p['isVariablePrice'] as bool? ?? false,
);

Map<String, Object?> _correctionProductJson(CatalogProduct p) => {
  'id': p.id,
  'name': p.name,
  'sku': p.sku,
  'categoryId': p.categoryId,
  'listPriceMinor': p.listPriceMinor,
  'isActive': p.isActive,
  'isEvent': p.isEvent,
  'isService': p.isService,
  'isVariablePrice': p.isVariablePrice,
};

PurchaseBatchCommand _correctionBatch(Map<String, dynamic> p) =>
    PurchaseBatchCommand(
      commandId: p['commandId'] as String,
      categoryId: p['categoryId'] as String,
      paymentOptionId: p['paymentOptionId'] as String,
      totalPaidMinor: p['totalPaidMinor'] as int,
      occurredAtUtc: DateTime.parse(p['occurredAtUtc'] as String).toUtc(),
      items: [
        for (final row in p['items'] as List)
          (() {
            final i = (row as Map)['input'] as Map;
            return StockIntakeCommand(
              commandId: i['commandId'] as String,
              productId: i['productId'] as String,
              expectedProduct: i['expectedProduct'] == null
                  ? null
                  : _correctionProduct(
                      Map<String, dynamic>.from(i['expectedProduct'] as Map),
                    ),
              productName: i['productName'] as String,
              sku: i['sku'] as String?,
              categoryId: p['categoryId'] as String,
              supplierId: i['supplierId'] as String?,
              supplierName: i['supplierName'] as String,
              totalPurchasePriceMinor: row['declaredCostMinor'] as int,
              listPriceMinor: i['listPriceMinor'] as int,
              quantity: i['quantity'] as int,
              paymentOptionId: p['paymentOptionId'] as String,
              occurredAtUtc: DateTime.parse(
                p['occurredAtUtc'] as String,
              ).toUtc(),
            );
          })(),
      ],
    );

Map<String, Object?> _correctionBody(PurchaseBatchCommand c) {
  c.validate();
  final costs = c.settlementCosts;
  SqliteStockIntakeStore._id(c.commandId);
  SqliteStockIntakeStore._businessDate(c.occurredAtUtc);
  return {
    'version': 1,
    'commandId': c.commandId,
    'categoryId': c.categoryId,
    'paymentOptionId': c.paymentOptionId,
    'totalPaidMinor': c.totalPaidMinor,
    'occurredAtUtc': c.occurredAtUtc.toIso8601String(),
    'items': [
      for (var n = 0; n < c.items.length; n++)
        (() {
          final i = c.items[n];
          for (final id in [
            i.commandId,
            i.productId,
            i.categoryId,
            i.paymentOptionId,
            if (i.supplierId != null) i.supplierId!,
          ]) {
            SqliteStockIntakeStore._id(id);
          }
          SqliteStockIntakeStore._nonnegative(
            BigInt.from(i.listPriceMinor),
            'PVP',
          );
          SqliteStockIntakeStore._nonnegative(
            BigInt.from(i.quantity) * BigInt.from(i.listPriceMinor),
            'Valor al público',
          );
          return {
            'input': {
              'commandId': i.commandId,
              'productId': i.productId,
              'expectedProduct': i.expectedProduct == null
                  ? null
                  : _correctionProductJson(i.expectedProduct!),
              'productName': SqliteStockIntakeStore._text(
                i.productName,
                'Nombre',
                160,
              ),
              'sku': i.sku == null || i.sku!.trim().isEmpty
                  ? null
                  : SqliteStockIntakeStore._text(i.sku!, 'SKU', 80),
              'categoryId': c.categoryId,
              'supplierId': i.supplierId,
              'supplierName': SqliteStockIntakeStore._text(
                i.supplierName,
                'Proveedor',
                160,
              ),
              'totalPurchasePriceMinor': i.totalCostMinor,
              'unitPurchasePriceMinor': null,
              'listPriceMinor': i.listPriceMinor,
              'quantity': i.quantity,
              'paymentOptionId': c.paymentOptionId,
              'occurredAtUtc': c.occurredAtUtc.toIso8601String(),
            },
            'declaredCostMinor': i.totalCostMinor,
            'settlementCostMinor': costs[n],
          };
        })(),
    ],
  };
}

PreparedPurchaseCorrection _preparedCorrection(Map<String, Object?> r) {
  final p =
      jsonDecode(r['canonical_payload'] as String) as Map<String, dynamic>;
  final i = p['input'] as Map<String, dynamic>;
  return PreparedPurchaseCorrection(
    command: PurchaseCorrectionCommand(
      commandId: r['command_id'] as String,
      purchaseId: r['purchase_id'] as String,
      expectedRevision: r['expected_revision'] as int,
      updated: _correctionBatch(i['updated'] as Map<String, dynamic>),
      occurredAtUtc: DateTime.parse(i['occurredAtUtc'] as String).toUtc(),
    ),
    status: r['status'] as String,
    preparedAtUtc: DateTime.parse(r['prepared_at_utc'] as String).toUtc(),
    rejectionReason: r['rejection_reason'] as String?,
  );
}

extension _PurchaseCorrections on SqliteStockIntakeStore {
  Future<Map<String, CatalogProduct>> _correctionProducts(
    DatabaseExecutor txn,
  ) async => {
    for (final p in await txn.rawQuery(
      '''SELECT p.*,EXISTS(SELECT 1 FROM events WHERE product_id=p.id) is_event,
      EXISTS(SELECT 1 FROM catalog_services WHERE product_id=p.id) is_service FROM catalog_items p''',
    ))
      p['id'] as String: CatalogProduct(
        id: p['id'] as String,
        name: p['name'] as String,
        sku: p['sku'] as String?,
        categoryId: p['category_id'] as String?,
        listPriceMinor: p['list_price_minor'] as int,
        isActive: p['is_active'] == 1,
        isEvent: p['is_event'] == 1,
        isService: p['is_service'] == 1,
      ),
  };

  Future<PurchaseEditState> _editState(
    DatabaseExecutor txn,
    String id, {
    bool currentProducts = false,
  }) async {
    SqliteStockIntakeStore._id(id);
    final rows = await txn.query(
      'purchase_effective_roots',
      where: 'purchase_id=?',
      whereArgs: [id],
    );
    if (rows.length != 1) {
      throw const StockIntakeValidationException(
        'No se encontró la compra registrada.',
      );
    }
    final r = rows.single;
    final p = jsonDecode(r['body_json'] as String) as Map<String, dynamic>;
    if (currentProducts) {
      final products = await _correctionProducts(txn);
      for (final item in p['items'] as List) {
        final i = item['input'] as Map<String, dynamic>;
        final product = products[i['productId']];
        if (product == null) {
          throw const StockIntakeValidationException(
            'Falta un producto de esta compra.',
          );
        }
        i['expectedProduct'] = _correctionProductJson(product);
        // A supplier created by the original receipt did not necessarily have
        // an ID in its input; retrieve its immutable receipt association.
        if (i['supplierId'] == null) {
          final sources = await txn.query(
            'purchase_effective_items',
            where: 'purchase_id=? AND product_id=?',
            whereArgs: [id, product.id],
          );
          i['supplierId'] = sources.single['supplier_id'];
        }
      }
    }
    return PurchaseEditState(
      purchaseId: id,
      revision: r['revision'] as int,
      command: _correctionBatch(p),
      categoryName: r['category_name'] as String,
      paymentLabel: r['payment_label'] as String,
    );
  }

  Map<String, Object?> _correctionInput(PurchaseCorrectionCommand c) {
    SqliteStockIntakeStore._id(c.commandId);
    SqliteStockIntakeStore._id(c.purchaseId);
    SqliteStockIntakeStore._businessDate(c.occurredAtUtc);
    if (c.expectedRevision < 0 || c.updated.commandId != c.purchaseId) {
      throw const StockIntakeValidationException(
        'La corrección no corresponde a esta compra.',
      );
    }
    return {
      'commandId': c.commandId,
      'purchaseId': c.purchaseId,
      'expectedRevision': c.expectedRevision,
      'occurredAtUtc': c.occurredAtUtc.toIso8601String(),
      'updated': _correctionBody(c.updated),
    };
  }

  Future<PreparedPurchaseCorrection> _prepareCorrection(
    PurchaseCorrectionCommand c,
  ) async {
    final input = _correctionInput(c);
    return _database.database.transaction((txn) async {
      final old = await txn.query(
        'purchase_correction_requests',
        where: 'command_id=?',
        whereArgs: [c.commandId],
      );
      if (old.isNotEmpty) {
        final p =
            jsonDecode(old.single['canonical_payload'] as String)
                as Map<String, dynamic>;
        if (jsonEncode(p['input']) != jsonEncode(input) ||
            old.single['status'] == 'discarded') {
          throw const StockIntakeValidationException(
            'El identificador corresponde a otra corrección.',
          );
        }
        return _preparedCorrection(old.single);
      }
      await SqliteStockIntakeStore._unused(txn, c.commandId);
      final reserved = await txn.rawQuery(
        '''
        SELECT command_id FROM paid_purchase_requests WHERE command_id=?
        UNION ALL SELECT command_id FROM purchase_batch_requests WHERE command_id=?
        UNION ALL SELECT child_command_id FROM purchase_batch_items WHERE child_command_id=?''',
        [c.commandId, c.commandId, c.commandId],
      );
      if (reserved.isNotEmpty) {
        throw const StockIntakeValidationException(
          'El identificador pertenece a otra compra.',
        );
      }
      final ids = <String, dynamic>{};
      final plan = await _correctionPlan(txn, c, ids);
      final row = <String, Object?>{
        'command_id': c.commandId,
        'purchase_id': c.purchaseId,
        'expected_revision': c.expectedRevision,
        'canonical_payload': jsonEncode({
          'version': 1,
          'input': input,
          'ids': ids,
          'plan': plan,
        }),
        'prepared_at_utc': DateTime.now().toUtc().toIso8601String(),
        'status': 'prepared',
      };
      await txn.insert('purchase_correction_requests', row);
      return _preparedCorrection(row);
    }, exclusive: true);
  }

  Future<Map<String, Object?>> _correctionPlan(
    DatabaseExecutor txn,
    PurchaseCorrectionCommand c,
    Map<String, dynamic> ids,
  ) async {
    String id(String key) => ids.putIfAbsent(key, InventoryIds.next) as String;
    final state = await _editState(txn, c.purchaseId);
    if (state.revision != c.expectedRevision) {
      throw const StockIntakeValidationException(
        'La compra fue corregida en otra ventana. Cancela la edición y vuelve a abrirla.',
      );
    }
    if (c.updated.occurredAtUtc != state.command.occurredAtUtc ||
        c.occurredAtUtc.isBefore(state.command.occurredAtUtc)) {
      throw const StockIntakeValidationException(
        'La fecha original se conserva; la corrección no puede ser anterior a la compra.',
      );
    }
    final category = await SqliteStockIntakeStore._category(
      txn,
      c.updated.categoryId,
    );
    if ((category['name'] as String).trim().toLowerCase() == 'evento') {
      throw const StockIntakeValidationException(
        'Los eventos se corrigen desde Catálogo, no desde Compras.',
      );
    }
    final profile = await SqliteStockIntakeStore._profile(txn);
    final before = <String, Object?>{
      ..._correctionBody(state.command),
      'categoryName': state.categoryName,
      'paymentLabel': state.paymentLabel,
    };
    final after = <String, Object?>{
      ..._correctionBody(c.updated),
      'categoryName': category['name'],
    };
    final products = await _correctionProducts(txn);
    final oldItems = {for (final i in state.command.items) i.productId: i};
    final newItems = {for (final i in c.updated.items) i.productId: i};
    final oldCosts = {
      for (var n = 0; n < state.command.items.length; n++)
        state.command.items[n].productId: state.command.settlementCosts[n],
    };
    final newCosts = {
      for (var n = 0; n < c.updated.items.length; n++)
        c.updated.items[n].productId: c.updated.settlementCosts[n],
    };
    final owned = await txn.rawQuery(
      '''SELECT o.*,l.initial_quantity,l.total_cost_minor,
      coalesce((SELECT sum(u.quantity) FROM inventory_cost_usage u WHERE u.cost_layer_id=l.id),0) used_quantity,
      coalesce((SELECT sum(u.cost_minor) FROM inventory_cost_usage u WHERE u.cost_layer_id=l.id),0) used_cost
      FROM purchase_owned_layers o JOIN cost_layers l ON l.id=o.id WHERE o.purchase_id=? ORDER BY o.fifo_sequence,o.id''',
      [c.purchaseId],
    );
    if (owned.isEmpty) {
      throw const StockIntakeValidationException(
        'No se encontraron los ingresos originales de esta compra.',
      );
    }
    final rootSequence = owned
        .map((r) => r['fifo_sequence'] as int)
        .reduce((a, b) => a < b ? a : b);
    final supplierRows = await txn.query(
      'counterparties',
      where: 'is_supplier=1',
    );
    final suppliers = <Map<String, Object?>>[],
        catalog = <Map<String, Object?>>[],
        lines = <Map<String, Object?>>[];
    final afterItems = (after['items'] as List).cast<Map<String, Object?>>();
    for (var n = 0; n < c.updated.items.length; n++) {
      final item = c.updated.items[n],
          current = products[item.productId],
          previous = oldItems[item.productId];
      if (isDayPassName(item.productName)) {
        throw const StockIntakeValidationException(
          'Pasadía se vende desde Ventas y no recibe compras.',
        );
      }
      if (current == null) {
        if (item.expectedProduct != null) {
          throw const StockIntakeValidationException(
            'El producto cambió durante la edición.',
          );
        }
        final collision = products.values.where(
          (p) =>
              p.name.trim().toLowerCase() ==
              item.productName.trim().toLowerCase(),
        );
        if (collision.isNotEmpty) {
          throw const StockIntakeValidationException(
            'El producto ya existe. Selecciónalo por su nombre.',
          );
        }
        await SqliteStockIntakeStore._checkSku(txn, item.sku, item.productId);
        catalog.add({
          'id': item.productId,
          'new': true,
          'name': item.productName.trim(),
          'sku': item.sku,
          'categoryId': c.updated.categoryId,
          'price': item.listPriceMinor,
        });
      } else {
        final physical = (await txn.query(
          'catalog_items',
          where: 'id=?',
          whereArgs: [current.id],
        )).single;
        if (physical['kind'] != 'product' ||
            physical['unit_code'] != 'unit' ||
            physical['quantity_scale'] != 0) {
          throw const StockIntakeValidationException(
            'La compra solo admite productos físicos por unidades.',
          );
        }
        if (item.expectedProduct == null ||
            jsonEncode(_correctionProductJson(current)) !=
                jsonEncode(_correctionProductJson(item.expectedProduct!))) {
          throw const StockIntakeValidationException(
            'Cambió un producto del catálogo. Cancela la edición y vuelve a abrir la compra.',
          );
        }
        if (current.isUnlimited || current.categoryId != c.updated.categoryId) {
          throw const StockIntakeValidationException(
            'Todos los artículos deben ser mercancía de la misma categoría.',
          );
        }
        if (!current.isActive &&
            (previous == null || item.quantity > previous.quantity)) {
          throw const StockIntakeValidationException(
            'No se pueden agregar unidades de un producto inactivo.',
          );
        }
        final priceChanged =
            (previous == null ||
                previous.listPriceMinor != item.listPriceMinor) &&
            current.listPriceMinor != item.listPriceMinor;
        final skuChanged =
            (previous == null || previous.sku != item.sku) &&
            current.sku != item.sku;
        if (skuChanged) {
          await SqliteStockIntakeStore._checkSku(txn, item.sku, item.productId);
        }
        if (priceChanged || skuChanged) {
          catalog.add({
            'id': item.productId,
            'new': false,
            'expected': _correctionProductJson(current),
            'price': priceChanged
                ? item.listPriceMinor
                : current.listPriceMinor,
            'priceChanged': priceChanged,
            if (skuChanged) 'sku': (afterItems[n]['input'] as Map)['sku'],
          });
        }
      }
      var supplier = supplierRows
          .where((s) => s['id'] == item.supplierId && s['is_supplier'] == 1)
          .firstOrNull;
      supplier ??= supplierRows
          .where(
            (s) =>
                (s['name'] as String).trim().toLowerCase() ==
                    item.supplierName.trim().toLowerCase() &&
                s['is_active'] == 1,
          )
          .firstOrNull;
      if (supplier == null) {
        supplier = {
          'id': id('supplier:${item.supplierName.trim().toLowerCase()}'),
          'name': item.supplierName.trim(),
          'is_supplier': 1,
          'is_customer': 0,
          'is_active': 1,
        };
        if (!suppliers.any((s) => s['id'] == supplier!['id'])) {
          suppliers.add(supplier);
        }
      }
      (afterItems[n]['input'] as Map<String, Object?>)['supplierId'] =
          supplier['id'];
    }
    final globalStock = await _correctionGlobalStock(txn);
    for (final productId in {
      ...oldItems.keys,
      ...newItems.keys,
    }.toList()..sort()) {
      final old = oldItems[productId], next = newItems[productId];
      final oldQ = old?.quantity ?? 0, newQ = next?.quantity ?? 0;
      final layers = owned.where((r) => r['product_id'] == productId).toList();
      var available = BigInt.zero, value = BigInt.zero;
      final allocations = <Map<String, Object?>>[];
      for (final l in layers) {
        final q = (l['initial_quantity'] as int) - (l['used_quantity'] as int);
        final cost = (l['total_cost_minor'] as int) - (l['used_cost'] as int);
        if (q < 0 || cost < 0) {
          throw const StockIntakeValidationException(
            'El inventario de la compra no concilia.',
          );
        }
        available += BigInt.from(q);
        value += BigInt.from(cost);
        if (q > 0) {
          allocations.add({
            'id': id('allocation:$productId:${l['id']}'),
            'layerId': l['id'],
            'quantity': q,
            'cost': cost,
          });
        }
      }
      if (available > BigInt.from(oldQ)) {
        throw const StockIntakeValidationException(
          'Las existencias de la compra no concilian con su cantidad.',
        );
      }
      final consumed = oldQ - available.toInt();
      if (newQ < consumed) {
        throw StockIntakeValidationException(
          '${old?.productName ?? productId}: ya se vendieron, usaron o descontaron $consumed unidades; no puedes dejar una cantidad menor.',
        );
      }
      final change =
          oldQ != newQ ||
          (oldCosts[productId] ?? 0) != (newCosts[productId] ?? 0);
      if (!change) continue;
      final remaining = newQ - consumed;
      final newValue = remaining == 0
          ? 0
          : fifoFrontRemainderCostForRange(
              totalCostMinor: newCosts[productId]!,
              totalQuantity: newQ,
              startInclusive: consumed,
              endExclusive: newQ,
            );
      final currentStock = globalStock[productId];
      SqliteStockIntakeStore._nonnegative(
        (currentStock?.quantity ?? BigInt.zero) -
            available +
            BigInt.from(remaining),
        'Existencias',
      );
      SqliteStockIntakeStore._nonnegative(
        (currentStock?.cost ?? BigInt.zero) - value + BigInt.from(newValue),
        'Valor de inventario',
      );
      if (available > BigInt.zero || remaining > 0) {
        await _correctionChronology(txn, c.occurredAtUtc, productId: productId);
      }
      final hasStock = available > BigInt.zero || remaining > 0;
      lines.add({
        'id': id('line:$productId'),
        'productId': productId,
        'stockDocumentId': hasStock ? id('stock:$productId') : null,
        'oldQuantity': oldQ,
        'newQuantity': newQ,
        'consumed': consumed,
        'outQuantity': available.toInt(),
        'outCost': value.toInt(),
        'inQuantity': remaining,
        'inCost': newValue,
        'layerId': remaining > 0 ? id('layer:$productId') : null,
        'movementId': remaining > 0 ? id('movement:$productId') : null,
        'fifoDate': state.command.occurredAtUtc.toIso8601String(),
        'fifoSequence': layers.isEmpty
            ? rootSequence
            : layers.first['fifo_sequence'],
        'allocations': allocations,
      });
    }
    final funding = <Map<String, Object?>>[];
    final changes = purchaseFundingChanges(state.command, c.updated);
    // Refunds precede charges within the same atomic transaction.
    final ordered = changes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final cashBalances = await SqliteStockIntakeStore._balances(txn);
    for (final change in ordered) {
      final option = await SqliteStockIntakeStore._option(txn, change.key);
      final investment = change.key == InvestmentLedger.optionId;
      String ledger;
      if (investment) {
        ledger = InvestmentLedger.accountId;
      } else {
        final account = (await txn.query(
          'cash_accounts',
          where: 'id=?',
          whereArgs: [option['cashAccountId']],
        )).single;
        ledger = account['ledger_account_id'] as String;
      }
      final signedDelta = investment ? -change.value : change.value;
      final current = investment
          ? BigInt.from(await InvestmentLedger.balance(txn))
          : (cashBalances[ledger] ?? BigInt.zero);
      final result = current + BigInt.from(signedDelta);
      if (result < BigInt.zero) {
        throw StockIntakeValidationException(
          investment
              ? 'La corrección reduciría Inversión por debajo de cero.'
              : 'El saldo de ${option['paymentOptionLabel']} no alcanza para corregir la compra.',
        );
      }
      SqliteStockIntakeStore._nonnegative(result, 'Saldo resultante');
      if (!investment) cashBalances[ledger] = result;
      await _correctionChronology(txn, c.occurredAtUtc, ledger: ledger);
      funding.add({
        'documentId': id('funding:${change.key}'),
        'option': option,
        'ledger': ledger,
        'debitDelta': change.value,
        'investment': investment,
      });
    }
    final newOption = await SqliteStockIntakeStore._option(
      txn,
      c.updated.paymentOptionId,
    );
    after['paymentLabel'] =
        state.command.paymentOptionId == c.updated.paymentOptionId
        ? state.paymentLabel
        : newOption['paymentOptionLabel'];
    return {
      'documentId': id('root'),
      'profileId': profile.profileId,
      'currency': profile.currencyCode,
      'scale': profile.moneyScale,
      'before': before,
      'after': after,
      'suppliers': suppliers,
      'catalog': catalog,
      'lines': lines,
      'funding': funding,
      'revision': state.revision + 1,
    };
  }

  Future<void> _correctionChronology(
    DatabaseExecutor txn,
    DateTime at, {
    String? productId,
    String? ledger,
  }) async {
    final dates = ledger != null
        ? await txn.rawQuery(
            '''SELECT d.occurred_at_utc FROM journal_lines l JOIN journal_entries e ON e.id=l.entry_id AND e.status='posted'
      JOIN business_documents d ON d.id=e.document_id AND d.status='posted' WHERE l.account_id=?''',
            [ledger],
          )
        : await txn.rawQuery(
            '''
      SELECT d.occurred_at_utc FROM inventory_movements m JOIN business_documents d ON d.id=m.document_id AND d.status='posted' WHERE m.product_id=?
      UNION ALL SELECT d.occurred_at_utc FROM sale_outflows o JOIN business_documents d ON d.id=o.document_id AND d.status='posted' WHERE o.product_id=?
      UNION ALL SELECT d.occurred_at_utc FROM event_products p JOIN business_documents d ON d.id=p.event_id AND d.status='posted' WHERE p.product_id=?
      UNION ALL SELECT d.occurred_at_utc FROM stock_adjustments p JOIN business_documents d ON d.id=p.document_id AND d.status='posted' WHERE p.product_id=?
      UNION ALL SELECT d.occurred_at_utc FROM purchase_correction_lines p JOIN business_documents d ON d.id=p.stock_document_id AND d.status='posted' WHERE p.product_id=?''',
            [productId, productId, productId, productId, productId],
          );
    if (dates.any(
      (r) => DateTime.parse(r['occurred_at_utc'] as String).isAfter(at),
    )) {
      throw const StockIntakeValidationException(
        'Hay movimientos posteriores. Revisa la corrección para registrarla con la fecha actual.',
      );
    }
  }

  Future<Map<String, ({BigInt quantity, BigInt cost})>> _correctionGlobalStock(
    DatabaseExecutor txn,
  ) async {
    final result = <String, ({BigInt quantity, BigInt cost})>{};
    final rows = await txn.rawQuery(
      '''SELECT l.product_id,l.initial_quantity,l.total_cost_minor,
      coalesce((SELECT sum(u.quantity) FROM inventory_cost_usage u WHERE
        (l.source_kind='purchase' AND u.cost_layer_id=l.id) OR(l.source_kind='opening' AND u.opening_item_id=l.id)),0) used_quantity,
      coalesce((SELECT sum(u.cost_minor) FROM inventory_cost_usage u WHERE
        (l.source_kind='purchase' AND u.cost_layer_id=l.id) OR(l.source_kind='opening' AND u.opening_item_id=l.id)),0) used_cost
      FROM inventory_effective_layers l''',
    );
    for (final r in rows) {
      final id = r['product_id'] as String, old = result[id];
      result[id] = (
        quantity:
            (old?.quantity ?? BigInt.zero) +
            BigInt.from(r['initial_quantity'] as int) -
            BigInt.from(r['used_quantity'] as int),
        cost:
            (old?.cost ?? BigInt.zero) +
            BigInt.from(r['total_cost_minor'] as int) -
            BigInt.from(r['used_cost'] as int),
      );
    }
    return result;
  }

  Future<void> _confirmCorrection(String commandId) async {
    try {
      await _database.database.transaction((txn) async {
        final requests = await txn.query(
          'purchase_correction_requests',
          where: 'command_id=?',
          whereArgs: [commandId],
        );
        if (requests.length != 1) {
          throw const StockIntakeValidationException(
            'No existe la corrección guardada.',
          );
        }
        final row = requests.single,
            canonical = row['canonical_payload'] as String;
        final logged = await txn.query(
          'command_log',
          where: 'id=?',
          whereArgs: [commandId],
        );
        if (logged.isNotEmpty) {
          final l = logged.single;
          final response = jsonDecode(l['response_json'] as String) as Map;
          if (l['command_type'] != 'purchase_correction' ||
              l['payload_hash'] != DatabaseSchema.checksum(canonical) ||
              response['canonicalPayload'] != canonical) {
            throw const StockIntakeValidationException(
              'La respuesta no coincide con esta corrección.',
            );
          }
          return;
        }
        if (row['status'] != 'prepared') {
          throw const StockIntakeValidationException(
            'La corrección debe revisarse antes de registrarla.',
          );
        }
        final p = jsonDecode(canonical) as Map<String, dynamic>,
            c = _preparedCorrection(row).command;
        final ids = Map<String, dynamic>.from(p['ids'] as Map);
        final plan = await _correctionPlan(txn, c, ids);
        if (jsonEncode(plan) != jsonEncode(p['plan']) ||
            jsonEncode(ids) != jsonEncode(p['ids'])) {
          throw const StockIntakeValidationException(
            'Cambió el inventario, el catálogo o el pago desde la revisión. Descarta la solicitud y revisa los cambios.',
          );
        }
        final now = DateTime.now().toUtc().toIso8601String();
        await _correctionSystemRows(txn, now);
        await txn.update(
          'purchase_correction_requests',
          {'status': 'executing'},
          where: 'command_id=?',
          whereArgs: [commandId],
        );
        final root = plan['documentId'] as String;
        await txn.insert('command_log', {
          'id': commandId,
          'command_type': 'purchase_correction',
          'payload_hash': DatabaseSchema.checksum(canonical),
          'actor_id': SqliteStockIntakeStore._operator,
          'response_json': jsonEncode({
            'canonicalPayload': canonical,
            'result': {
              'purchaseId': c.purchaseId,
              'revision': plan['revision'],
              'documentId': root,
            },
          }),
          'response_version': 1,
          'committed_at_utc': now,
          'authorization_policy_version': 'development-single-user-v1',
        });
        var sequence = 0;
        Future<void> document(String id, String type) async {
          await txn.insert('business_documents', {
            'id': id,
            'command_id': commandId,
            'command_sequence': sequence++,
            'profile_id': plan['profileId'],
            'actor_id': SqliteStockIntakeStore._operator,
            'type': type,
            'status': 'draft',
            'occurred_at_utc': c.occurredAtUtc.toIso8601String(),
            'business_date': SqliteStockIntakeStore._businessDate(
              c.occurredAtUtc,
            ),
            'recorded_at_utc': now,
            'original_document_id': id == root ? null : root,
            'reason': 'Corrección de compra',
            'source_kind': synthetic ? 'synthetic' : 'native',
            'date_quality': 'documented',
          });
        }

        Future<void> component(
          String doc,
          String kind,
          int amount,
          String? account,
        ) async {
          await txn.insert('purchase_correction_components', {
            'document_id': doc,
            'correction_id': root,
            'kind': kind,
            'account_id': account,
            'amount_minor': amount,
            'counterpart_account_id': amount == 0
                ? null
                : 'purchase:correction-expense',
          });
        }

        Future<void> post(String doc) async {
          final entry = InventoryIds.next();
          await txn.insert('journal_entries', {
            'id': entry,
            'document_id': doc,
            'status': 'draft',
            'cost_completeness': 'complete',
          });
          final lines = await txn.query(
            'purchase_correction_expected_journal',
            where: 'document_id=?',
            whereArgs: [doc],
          );
          for (var n = 0; n < lines.length; n++) {
            await txn.insert('journal_lines', {
              'id': InventoryIds.next(),
              'entry_id': entry,
              'sequence': n,
              'account_id': lines[n]['account_id'],
              'debit_minor': lines[n]['debit_minor'],
              'credit_minor': lines[n]['credit_minor'],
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
        }

        await document(root, 'purchase_correction');
        final after = plan['after'] as Map<String, Object?>;
        await txn.insert('purchase_corrections', {
          'document_id': root,
          'command_id': commandId,
          'purchase_id': c.purchaseId,
          'revision': plan['revision'],
          'before_json': jsonEncode(plan['before']),
          'after_json': jsonEncode(after),
          'category_name': after['categoryName'],
          'payment_label': after['paymentLabel'],
        });
        await component(root, 'metadata', 0, null);
        for (final raw in plan['suppliers'] as List) {
          await txn.insert(
            'counterparties',
            Map<String, Object?>.from(raw as Map),
          );
        }
        for (final raw in plan['catalog'] as List) {
          final change = Map<String, dynamic>.from(raw as Map),
              productId = change['id'] as String;
          if (change['new'] == true) {
            await txn.insert('catalog_items', {
              'id': productId,
              'name': change['name'],
              'sku': change['sku'],
              'category_id': change['categoryId'],
              'kind': 'product',
              'unit_code': 'unit',
              'quantity_scale': 0,
              'list_price_minor': change['price'],
              'is_active': 1,
            });
          } else {
            await txn.update(
              'catalog_items',
              {
                'list_price_minor': change['price'],
                if (change.containsKey('sku')) 'sku': change['sku'],
              },
              where: 'id=?',
              whereArgs: [productId],
            );
          }
          if (change['new'] != true && change['priceChanged'] != true) continue;
          final history = (await txn.query(
            'product_price_history',
            columns: ['id'],
            where: 'product_id=?',
            whereArgs: [productId],
            orderBy: 'id DESC',
            limit: 1,
          )).single;
          await txn.insert('purchase_correction_prices', {
            'correction_id': root,
            'product_id': productId,
            'history_id': history['id'],
          });
        }
        var stockSequence =
            (await txn.rawQuery(
                  'SELECT coalesce(max(stock_sequence),0) n FROM inventory_movements',
                )).single['n']
                as int;
        for (final raw in plan['lines'] as List) {
          final l = Map<String, dynamic>.from(raw as Map),
              doc = l['stockDocumentId'] as String?;
          if (doc != null) {
            await document(doc, 'purchase_correction_stock');
            await component(
              doc,
              'stock',
              (l['inCost'] as int) - (l['outCost'] as int),
              'system:inventory',
            );
          }
          await txn.insert('purchase_correction_lines', {
            'id': l['id'],
            'correction_id': root,
            'product_id': l['productId'],
            'stock_document_id': doc,
            'old_quantity': l['oldQuantity'],
            'new_quantity': l['newQuantity'],
            'consumed_quantity': l['consumed'],
            'outbound_quantity': l['outQuantity'],
            'outbound_cost_minor': l['outCost'],
            'inbound_quantity': l['inQuantity'],
            'inbound_cost_minor': l['inCost'],
            'new_layer_id': l['layerId'],
            'fifo_acquired_at_utc': l['fifoDate'],
            'fifo_sequence': l['fifoSequence'],
          });
          for (final a in l['allocations'] as List) {
            await txn.insert('purchase_correction_allocations', {
              'id': a['id'],
              'line_id': l['id'],
              'cost_layer_id': a['layerId'],
              'quantity': a['quantity'],
              'cost_minor': a['cost'],
            });
          }
          if ((l['inQuantity'] as int) > 0) {
            final next = BigInt.from(stockSequence) + BigInt.one;
            stockSequence = SqliteStockIntakeStore._nonnegative(
              next,
              'Secuencia de inventario',
            );
            await txn.insert('inventory_movements', {
              'id': l['movementId'],
              'document_id': doc,
              'sequence': 0,
              'stock_sequence': stockSequence,
              'product_id': l['productId'],
              'kind': 'purchase_correction',
              'quantity_delta': l['inQuantity'],
              'value_delta_minor': l['inCost'],
              'purchase_line_id': null,
              'stock_addition_id': null,
              'purchase_correction_line_id': l['id'],
            });
            await txn.insert('cost_layers', {
              'id': l['layerId'],
              'inbound_movement_id': l['movementId'],
              'product_id': l['productId'],
              'initial_quantity': l['inQuantity'],
              'total_cost_minor': l['inCost'],
              'cost_quality': 'documented',
              'fifo_sequence': stockSequence,
              'acquired_at_utc': c.occurredAtUtc.toIso8601String(),
            });
          }
          if (doc != null) await post(doc);
        }
        for (final raw in plan['funding'] as List) {
          final f = Map<String, dynamic>.from(raw as Map),
              doc = f['documentId'] as String;
          await document(doc, 'purchase_correction_funding');
          await component(
            doc,
            'funding',
            f['debitDelta'] as int,
            f['ledger'] as String,
          );
          await post(doc);
        }
        await post(root);
        await txn.update(
          'purchase_correction_requests',
          {'status': 'confirmed'},
          where: 'command_id=?',
          whereArgs: [commandId],
        );
      }, exclusive: true);
    } on StockIntakeValidationException catch (e) {
      await _database.database.transaction(
        (txn) => txn.update(
          'purchase_correction_requests',
          {'status': 'rejected', 'rejection_reason': e.message},
          where: "command_id=? AND status='prepared'",
          whereArgs: [commandId],
        ),
        exclusive: true,
      );
      rethrow;
    }
  }

  Future<void> _correctionSystemRows(DatabaseExecutor txn, String now) async {
    final actors = await txn.query(
      'actors',
      where: 'id=?',
      whereArgs: [SqliteStockIntakeStore._operator],
    );
    if (actors.isEmpty) {
      await txn.insert('actors', {
        'id': SqliteStockIntakeStore._operator,
        'display_name': 'Operador local',
        'kind': 'system',
        'is_active': 1,
        'created_at_utc': now,
      });
    } else if (actors.single['is_active'] != 1 ||
        actors.single['kind'] != 'system') {
      throw const StockIntakeValidationException(
        'El operador local no está disponible.',
      );
    }
    final expense = await txn.query(
      'ledger_accounts',
      where: 'id=?',
      whereArgs: ['purchase:correction-expense'],
    );
    if (expense.isEmpty) {
      await txn.insert('ledger_accounts', {
        'id': 'purchase:correction-expense',
        'code': 'PUR_CORR',
        'name': 'Correcciones de compras',
        'class': 'expense',
        'role': 'purchase_correction',
        'is_active': 1,
      });
    } else if (expense.single['class'] != 'expense' ||
        expense.single['role'] != 'purchase_correction' ||
        expense.single['is_active'] != 1) {
      throw const StockIntakeValidationException(
        'La cuenta interna de correcciones no está disponible.',
      );
    }
    final investment = await txn.query(
      'ledger_accounts',
      where: 'id=?',
      whereArgs: [InvestmentLedger.accountId],
    );
    if (investment.isEmpty) {
      await txn.insert('ledger_accounts', {
        'id': InvestmentLedger.accountId,
        'code': 'OWNER_PAYABLE',
        'name': 'Inversión por recuperar',
        'class': 'liability',
        'role': 'owner_payable',
        'is_active': 1,
      });
    } else if (investment.single['class'] != 'liability' ||
        investment.single['role'] != 'owner_payable' ||
        investment.single['is_active'] != 1) {
      throw const StockIntakeValidationException(
        'La cuenta de Inversión no está disponible.',
      );
    }
    final inventory = await txn.query(
      'ledger_accounts',
      where: 'id=?',
      whereArgs: ['system:inventory'],
    );
    if (inventory.length != 1 ||
        inventory.single['class'] != 'asset' ||
        inventory.single['role'] != 'inventory' ||
        inventory.single['is_active'] != 1) {
      throw const StockIntakeValidationException(
        'La cuenta de inventario no está disponible.',
      );
    }
  }

  Future<void> _discardCorrection(String id) => _database.database.transaction((
    txn,
  ) async {
    final rows = await txn.query(
      'purchase_correction_requests',
      where: 'command_id=?',
      whereArgs: [id],
    );
    if (rows.length != 1) {
      throw const StockIntakeValidationException(
        'No existe la corrección guardada.',
      );
    }
    if (rows.single['status'] == 'discarded') return;
    if (!['prepared', 'rejected'].contains(rows.single['status'])) {
      throw const StockIntakeValidationException(
        'La corrección ya fue confirmada; actualiza para recuperar su resultado.',
      );
    }
    await txn.update(
      'purchase_correction_requests',
      {'status': 'discarded'},
      where: 'command_id=?',
      whereArgs: [id],
    );
  }, exclusive: true);
}
