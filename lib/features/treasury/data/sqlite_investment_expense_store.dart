import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../../core/domain/money.dart';
import '../../../core/infrastructure/database/app_database.dart';
import '../../../core/infrastructure/database/investment_ledger.dart';
import '../../../core/infrastructure/database/schema.dart';
import '../domain/treasury_operation_store.dart';

/// Owner-paid expenses increase financing without touching cash or inventory.
class SqliteInvestmentExpenseStore {
  SqliteInvestmentExpenseStore(this.app, {this.synthetic = false});
  final AppDatabase app;
  final bool synthetic;

  static PreparedTreasuryOperation prepared(Map<String, Object?> row) {
    final payload =
        jsonDecode(row['canonical_payload'] as String) as Map<String, dynamic>;
    return PreparedTreasuryOperation(
      command: TreasuryOperationCommand(
        commandId: row['command_id'] as String,
        kind: TreasuryOperationKind.expense,
        sourceAccountId: payload['sourceAccountId'] as String,
        amountMinor: payload['amountMinor'] as int,
        reason: payload['reason'] as String,
        note: payload['note'] as String?,
        occurredAtUtc: DateTime.parse(row['occurred_at_utc'] as String),
      ),
      status: row['status'] as String,
      preparedAtUtc: DateTime.parse(row['prepared_at_utc'] as String),
      rejectionReason: row['rejection_reason'] as String?,
      sourceAccountName: payload['sourceAccountName'] as String,
    );
  }

  static Map<String, Object?> _input(TreasuryOperationCommand c) {
    if (c.kind != TreasuryOperationKind.expense ||
        c.destinationAccountId != null ||
        !RegExp(r'^[A-Za-z0-9:_-]{1,128}$').hasMatch(c.commandId) ||
        c.amountMinor <= 0 ||
        BigInt.from(c.amountMinor) > Money.maxMinorUnits ||
        !c.occurredAtUtc.isUtc ||
        c.occurredAtUtc.year < 1 ||
        c.occurredAtUtc.year > 9998 ||
        (c.note?.length ?? 0) > 500 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(c.note ?? '') ||
        c.sourceAccountId != InvestmentLedger.optionId ||
        !TreasuryExpenseReasons.supported.contains(c.reason)) {
      throw const TreasuryValidationException('Revisa los datos del gasto.');
    }
    return {
      'sourceAccountId': c.sourceAccountId,
      'reason': c.reason,
      'amountMinor': c.amountMinor,
      'note': c.note,
      'occurredAtUtc': c.occurredAtUtc.toIso8601String(),
    };
  }

  static Future<Map<String, Object?>> _source(
    DatabaseExecutor txn,
    String id,
  ) async {
    final rows = await txn.query(
      'ledger_accounts',
      where: 'id=? OR code=?',
      whereArgs: [InvestmentLedger.accountId, 'INVESTMENT:OWNER'],
    );
    final expense = await txn.query(
      'ledger_accounts',
      where: 'id=? OR code=?',
      whereArgs: ['treasury:operating-expenses', 'TREASURY:EXPENSE'],
    );
    if (id != InvestmentLedger.optionId ||
        rows.length != 1 ||
        rows.single['id'] != InvestmentLedger.accountId ||
        rows.single['code'] != 'INVESTMENT:OWNER' ||
        rows.single['class'] != 'liability' ||
        rows.single['role'] != 'owner_payable' ||
        rows.single['is_active'] != 1 ||
        expense.length != 1 ||
        expense.single['id'] != 'treasury:operating-expenses' ||
        expense.single['code'] != 'TREASURY:EXPENSE' ||
        expense.single['class'] != 'expense' ||
        expense.single['role'] != 'operating_expense' ||
        expense.single['is_active'] != 1) {
      throw const TreasuryValidationException(
        'Las cuentas de inversión y gastos deben estar disponibles.',
      );
    }
    return {
      'id': InvestmentLedger.optionId,
      'ledger_account_id': InvestmentLedger.accountId,
      'name': 'Inversión',
    };
  }

  static Future<void> _funds(
    DatabaseExecutor txn,
    Map<String, Object?> source,
    TreasuryOperationCommand command,
  ) async {
    try {
      await InvestmentLedger.checkPurchase(
        txn,
        command.amountMinor,
        command.occurredAtUtc,
      );
    } on InvestmentValidationException catch (e) {
      throw TreasuryValidationException(e.message);
    }
  }

