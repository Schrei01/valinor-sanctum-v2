import 'dart:convert';
import 'dart:math';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../core/domain/money.dart';
import '../../../core/infrastructure/database/app_database.dart';
import '../domain/discount_store.dart';
import '../domain/password_digest.dart';

class SqliteDiscountsStore implements DiscountsStore {
  SqliteDiscountsStore(this.database, {DateTime Function()? clock})
    : _clock = clock ?? (() => DateTime.now().toUtc());

  final AppDatabase database;
  final DateTime Function() _clock;
  int? _sessionRevision;
  int _sessionEpoch = 0;
  int _failedAttempts = 0;
  DateTime? _retryAfter;
  bool _authBusy = false;

  @override
  bool get isUnlocked => _sessionRevision != null;

  @override
  void lock() {
    _sessionRevision = null;
    _sessionEpoch++;
  }

  @override
  Future<bool> hasPassword() async => (await database.database.query(
    'admin_credentials',
    columns: ['id'],
    where: 'id=1',
  )).isNotEmpty;

  @override
  Future<void> createPassword(String password) async {
    _beginAuthentication();
    final epoch = _sessionEpoch;
    try {
      final digest = await PasswordDigest.create(password);
      await database.database.transaction((txn) async {
        _assertEpoch(epoch);
        if ((await txn.query(
          'admin_credentials',
          columns: ['id'],
        )).isNotEmpty) {
          throw const DiscountException(
            'La contraseña ya fue creada. Ingresa con ella.',
          );
        }
        _assertEpoch(epoch);
        await txn.insert('admin_credentials', _credential(digest, 1));
      }, exclusive: true);
      if (epoch == _sessionEpoch) _sessionRevision = 1;
    } finally {
      _authBusy = false;
    }
  }

