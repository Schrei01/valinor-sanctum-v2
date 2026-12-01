part of 'stock_intake_controller.dart';

extension PurchaseCorrectionController on StockIntakeController {
  bool get canEditPurchases => store is PurchaseCorrectionStore;
  List<PreparedPurchaseCorrection> get pendingCorrections => [
    ?_localCorrection,
    ...?snapshot?.pendingCorrections.where(
      (p) =>
          p.command.commandId != _localCorrection?.command.commandId &&
          !_resolved.contains(p.command.commandId),
    ),
  ];

  Future<PurchaseEditState?> loadPurchaseForEdit(String id) async {
    if (formLocked || !canEditPurchases || _disposed) return null;
    confirming = true;
    operationError = null;
    _emit();
    try {
      return await (store as PurchaseCorrectionStore).loadPurchaseForEdit(id);
    } on StockIntakeValidationException catch (e) {
      operationError = e.message;
      return null;
    } catch (_) {
      operationError =
          'No se pudo cargar la compra. Actualiza e inténtalo otra vez.';
      return null;
    } finally {
      confirming = false;
      _emit();
    }
  }

  Future<bool> correctPurchase(PurchaseCorrectionCommand command) async {
    if (formLocked ||
        !canEditPurchases ||
        snapshot == null ||
        loadError != null ||
        _disposed) {
      return false;
    }
    try {
      command.updated.validate();
    } catch (e) {
      operationError = e is StockIntakeValidationException
          ? e.message
          : e is ArgumentError
          ? e.message.toString()
          : 'Revisa los datos de la compra.';
      _emit();
      return false;
    }
    _correctionPreparation = command;
    _localCorrection = PreparedPurchaseCorrection(
      command: command,
      status: 'prepared',
      preparedAtUtc: DateTime.now().toUtc(),
    );
    return _dispatchCorrection(_localCorrection!);
  }

  Future<bool> retryCorrection(String id) async {
    if (busy || _disposed) return false;
    final pending = pendingCorrections
        .where((p) => p.command.commandId == id)
        .firstOrNull;
    return pending == null || pending.status == 'rejected'
        ? false
        : _dispatchCorrection(pending);
  }

  Future<bool> _dispatchCorrection(PreparedPurchaseCorrection pending) async {
    confirming = true;
    operationError = null;
    operationNotice = null;
    _emit();
    try {
      final corrections = store as PurchaseCorrectionStore;
      if (_correctionPreparation != null) {
        _localCorrection = await corrections.preparePurchaseCorrection(
          _correctionPreparation!,
        );
        _correctionPreparation = null;
      }
      await corrections.confirmPurchaseCorrection(pending.command.commandId);
      _markCorrectionConfirmed(pending.command.commandId);
      await _reload();
      operationNotice = 'Compra corregida. Existencias y pago ajustados.';
      return true;
    } on StockIntakeValidationException catch (e) {
      if (_correctionPreparation != null) {
        _correctionPreparation = null;
        _localCorrection = null;
      } else {
        _localCorrection = PreparedPurchaseCorrection(
          command: pending.command,
          status: 'rejected',
          preparedAtUtc: pending.preparedAtUtc,
          rejectionReason: e.message,
        );
      }
      operationError = e.message;
      await _reload();
      return false;
    } catch (_) {
      operationError =
          'No pudimos confirmar la corrección. Conservamos los cambios; reintenta la misma solicitud.';
      return false;
    } finally {
      confirming = false;
      _emit();
    }
  }

  Future<bool> discardCorrection(String id) async {
    if (busy ||
        _disposed ||
        !pendingCorrections.any(
          (p) => p.command.commandId == id && p.status == 'rejected',
        )) {
      return false;
    }
    confirming = true;
    _emit();
    try {
      await (store as PurchaseCorrectionStore).discardPurchaseCorrection(id);
      _resolved.add(id);
      _localCorrection = null;
      _correctionPreparation = null;
      operationError = null;
      operationNotice = 'Puedes revisar los cambios y volver a guardarlos.';
      await _reload();
      return true;
    } catch (_) {
      operationError = 'No se pudo habilitar la revisión. Inténtalo otra vez.';
      return false;
    } finally {
      confirming = false;
      _emit();
    }
  }

  void _markCorrectionConfirmed(String id) {
    if (_resolved.add(id)) confirmedVersion++;
    _localCorrection = null;
    _correctionPreparation = null;
  }
}