  Future<PreparedTreasuryOperation> prepare(
    TreasuryOperationCommand command,
  ) async {
    final input = _input(command);
    return app.database.transaction((txn) async {
      final rows = await txn.query(
        'investment_expense_requests',
        where: 'command_id=?',
        whereArgs: [command.commandId],
      );
      if (rows.isNotEmpty) {
        final old = prepared(rows.single);
        if (jsonEncode(_input(old.command)) != jsonEncode(input)) {
          throw const TreasuryValidationException(
            'El identificador ya corresponde a otro gasto.',
          );
        }
        if (old.status == 'discarded') {
          throw const TreasuryValidationException('El gasto fue descartado.');
        }
        return old;
      }
      for (final table in [
        'command_log',
        'treasury_operation_requests',
        'supplier_payment_requests',
        'collection_requests',
        'sale_confirmations',
        'debtor_requests',
        'event_requests',
        'investment_refund_requests',
        'purchase_correction_requests',
      ]) {
        if ((await txn.query(
          table,
          columns: [table == 'command_log' ? 'id' : 'command_id'],
          where: '${table == 'command_log' ? 'id' : 'command_id'}=?',
          whereArgs: [command.commandId],
        )).isNotEmpty) {
          throw const TreasuryValidationException(
            'El identificador ya corresponde a otra operación.',
          );
        }
      }
      if ((await txn.rawQuery(
            'SELECT command_id FROM quick_sale_requests WHERE ? IN(command_id,sale_command_id,collection_command_id)',
            [command.commandId],
          )).isNotEmpty ||
          (await txn.rawQuery(
            'SELECT command_id FROM paid_purchase_requests WHERE ? IN(command_id,purchase_command_id,payment_command_id)',
            [command.commandId],
          )).isNotEmpty) {
        throw const TreasuryValidationException(
          'El identificador está reservado.',
        );
      }
      final source = await _source(txn, command.sourceAccountId);
      await _funds(txn, source, command);
      final profile = (await txn.query('app_profile', where: 'id=1')).single;
      final row = <String, Object?>{
        'command_id': command.commandId,
        'canonical_payload': jsonEncode({
          'version': 1,
          'profileId': profile['profile_id'],
          'currency': profile['currency_code'],
          'scale': profile['money_scale'],
          ...input,
          'sourceLedgerAccountId': source['ledger_account_id'],
          'sourceAccountName': source['name'],
        }),
        'occurred_at_utc': command.occurredAtUtc.toIso8601String(),
        'prepared_at_utc': DateTime.now().toUtc().toIso8601String(),
        'status': 'prepared',
      };
      await txn.insert('investment_expense_requests', row);
      return prepared(row);
    }, exclusive: true);
  }

  Future<TreasuryOperationResult> confirm(String id) async {
    try {
      return await app.database.transaction((txn) async {
        final rows = await txn.query(
          'investment_expense_requests',
          where: 'command_id=?',
          whereArgs: [id],
        );
        if (rows.length != 1) {
          throw const TreasuryValidationException(
            'El gasto preparado no existe.',
          );
        }
        final row = rows.single;
        final canonical = row['canonical_payload'] as String;
        final logs = await txn.query(
          'command_log',
          where: 'id=?',
          whereArgs: [id],
        );
        if (logs.isNotEmpty) {
          final log = logs.single;
          final response =
              jsonDecode(log['response_json'] as String)
                  as Map<String, dynamic>;
          if (log['command_type'] != 'investment_expense' ||
              log['payload_hash'] != DatabaseSchema.checksum(canonical) ||
              response['canonicalPayload'] != canonical) {
            throw const TreasuryValidationException(
              'El identificador corresponde a otra operación.',
            );
          }
          return TreasuryOperationResult(
            commandId: id,
            documentId:
                (response['result'] as Map<String, dynamic>)['documentId']
                    as String,
            kind: TreasuryOperationKind.expense,
            amountMinor: prepared(row).command.amountMinor,
          );
        }
        if (row['status'] != 'prepared') {
          throw const TreasuryValidationException(
            'El gasto ya no está pendiente.',
          );
        }
        final command = prepared(row).command;
        _input(command);
        final payload = jsonDecode(canonical) as Map<String, dynamic>;
        final profile = (await txn.query('app_profile', where: 'id=1')).single;
        if (payload['version'] != 1 ||
            payload['profileId'] != profile['profile_id'] ||
            payload['currency'] != profile['currency_code'] ||
            payload['scale'] != profile['money_scale'] ||
            payload['occurredAtUtc'] != row['occurred_at_utc']) {
          throw const TreasuryValidationException(
            'La configuración monetaria cambió.',
          );
        }
        final source = await _source(txn, command.sourceAccountId);
        if (source['ledger_account_id'] != payload['sourceLedgerAccountId']) {
          throw const TreasuryValidationException(
            'La identidad de la cuenta cambió.',
          );
        }
        await _funds(txn, source, command);
        await txn.update(
          'investment_expense_requests',
          {'status': 'executing'},
          where: 'command_id=?',
          whereArgs: [id],
        );
        final doc = await _post(txn, command, canonical);
        await txn.update(
          'investment_expense_requests',
          {'status': 'confirmed'},
          where: 'command_id=?',
          whereArgs: [id],
        );
        return TreasuryOperationResult(
          commandId: id,
          documentId: doc,
          kind: TreasuryOperationKind.expense,
          amountMinor: command.amountMinor,
        );
      }, exclusive: true);
    } on TreasuryValidationException catch (error) {
      await app.database.transaction((txn) async {
        if ((await txn.query(
          'command_log',
          where: 'id=?',
          whereArgs: [id],
        )).isEmpty) {
          await txn.update(
            'investment_expense_requests',
            {'status': 'rejected', 'rejection_reason': error.message},
            where: "command_id=? AND status='prepared'",
            whereArgs: [id],
          );
        }
      }, exclusive: true);
      rethrow;
    }
  }