  @override
  Future<bool> unlock(String password) async {
    _beginAuthentication();
    lock();
    final epoch = _sessionEpoch;
    try {
      final rows = await database.database.query(
        'admin_credentials',
        where: 'id=1',
      );
      if (rows.isEmpty) {
        throw const DiscountException(
          'Primero crea la contraseña de Administración.',
        );
      }
      final row = rows.single;
      final matches = await _digest(row).matches(password);
      if (epoch != _sessionEpoch) return false;
      if (!matches) {
        _recordFailure();
        return false;
      }
      final current = await database.database.query(
        'admin_credentials',
        where: 'id=1',
      );
      if (epoch != _sessionEpoch ||
          current.length != 1 ||
          current.single['revision'] != row['revision'] ||
          current.single['hash_hex'] != row['hash_hex']) {
        return false;
      }
      _sessionRevision = row['revision'] as int;
      _failedAttempts = 0;
      _retryAfter = null;
      return true;
    } finally {
      _authBusy = false;
    }
  }

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    _beginAuthentication();
    final epoch = _sessionEpoch;
    try {
      final row = await _requireUnlocked(database.database, epoch);
      if (!await _digest(row).matches(currentPassword)) {
        _assertEpoch(epoch);
        _recordFailure();
        throw const DiscountException('La contraseña actual no es correcta.');
      }
      final digest = await PasswordDigest.create(newPassword);
      final next = (row['revision'] as int) + 1;
      await database.database.transaction((txn) async {
        await _requireUnlocked(txn, epoch);
        _assertEpoch(epoch);
        final count = await txn.update(
          'admin_credentials',
          _credential(digest, next),
          where: 'id=1 AND revision=?',
          whereArgs: [row['revision']],
        );
        if (count != 1) {
          throw const DiscountException('Cambió el acceso. Vuelve a ingresar.');
        }
      }, exclusive: true);
      if (epoch == _sessionEpoch) _sessionRevision = next;
      _failedAttempts = 0;
      _retryAfter = null;
    } finally {
      _authBusy = false;
    }
  }

  void _beginAuthentication() {
    if (_authBusy) {
      throw const DiscountException(
        'Espera a que termine la comprobación de acceso.',
      );
    }
    final retry = _retryAfter;
    if (retry != null && _clock().isBefore(retry)) {
      final seconds = max(1, retry.difference(_clock()).inSeconds + 1);
      throw DiscountException(
        'Demasiados intentos. Vuelve a intentar en $seconds segundos.',
      );
    }
    _authBusy = true;
  }

  void _recordFailure() {
    _failedAttempts++;
    if (_failedAttempts >= 3) {
      _retryAfter = _clock().add(
        Duration(seconds: min(300, 30 * (_failedAttempts - 2))),
      );
    }
  }

  void _assertEpoch(int epoch) {
    if (epoch != _sessionEpoch) {
      throw const DiscountException(
        'La sesión de Administración está cerrada. Vuelve a ingresar.',
      );
    }
  }

  Future<Map<String, Object?>> _requireUnlocked(
    DatabaseExecutor txn,
    int epoch,
  ) async {
    _assertEpoch(epoch);
    if (!isUnlocked) {
      throw const DiscountException(
        'Ingresa a Administración para realizar esta acción.',
      );
    }
    final rows = await txn.query('admin_credentials', where: 'id=1');
    _assertEpoch(epoch);
    if (rows.length != 1 || rows.single['revision'] != _sessionRevision) {
      lock();
      throw const DiscountException(
        'Cambió la contraseña. Vuelve a ingresar a Administración.',
      );
    }
    return rows.single;
  }

  Map<String, Object?> _credential(PasswordDigest digest, int revision) => {
    'id': 1,
    'algorithm': digest.algorithm,
    'iterations': digest.iterations,
    'salt_hex': digest.saltHex,
    'hash_hex': digest.hashHex,
    'revision': revision,
    'changed_at_utc': _clock().toUtc().toIso8601String(),
  };

  PasswordDigest _digest(Map<String, Object?> row) => PasswordDigest(
    algorithm: row['algorithm'] as String,
    iterations: row['iterations'] as int,
    saltHex: row['salt_hex'] as String,
    hashHex: row['hash_hex'] as String,
  );

  static String normalizeCode(String code) {
    final normalized = code.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9][A-Z0-9_-]{2,39}$').hasMatch(normalized)) {
      throw const DiscountException(
        'El código debe tener de 3 a 40 letras, números, guiones o guiones bajos.',
      );
    }
    return normalized;
  }

  static const _codeQuery =
      '''SELECT c.*, (SELECT count(*) FROM sale_discount_redemptions r WHERE r.code_id=c.id) used_count FROM discount_codes c''';

  @override
  Future<List<DiscountCode>> loadCodes() async {
    final epoch = _sessionEpoch;
    return database.database.transaction((txn) async {
      await _requireUnlocked(txn, epoch);
      final rows = await txn.rawQuery(
        '$_codeQuery ORDER BY c.code COLLATE NOCASE,c.id',
      );
      _assertEpoch(epoch);
      return rows.map(_readCode).toList(growable: false);
    });
  }

  @override
  Future<List<DiscountCategory>> loadCategories() async {
    final epoch = _sessionEpoch;
    return database.database.transaction((txn) async {
      await _requireUnlocked(txn, epoch);
      final rows = await txn.query(
        'categories',
        where: 'is_active=1',
        orderBy: 'name COLLATE NOCASE,id',
      );
      _assertEpoch(epoch);
      return [
        for (final row in rows)
          DiscountCategory(row['id'] as String, row['name'] as String),
      ];
    });
  }

  @override
  Future<DiscountCode> findCode(String code) async {
    final normalized = normalizeCode(code);
    final rows = await database.database.rawQuery(
      '$_codeQuery WHERE c.code=?',
      [normalized],
    );
    if (rows.length != 1) {
      throw const DiscountException('No existe ese código de descuento.');
    }
    final rule = _readCode(rows.single);
    if (!rule.availableAt(_clock().toUtc())) {
      throw const DiscountException(
        'El código no está vigente, está desactivado o agotó sus usos.',
      );
    }
    return rule;
  }

  DiscountCode _readCode(Map<String, Object?> row) => DiscountCode(
    id: row['id'] as String,
    code: row['code'] as String,
    kind: DiscountKind.values.byName(row['kind'] as String),
    value: row['value'] as int,
    categoryIds: (jsonDecode(row['category_ids_json'] as String) as List)
        .cast<String>(),
    startsAtUtc: row['starts_at_utc'] == null
        ? null
        : DateTime.parse(row['starts_at_utc'] as String).toUtc(),
    endsAtUtc: row['ends_at_utc'] == null
        ? null
        : DateTime.parse(row['ends_at_utc'] as String).toUtc(),
    maxUses: row['max_uses'] as int?,
    isActive: row['is_active'] == 1,
    revision: row['revision'] as int,
    usedCount: row['used_count'] as int,
  );

  @override
  Future<void> createCode(DiscountCode code) async {
    final epoch = _sessionEpoch;
    final normalized = normalizeCode(code.code);
    if (code.id.trim().isEmpty ||
        code.id.length > 160 ||
        RegExp(r'[\x00-\x1f]').hasMatch(code.id) ||
        code.value <= 0 ||
        BigInt.from(code.value) > Money.maxMinorUnits ||
        (code.kind == DiscountKind.percentage && code.value > 100) ||
        code.categoryIds.isEmpty ||
        code.categoryIds.toSet().length != code.categoryIds.length ||
        (code.maxUses != null && code.maxUses! <= 0) ||
        code.revision != 1 ||
        code.usedCount != 0 ||
        (code.startsAtUtc != null && !code.startsAtUtc!.isUtc) ||
        (code.endsAtUtc != null && !code.endsAtUtc!.isUtc) ||
        (code.startsAtUtc != null &&
            code.endsAtUtc != null &&
            !code.endsAtUtc!.isAfter(code.startsAtUtc!))) {
      throw const DiscountException(
        'Revisa el valor, las categorías, la vigencia y los usos del descuento.',
      );
    }
    await database.database.transaction((txn) async {
      await _requireUnlocked(txn, epoch);
      final duplicate = await txn.query(
        'discount_codes',
        columns: ['id'],
        where: 'code=? OR id=?',
        whereArgs: [normalized, code.id],
      );
      if (duplicate.isNotEmpty) {
        throw const DiscountException('Ya existe un descuento con ese código.');
      }
      final categories = await txn.query(
        'categories',
        columns: ['id'],
        where: 'is_active=1',
      );
      final allowed = categories.map((c) => c['id']).toSet();
      if (code.categoryIds.any((id) => !allowed.contains(id))) {
        throw const DiscountException('Selecciona categorías disponibles.');
      }
      _assertEpoch(epoch);
      await txn.insert('discount_codes', {
        'id': code.id,
        'code': normalized,
        'kind': code.kind.name,
        'value': code.value,
        'category_ids_json': jsonEncode(code.categoryIds),
        'starts_at_utc': code.startsAtUtc?.toIso8601String(),
        'ends_at_utc': code.endsAtUtc?.toIso8601String(),
        'max_uses': code.maxUses,
        'is_active': code.isActive ? 1 : 0,
        'revision': 1,
      });
    }, exclusive: true);
  }

  @override
  Future<void> setActive(String id, int expectedRevision, bool active) async {
    final epoch = _sessionEpoch;
    await database.database.transaction((txn) async {
      await _requireUnlocked(txn, epoch);
      _assertEpoch(epoch);
      final count = await txn.update(
        'discount_codes',
        {'is_active': active ? 1 : 0, 'revision': expectedRevision + 1},
        where: 'id=? AND revision=?',
        whereArgs: [id, expectedRevision],
      );
      if (count != 1) {
        throw const DiscountException(
          'El descuento cambió. Actualiza la lista y vuelve a intentarlo.',
        );
      }
    }, exclusive: true);
  }
}
