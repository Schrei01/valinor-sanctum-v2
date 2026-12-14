import 'package:flutter/material.dart';

import '../../../core/domain/money.dart';
import '../../../core/presentation/grouped_number_formatter.dart';
import '../../inventory/domain/inventory_store.dart';
import '../../inventory/presentation/inventory_widgets.dart';
import '../../workspace/domain/business_profile.dart';
import '../domain/discount_store.dart';
import '../domain/password_digest.dart';
import '../../reports/domain/monthly_balance.dart';
import '../../reports/presentation/balance_panel.dart';

/// The end date includes the whole selected business day in America/Bogota.
DateTime discountDayBoundaryUtc(DateTime day, {bool exclusiveEnd = false}) =>
    DateTime.utc(day.year, day.month, day.day + (exclusiveEnd ? 1 : 0), 5);

class AdministrationPage extends StatefulWidget {
  const AdministrationPage({
    super.key,
    required this.store,
    required this.profile,
    required this.active,
    this.balanceStore,
  });
  final BalanceStore? balanceStore;
  final DiscountsStore store;
  final BusinessProfile profile;
  final bool active;

  @override
  State<AdministrationPage> createState() => _AdministrationPageState();
}

class _AdministrationPageState extends State<AdministrationPage>
    with WidgetsBindingObserver {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _nextConfirmation = TextEditingController();
  final _code = TextEditingController();
  final _value = TextEditingController();
  final _maxUses = TextEditingController();
  final _authForm = GlobalKey<FormState>();
  final _codeForm = GlobalKey<FormState>();
  List<DiscountCode> _codes = [];
  List<DiscountCategory> _categories = [];
  final _selected = <String>{};
  DiscountKind _kind = DiscountKind.percentage;
  DateTime? _starts, _ends;
  bool? _configured;
  bool _busy = false;
  bool _changingPassword = false;
  bool _balance = false;
  String? _error, _notice;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.active) widget.store.lock();
    _initialize();
  }

  @override
  void didUpdateWidget(covariant AdministrationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.lock();
      _lock();
      _configured = null;
      _initialize();
    } else if (oldWidget.active && !widget.active) {
      _lock();
    } else if (!oldWidget.active && widget.active) {
      _initialize();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _lock();
      if (mounted) setState(() {});
    } else if (widget.active) {
      _initialize();
    }
  }

  void _lock() {
    _generation++;
    widget.store.lock();
    _busy = false;
    _codes = [];
    _categories = [];
    _selected.clear();
    _changingPassword = false;
    _balance = false;
    _error = null;
    _notice = null;
    for (final field in [
      _password,
      _confirmation,
      _current,
      _next,
      _nextConfirmation,
      _code,
      _value,
      _maxUses,
    ]) {
      field.clear();
    }
    _starts = null;
    _ends = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    widget.store.lock();
    for (final field in [
      _password,
      _confirmation,
      _current,
      _next,
      _nextConfirmation,
      _code,
      _value,
      _maxUses,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  bool _currentGeneration(int generation) =>
      mounted && widget.active && generation == _generation;

  Future<void> _initialize() async {
    final generation = _generation;
    try {
      final configured = await widget.store.hasPassword();
      if (!mounted || generation != _generation) return;
      setState(() => _configured = configured);
      if (widget.active && widget.store.isUnlocked) await _reload(generation);
    } catch (e) {
      if (mounted && generation == _generation) setState(() => _error = '$e');
    }
  }

  Future<void> _reload(int generation) async {
    final categories = await widget.store.loadCategories();
    final codes = await widget.store.loadCodes();
    if (_currentGeneration(generation) && widget.store.isUnlocked) {
      setState(() {
        _categories = categories;
        _codes = codes;
      });
    }
  }

  Future<void> _authenticate() async {
    if (_busy ||
        !widget.active ||
        _configured == null ||
        !_authForm.currentState!.validate()) {
      return;
    }
    final generation = _generation;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      if (_configured!) {
        if (!await widget.store.unlock(_password.text)) {
          if (_currentGeneration(generation)) {
            throw const DiscountException('La contraseña no es correcta.');
          }
          return;
        }
      } else {
        await widget.store.createPassword(_password.text);
      }
      if (!_currentGeneration(generation)) return;
      setState(() => _configured = true);
      _password.clear();
      _confirmation.clear();
      await _reload(generation);
    } catch (e) {
      if (_currentGeneration(generation)) setState(() => _error = '$e');
    } finally {
      if (_currentGeneration(generation)) setState(() => _busy = false);
    }
  }

  String? _newPasswordError(String? value) {
    try {
      PasswordDigest.validatePassword(value ?? '');
      return null;
    } on DiscountException catch (e) {
      return e.message;
    }
  }

  Future<void> _changePassword() async {
    if (_busy || !widget.active) return;
    if (_next.text != _nextConfirmation.text) {
      setState(() => _error = 'Las contraseñas nuevas no coinciden.');
      return;
    }
    final validation = _newPasswordError(_next.text);
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    final generation = _generation;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.store.changePassword(_current.text, _next.text);
      if (_currentGeneration(generation)) {
        _current.clear();
        _next.clear();
        _nextConfirmation.clear();
        setState(() {
          _changingPassword = false;
          _notice = 'Contraseña actualizada.';
        });
      }
    } catch (e) {
      if (_currentGeneration(generation)) setState(() => _error = '$e');
    } finally {
      if (_currentGeneration(generation)) setState(() => _busy = false);
    }
  }

  Future<void> _chooseDate(bool start) async {
    final generation = _generation;
    final selected = await showDatePicker(
      context: context,
      initialDate: (start ? _starts : _ends) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2200, 12, 31),
    );
    if (_currentGeneration(generation) &&
        widget.store.isUnlocked &&
        selected != null) {
      setState(() {
        if (start) {
          _starts = selected;
        } else {
          _ends = selected;
        }
      });
    }
  }

  Future<void> _createCode() async {
    if (_busy || !widget.active || !_codeForm.currentState!.validate()) return;
    if (_selected.isEmpty) {
      setState(() => _error = 'Selecciona al menos una categoría.');
      return;
    }
    final generation = _generation;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final value = _kind == DiscountKind.percentage
          ? int.parse(_value.text.replaceAll('.', ''))
          : Money.parseEsCo(
              _value.text,
              currency: widget.profile.currencyCode,
              scale: widget.profile.moneyScale,
            ).minorUnits;
      final starts = _starts == null ? null : discountDayBoundaryUtc(_starts!);
      final ends = _ends == null
          ? null
          : discountDayBoundaryUtc(_ends!, exclusiveEnd: true);
      if (starts != null && ends != null && !ends.isAfter(starts)) {
        throw const DiscountException(
          'La fecha final debe ser igual o posterior a la inicial.',
        );
      }
      await widget.store.createCode(
        DiscountCode(
          id: InventoryIds.next(),
          code: _code.text,
          kind: _kind,
          value: value,
          categoryIds: _selected.toList()..sort(),
          startsAtUtc: starts,
          endsAtUtc: ends,
          maxUses: _maxUses.text.trim().isEmpty
              ? null
              : int.parse(_maxUses.text.replaceAll('.', '')),
        ),
      );
      if (!_currentGeneration(generation)) return;
      _code.clear();
      _value.clear();
      _maxUses.clear();
      _selected.clear();
      _starts = null;
      _ends = null;
      await _reload(generation);
      if (_currentGeneration(generation)) {
        setState(
          () => _notice =
              'Código de descuento creado. Ya puede usarse en Ventas.',
        );
      }
    } catch (e) {
      if (_currentGeneration(generation)) setState(() => _error = '$e');
    } finally {
      if (_currentGeneration(generation)) setState(() => _busy = false);
    }
  }

  Future<void> _setActive(DiscountCode code) async {
    final generation = _generation;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.store.setActive(code.id, code.revision, !code.isActive);
      await _reload(generation);
      if (_currentGeneration(generation)) {
        setState(
          () => _notice = code.isActive
              ? 'Código desactivado.'
              : 'Código activado.',
        );
      }
    } catch (e) {
      if (_currentGeneration(generation)) setState(() => _error = '$e');
    } finally {
      if (_currentGeneration(generation)) setState(() => _busy = false);
    }
  }

  String _day(DateTime? date) => date == null
      ? 'Sin fecha'
      : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  String _storedDay(DateTime? utc, {bool end = false}) => utc == null
      ? 'Sin límite'
      : _day(utc.subtract(Duration(hours: 5, microseconds: end ? 1 : 0)));

  Widget _passwordField(
    TextEditingController controller,
    String label,
    Key key, {
    String? Function(String?)? validator,
    VoidCallback? submit,
  }) => TextFormField(
    key: key,
    controller: controller,
    obscureText: true,
    autocorrect: false,
    enableSuggestions: false,
    enabled: !_busy,
    maxLength: 256,
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: validator,
    onFieldSubmitted: submit == null ? null : (_) => submit(),
  );

  @override
  Widget build(BuildContext context) {
    final unlocked = widget.active && widget.store.isUnlocked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Administración',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            if (unlocked)
              OutlinedButton.icon(
                key: const Key('admin-lock'),
                onPressed: () => setState(_lock),
                icon: const Icon(Icons.lock_outline),
                label: const Text('Bloquear'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_error != null) InventoryNotice(text: _error!),
        if (_notice != null)
          InventoryNotice(
            text: _notice!,
            kind: InventoryNoticeKind.information,
          ),
        if (unlocked && widget.balanceStore != null) ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final showBalance in [false, true])
                ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(
                    showBalance ? Icons.insights : Icons.sell_outlined,
                    size: 18,
                  ),
                  label: Text(
                    showBalance ? 'Balance financiero' : 'Códigos de descuento',
                  ),
                  selected: _balance == showBalance,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() {
                          _balance = showBalance;
                          _notice = null;
                          _error = null;
                          _changingPassword = false;
                          _current.clear();
                          _next.clear();
                          _nextConfirmation.clear();
                        }),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (_configured == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(),
          )
        else if (!unlocked) ...[
          Text(
            _configured!
                ? 'Ingresa la contraseña de Administración.'
                : 'Crea la contraseña de Administración. Se solicitará al volver a entrar.',
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Form(
              key: _authForm,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _passwordField(
                    _password,
                    _configured! ? 'Contraseña' : 'Nueva contraseña',
                    const Key('admin-password'),
                    validator: _configured!
                        ? (v) => (v ?? '').isEmpty
                              ? 'Escribe la contraseña.'
                              : null
                        : _newPasswordError,
                    submit: () {
                      if (_configured!) _authenticate();
                    },
                  ),
                  if (!_configured!) ...[
                    const SizedBox(height: 12),
                    _passwordField(
                      _confirmation,
                      'Confirmar contraseña',
                      const Key('admin-password-confirmation'),
                      validator: (v) => v != _password.text
                          ? 'Las contraseñas no coinciden.'
                          : null,
                      submit: _authenticate,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Usa al menos 12 caracteres. Esta contraseña protege el acceso a este panel dentro de la app.',
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('admin-unlock'),
                    onPressed: _busy || !widget.active ? null : _authenticate,
                    child: Text(
                      _busy
                          ? 'Comprobando…'
                          : _configured!
                          ? 'Ingresar'
                          : 'Crear contraseña',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else if (_balance && widget.balanceStore != null)
          BalancePanel(store: widget.balanceStore!, profile: widget.profile)
        else ...[
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final g = _generation;
                        setState(() {
                          _busy = true;
                          _error = null;
                        });
                        try {
                          await _reload(g);
                        } catch (e) {
                          if (_currentGeneration(g)) {
                            setState(() => _error = '$e');
                          }
                        } finally {
                          if (_currentGeneration(g)) {
                            setState(() => _busy = false);
                          }
                        }
                      },
                icon: const Icon(Icons.refresh),
                label: const Text('Actualizar'),
              ),
              TextButton(
                key: const Key('admin-change-password'),
                onPressed: _busy
                    ? null
                    : () => setState(
                        () => _changingPassword = !_changingPassword,
                      ),
                child: const Text('Cambiar contraseña'),
              ),
            ],
          ),
          if (_changingPassword)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  children: [
                    _passwordField(
                      _current,
                      'Contraseña actual',
                      const Key('admin-current-password'),
                    ),
                    const SizedBox(height: 12),
                    _passwordField(
                      _next,
                      'Nueva contraseña',
                      const Key('admin-new-password'),
                    ),
                    const SizedBox(height: 12),
                    _passwordField(
                      _nextConfirmation,
                      'Confirmar nueva contraseña',
                      const Key('admin-new-password-confirmation'),
                      submit: _changePassword,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('admin-save-password'),
                      onPressed: _busy ? null : _changePassword,
                      child: const Text('Guardar contraseña'),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _codeForm,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Crear código de descuento',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        SizedBox(
                          width: 260,
                          child: TextFormField(
                            key: const Key('admin-code'),
                            controller: _code,
                            enabled: !_busy,
                            maxLength: 40,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Código',
                              hintText: 'Ejemplo: VALINOR10',
                              counterText: '',
                            ),
                            validator: (v) =>
                                RegExp(
                                  r'^[A-Za-z0-9][A-Za-z0-9_-]{2,39}$',
                                ).hasMatch(v?.trim() ?? '')
                                ? null
                                : 'Usa de 3 a 40 letras, números o guiones.',
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: DropdownButtonFormField<DiscountKind>(
                            key: const Key('admin-kind'),
                            initialValue: _kind,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Tipo de descuento',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: DiscountKind.percentage,
                                child: Text('Porcentaje'),
                              ),
                              DropdownMenuItem(
                                value: DiscountKind.fixed,
                                child: Text('Valor fijo'),
                              ),
                            ],
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                    _kind = v!;
                                    _value.clear();
                                  }),
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: TextFormField(
                            key: const Key('admin-value'),
                            controller: _value,
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              GroupedNumberFormatter(
                                integerOnly: _kind == DiscountKind.percentage,
                              ),
                            ],
                            decoration: InputDecoration(
                              labelText: _kind == DiscountKind.percentage
                                  ? 'Porcentaje (1–100)'
                                  : 'Valor (${widget.profile.currencyCode})',
                            ),
                            validator: (v) {
                              if (_kind == DiscountKind.percentage) {
                                final n = int.tryParse(
                                  (v ?? '').replaceAll('.', ''),
                                );
                                return n == null || n < 1 || n > 100
                                    ? 'Usa un porcentaje entre 1 y 100.'
                                    : null;
                              }
                              final error = inventoryAmountError(
                                v,
                                widget.profile,
                              );
                              if (error != null) return error;
                              return Money.parseEsCo(
                                        v!,
                                        currency: widget.profile.currencyCode,
                                        scale: widget.profile.moneyScale,
                                      ).minorUnits <=
                                      0
                                  ? 'El valor debe ser mayor que cero.'
                                  : null;
                            },
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: TextFormField(
                            key: const Key('admin-max-uses'),
                            controller: _maxUses,
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            inputFormatters: const [
                              GroupedNumberFormatter(integerOnly: true),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Máximo de usos (opcional)',
                              hintText: 'Sin límite',
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return null;
                              final n = int.tryParse(v.replaceAll('.', ''));
                              return n == null || n <= 0
                                  ? 'Escribe un número mayor que cero.'
                                  : null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('Categorías permitidas'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final category in _categories)
                          FilterChip(
                            key: ValueKey('admin-category-${category.id}'),
                            label: Text(category.name),
                            selected: _selected.contains(category.id),
                            onSelected: _busy
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      _selected.add(category.id);
                                    } else {
                                      _selected.remove(category.id);
                                    }
                                  }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('admin-start-date'),
                          onPressed: _busy ? null : () => _chooseDate(true),
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text('Fecha inicial: ${_day(_starts)}'),
                        ),
                        if (_starts != null)
                          IconButton(
                            tooltip: 'Quitar fecha inicial',
                            onPressed: _busy
                                ? null
                                : () => setState(() => _starts = null),
                            icon: const Icon(Icons.close),
                          ),
                        OutlinedButton.icon(
                          key: const Key('admin-end-date'),
                          onPressed: _busy ? null : () => _chooseDate(false),
                          icon: const Icon(Icons.event_outlined),
                          label: Text('Último día válido: ${_day(_ends)}'),
                        ),
                        if (_ends != null)
                          IconButton(
                            tooltip: 'Quitar fecha final',
                            onPressed: _busy
                                ? null
                                : () => setState(() => _ends = null),
                            icon: const Icon(Icons.close),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Vigencia según la fecha de Bogotá. Un código por cuenta; no se combina con el bono de membresía.',
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const Key('admin-create-code'),
                      onPressed: _busy ? null : _createCode,
                      icon: const Icon(Icons.add),
                      label: const Text('Crear código'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Códigos registrados',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          if (_codes.isEmpty) const Text('Todavía no hay códigos registrados.'),
          for (final code in _codes)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                key: ValueKey('admin-registered-${code.id}'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 24,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            code.code,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            code.kind == DiscountKind.percentage
                                ? '${code.value} %'
                                : inventoryMoney(code.value, widget.profile),
                          ),
                          Text(code.isActive ? 'Activo' : 'Desactivado'),
                          Text(
                            'Usos: ${code.usedCount}${code.maxUses == null ? ' · Sin límite' : ' / ${code.maxUses}'}',
                          ),
                          OutlinedButton(
                            key: ValueKey('admin-toggle-${code.id}'),
                            onPressed: _busy ? null : () => _setActive(code),
                            child: Text(
                              code.isActive ? 'Desactivar' : 'Activar',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Categorías: ${code.categoryIds.map((id) => _categories.where((c) => c.id == id).firstOrNull?.name ?? id).join(', ')}',
                      ),
                      Text(
                        'Desde: ${_storedDay(code.startsAtUtc)} · Hasta: ${_storedDay(code.endsAtUtc, end: true)}',
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}