  Future<void> discard(String id) => app.database.transaction((txn) async {
    final rows = await txn.query(
      'investment_expense_requests',
      where: 'command_id=?',
      whereArgs: [id],
    );
    if (rows.length != 1) {
      throw const TreasuryValidationException('El gasto no existe.');
    }
    if (rows.single['status'] == 'discarded') return;
    if (rows.single['status'] != 'rejected' ||
        (await txn.query(
          'command_log',
          where: 'id=?',
          whereArgs: [id],
        )).isNotEmpty) {
      throw const TreasuryValidationException(
        'Solo se puede corregir un gasto rechazado.',
      );
    }
    await txn.update(
      'investment_expense_requests',
      {'status': 'discarded'},
      where: 'command_id=?',
      whereArgs: [id],
    );
  }, exclusive: true);
  Future<String> _post(
    DatabaseExecutor txn,
    TreasuryOperationCommand command,
    String canonical,
  ) async {
    final profile = (await txn.query('app_profile', where: 'id=1')).single;
    final now = DateTime.now().toUtc().toIso8601String();
    if (profile['business_timezone'] != 'America/Bogota') {
      throw const TreasuryValidationException(
        'El gasto requiere horario de Bogotá.',
      );
    }
    final actors = await txn.query(
      'actors',
      where: 'id=?',
      whereArgs: [InvestmentLedger.operatorId],
    );
    if (actors.isEmpty) {
      await txn.insert('actors', {
        'id': InvestmentLedger.operatorId,
        'display_name': 'Operador local',
        'kind': 'system',
        'is_active': 1,
        'created_at_utc': now,
      });
    } else if (actors.single['is_active'] != 1) {
      throw const TreasuryValidationException(
        'El operador no está disponible.',
      );
    }
    final document = '${command.commandId}:document',
        entry = '${command.commandId}:journal';
    await txn.insert('command_log', {
      'id': command.commandId,
      'command_type': 'investment_expense',
      'payload_hash': DatabaseSchema.checksum(canonical),
      'actor_id': InvestmentLedger.operatorId,
      'response_json': jsonEncode({
        'canonicalPayload': canonical,
        'result': {'documentId': document, 'amountMinor': command.amountMinor},
      }),
      'response_version': 1,
      'committed_at_utc': now,
      'authorization_policy_version': 'development-single-user-v1',
    });
    final local = command.occurredAtUtc.subtract(const Duration(hours: 5));
    final date =
        '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
    await txn.insert('business_documents', {
      'id': document,
      'command_id': command.commandId,
      'command_sequence': 0,
      'profile_id': profile['profile_id'],
      'actor_id': InvestmentLedger.operatorId,
      'type': 'investment_expense',
      'status': 'draft',
      'occurred_at_utc': command.occurredAtUtc.toIso8601String(),
      'business_date': date,
      'recorded_at_utc': now,
      'reason': command.reason,
      'source_kind': synthetic ? 'synthetic' : 'native',
      'date_quality': 'documented',
    });
    await txn.insert('investment_expenses', {
      'document_id': document,
      'request_id': command.commandId,
      'amount_minor': command.amountMinor,
      'reason': command.reason,
      'note': command.note,
    });
    await txn.insert('journal_entries', {
      'id': entry,
      'document_id': document,
      'status': 'draft',
      'cost_completeness': 'not_applicable',
    });
    for (final line in [
      ('treasury:operating-expenses', command.amountMinor, 0),
      (InvestmentLedger.accountId, 0, command.amountMinor),
    ].indexed) {
      await txn.insert('journal_lines', {
        'id': '$entry:${line.$1}',
        'entry_id': entry,
        'sequence': line.$1,
        'account_id': line.$2.$1,
        'debit_minor': line.$2.$2,
        'credit_minor': line.$2.$3,
      });
    }
    await txn.update(
      'business_documents',
      {'status': 'posted'},
      where: 'id=?',
      whereArgs: [document],
    );
    await txn.update(
      'journal_entries',
      {'status': 'posted', 'posted_at_utc': now},
      where: 'id=?',
      whereArgs: [entry],
    );
    return document;
  }
}
