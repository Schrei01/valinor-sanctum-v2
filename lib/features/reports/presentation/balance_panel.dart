import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../domain/reports_store.dart' show reportSum;
import '../../inventory/presentation/inventory_widgets.dart';
import '../../workspace/domain/business_profile.dart';
import '../domain/monthly_balance.dart';
import 'balance_help.dart';
import '../../../core/domain/money.dart';
import '../../../core/presentation/grouped_number_formatter.dart';
part 'balance_details.dart';

const _green = Color(0xff08745b),
    _red = Color(0xffb34831),
    _blue = Color(0xff225eaa),
    _gold = Color(0xff915b08);
const _names = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];
String _month(BalanceMonth m) => _names[m.date.month - 1];
String _status(BalanceMonth m) => [
  if (!m.activity) 'Sin datos',
  if (m.estimated > 0) 'Estimado',
  if (m.partial && m.activity) 'Parcial',
  if (m.current) 'En curso',
  if (!m.current && m.activity && !m.partial && m.estimated == 0) 'Registrado',
].join(' · ');

String _percent(BigInt value, BigInt base) {
  if (base == BigInt.zero) return '—';
  final tenths =
      (value.abs() * BigInt.from(1000) + base.abs() ~/ BigInt.two) ~/
      base.abs();
  return '${value.isNegative ? '−' : ''}${tenths ~/ BigInt.from(10)},${tenths % BigInt.from(10)} %';
}

class BalancePanel extends StatefulWidget {
  const BalancePanel({super.key, required this.store, required this.profile});
  final BalanceStore store;
  final BusinessProfile profile;
  @override
  State<BalancePanel> createState() => _BalancePanelState();
}

class _BalancePanelState extends State<BalancePanel> {
  late Future<List<BalanceMonth>> _read;
  DateTime? _selected;
  int _tab = 0;
  Future<void> _editGoal(BalanceMonth month) async {
    final form = GlobalKey<FormState>();
    final profile = widget.profile;
    int? amount;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(
          'Meta de ${_month(month).toLowerCase()} ${month.date.year}',
        ),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            initialValue: month.goal == null
                ? ''
                : Money.fromMinorUnits(
                    month.goal!,
                    currency: profile.currencyCode,
                    scale: profile.moneyScale,
                  ).formatEsCo(),
            decoration: const InputDecoration(labelText: 'Ganancia deseada'),
            inputFormatters: [const GroupedNumberFormatter()],
            validator: (value) {
              try {
                amount = Money.parseEsCo(
                  value ?? '',
                  currency: profile.currencyCode,
                  scale: profile.moneyScale,
                ).minorUnits;
                if (amount! > 0) return null;
              } on Exception {
                amount = null;
              } on RangeError {
                amount = null;
              }
              return 'Ingresa un monto positivo válido.';
            },
          ),
        ),
        actions: [
          if (month.goal != null)
            TextButton(
              onPressed: () {
                amount = null;
                Navigator.pop(dialog, true);
              },
              child: const Text('Quitar meta'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, true);
            },
            child: const Text('Guardar meta'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    try {
      await (widget.store as GoalStore).saveGoal(month.date, amount);
      if (mounted) setState(() => month.goal = amount);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo guardar la meta.')),
        );
      }
    }
  }

  bool _full = false;
  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => _read = widget.store.loadBalance(DateTime.now().toUtc());
  String money(int? value) =>
      value == null ? 'Sin datos' : inventoryMoney(value, widget.profile);
  @override
  Widget build(BuildContext context) => FutureBuilder<List<BalanceMonth>>(
    future: _read,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snap.hasError) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const InventoryNotice(
              text:
                  'No se pudo consultar el balance. Revisa los datos del historial e intenta de nuevo.',
            ),
            OutlinedButton(
              onPressed: () => setState(_reload),
              child: const Text('Reintentar'),
            ),
          ],
        );
      }
      final months = snap.requireData;
      if (months.isEmpty) {
        return const Text('Sin datos desde septiembre de 2025.');
      }
      final m =
          months.where((v) => v.date == _selected).firstOrNull ?? months.last;
      final year = m.date.year;
      final annual = months.where((v) => v.date.year == year).toList();
      final before = m.current && !_full && m.previousCut != null
          ? m.previousCut
          : months
                .where((v) => v.date == DateTime.utc(year, m.date.month - 1))
                .firstOrNull;
      void choose(BalanceMonth v) => setState(() => _selected = v.date);
      final info = [
        if (m.current) 'Mes en curso hasta el día ${m.days}.',
        if (m.estimated == 1)
          '1 línea estimada con cantidad × PVP del catálogo importado.'
        else if (m.estimated > 1)
          '${m.estimated} líneas estimadas con cantidad × PVP del catálogo importado.',
        if (m.missing == 1)
          '1 línea sin precio o cantidad, excluida del importe.'
        else if (m.missing > 1)
          '${m.missing} líneas sin precio o cantidad, excluidas del importe.',
        if (m.missingOut == 1)
          '1 egreso sin importe, excluido del total.'
        else if (m.missingOut > 1)
          '${m.missingOut} egresos sin importe, excluidos del total.',
        if (m.date == balanceStart) 'Ventas desde el 2 de septiembre.',
        if (m.date.isBefore(DateTime.utc(2026, 4)))
          'Los egresos históricos comienzan el 22 de marzo de 2026.',
        if (m.date == DateTime.utc(2026, 10))
          'Mes de transición al nuevo sistema.',
        if (m.historical)
          'Flujo, ganancia y autosostenibilidad disponibles desde noviembre de 2026.',
        if (!m.historical && m.partial) 'El registro cubre solo parte del mes.',
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<int>(
                key: const Key('balance-year'),
                value: year,
                items: [
                  for (final y
                      in months
                          .map((v) => v.date.year)
                          .toSet()
                          .toList()
                          .reversed)
                    DropdownMenuItem(value: y, child: Text('$y')),
                ],
                onChanged: (y) {
                  if (y != null) {
                    choose(months.lastWhere((v) => v.date.year == y));
                  }
                },
              ),
              DropdownButton<DateTime>(
                key: const Key('balance-month'),
                value: m.date,
                items: [
                  for (final v in annual)
                    DropdownMenuItem(value: v.date, child: Text(_month(v))),
                ],
                onChanged: (d) {
                  if (d != null) choose(annual.firstWhere((v) => v.date == d));
                },
              ),
              Text(
                _status(m),
                style: TextStyle(
                  color: m.partial || m.estimated > 0 ? _gold : _green,
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                tooltip: 'Actualizar balance',
                onPressed: () => setState(_reload),
                icon: const Icon(Icons.refresh),
              ),
              BalanceHelpButton.section(_tab, key: const Key('balance-help')),
            ],
          ),
          const SizedBox(height: 8),
          _navigation(),
          const SizedBox(height: 8),
          if (before != null)
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (m.current && m.previousCut != null)
                  for (final full in [false, true])
                    ChoiceChip(
                      label: Text(
                        full ? 'Mes anterior completo' : 'Mismo período',
                      ),
                      selected: full == _full,
                      onSelected: (_) => setState(() => _full = full),
                    ),
                Text(
                  'Comparación con ${_month(before).toLowerCase()} ${before.date.year} · días 1 a ${before.days}${before.current ? ' al mismo corte' : ''}',
                ),
              ],
            ),
          const SizedBox(height: 12),
          ...switch (_tab) {
            0 => [
              _cards(m, before),
              _section(
                'Inventario al cierre',
                'El costo corresponde a las unidades que quedan. El PVP estima cuánto sumarían si las vendieras al precio registrado al corte, sin descuentos.',
                Column(
                  children: [
                    _line('Al costo', money(m.stockCost), bold: true),
                    _line('Al PVP · estimado', money(m.stockRetail)),
                    if (m.stockRetail == null)
                      const Text(
                        'Faltan movimientos o precios para valorar todo el inventario al PVP.',
                      ),
                  ],
                ),
              ),
              _section(
                'Ventas, egresos y flujo · $year',
                'Cada mes tiene una barra verde para las ventas y una roja para los egresos totales. Las rayas indican ventas estimadas. La línea azul muestra cuánto cambió el dinero disponible. Si baja de cero, salió más dinero del que entró. Pulsa un mes para ver sus cifras.',
                _chart(annual, m, choose, [
                  ('Ventas', _green, (v) => v.sales),
                  ('Egresos totales', _red, (v) => v.totalOut),
                  ('Flujo neto', _blue, (v) => v.flow),
                ], bars: 2),
              ),
              _section(
                'Comparación mensual',
                'Cada fila resume un mes. Lee una columna de arriba abajo para ver cómo cambió el mismo indicador. Pulsa una fila para consultar ese mes. Si aparece «Sin datos», falta información para calcular la cifra.',
                _table(annual, m, choose),
              ),
              _diagnosis(m, before),
            ],
            1 => [
              _section(
                'Ventas netas · ${_month(m)}',
                'El total incluye lo cobrado y lo fiado, con descuentos y bonos ya descontados. El ticket promedio divide las ventas entre las cuentas cerradas. El promedio diario las divide entre los días transcurridos, incluidos los días sin ventas.',
                Column(
                  children: [
                    _line('Total vendido', money(m.sales), bold: true),
                    _line(
                      'Cobros directos',
                      money(m.complete && m.activity ? m.receipts : null),
                    ),
                    _line(
                      'Ventas a crédito',
                      money(m.complete && m.activity ? m.credit : null),
                    ),
                    _line(
                      'Cuentas vendidas',
                      m.tickets > 0
                          ? '${m.tickets}${m.historical ? ' en Sanctum 2.0' : ''}'
                          : 'Sin datos',
                    ),
                    _line('Ticket promedio', money(m.ticket)),
                    _line(
                      'Promedio diario · días calendario',
                      money(m.dailyAverage),
                    ),
                    _line(
                      'Mejor día',
                      m.bestDay == null
                          ? 'Sin datos'
                          : '${m.bestDay} de ${_month(m).toLowerCase()} · ${money(m.daily[m.bestDay])}',
                    ),
                    _line(
                      'Membresías vendidas',
                      m.tickets > 0 ? '${m.memberships}' : 'Sin datos',
                    ),
                    _line(
                      'Descuentos aplicados',
                      money(m.tickets > 0 ? m.discounts : null),
                    ),
                    _line(
                      'Bonos redimidos',
                      money(m.tickets > 0 ? m.vouchers : null),
                    ),
                    if (m.historical && m.tickets > 0)
                      const Text(
                        'Membresías, descuentos y bonos solo de ventas registradas en Sanctum 2.0.',
                      ),
                  ],
                ),
              ),
              _section(
                'Ventas por medio de pago',
                'Cada barra muestra cuánto vendiste por ese medio y el porcentaje del total. Si el cliente dividió el pago, cada parte cuenta en su medio. Lo fiado aparece en Deudas y los abonos posteriores se ven en Cartera.',
                _bars(m.salesByPayment, _blue),
              ),
              _section(
                'Ventas por categoría',
                'La barra más larga identifica la categoría que más vendió en pesos. El porcentaje indica su parte del total vendido. Para saber cuánto ganaste también hay que considerar los costos.',
                _bars(m.salesByType, _green),
              ),
              const Text(
                'Categoría actual de cada producto. Los servicios se separan y las ventas importadas se agrupan sin categoría.',
              ),
              _section(
                'Más vendidos · unidades',
                'Muestra hasta diez productos ordenados por unidades vendidas. La barra más larga corresponde al que más unidades vendió. Un producto de precio bajo puede encabezar esta lista aunque otro genere más dinero.',
                _bars(m.quantities, _blue, units: true),
              ),
            ],
            2 => [
              _outgoing(m, before),
              _section(
                'Pagado con Inversión',
                'Gastos, compras y eventos que pagaste de tu bolsillo, sin préstamos personales.',
                _bars(
                  {...m.fundedByType}..remove('Préstamos personales'),
                  _gold,
                ),
              ),
              _section(
                'Egresos y comisiones · ${_month(m)}',
                'Cada barra agrupa lo que pagaste por un motivo. El porcentaje muestra qué parte del total representa. Las correcciones de compras pueden reducir el gasto. Si pagaste el arriendo con Inversión, lo verás en los gastos de la ganancia estimada.',
                Column(
                  children: [
                    _line(
                      'Total con comisiones',
                      money(m.outflows),
                      bold: true,
                    ),
                    _bars(m.expensesByType, _red),
                    const Text(
                      'Incluye compras con sus correcciones, gastos y pagos de eventos. Las devoluciones se presentan en Inversión.',
                    ),
                  ],
                ),
              ),
            ],
            3 => [
              _goal(m),
              _section(
                'Ganancia estimada',
                'El resultado operativo es lo que queda de las ventas tras descontar los productos vendidos, los gastos y los costos de eventos. Incluye gastos pagados con Inversión y ajustes de inventario. El margen expresa el resultado como porcentaje de las ventas. Si es negativo, hubo una pérdida según los costos registrados.',
                Column(
                  children: [
                    _line('Ventas netas', money(m.sales)),
                    _line(
                      'Costo de lo vendido',
                      money(m.profit == null ? null : m.cost),
                    ),
                    _line('Ganancia bruta', money(m.gross), bold: true),
                    _line(
                      'Gastos y costos de eventos',
                      money(m.profit == null ? null : m.overhead),
                    ),
                    _line(
                      'Antes de ajustes',
                      money(m.beforeAdjustment),
                      bold: true,
                    ),
                    _line(
                      'Ajustes positivos',
                      money(m.profit == null ? null : m.additions),
                    ),
                    _line(
                      'Ajustes negativos',
                      money(m.profit == null ? null : -m.removals),
                    ),
                    _line(
                      'Impacto neto de ajustes',
                      money(m.profit == null ? null : m.adjustment),
                    ),
                    _line('Resultado operativo', money(m.profit), bold: true),
                    _line(
                      'Margen',
                      m.profit == null || m.sales == null
                          ? 'Sin datos'
                          : _percent(
                              BigInt.from(m.profit!),
                              BigInt.from(m.sales!),
                            ),
                    ),
                    const Text(
                      'La ganancia usa los costos registrados, incluidos gastos pagados por inversión. La mercancía se reconoce al venderla. Los costos de eventos se reconocen cuando se generan.',
                    ),
                  ],
                ),
              ),
              _section(
                'Datáfono · ${_month(m)}',
                'El saldo pendiente suma ventas y abonos con tarjeta que aún no has transferido. La comisión efectiva divide las comisiones por el importe bruto transferido en este mes. El flujo recibe solo el neto al transferir.',
                Column(
                  children: [
                    _line('Ventas con tarjeta', money(m.cardSales)),
                    _line('Abonos con tarjeta', money(m.cardPayments)),
                    _line('Bruto transferido', money(m.cardSettled)),
                    _line('Comisión de tarjeta', money(m.cardFees)),
                    _line(
                      'Comisión efectiva',
                      m.cardSettled == 0
                          ? '—'
                          : '${(100 * m.cardFees / m.cardSettled).toStringAsFixed(2).replaceAll(".", ",")} %',
                    ),
                    _line('Neto recibido', money(m.cardSettled - m.cardFees)),
                    _line(
                      'Por transferir al cierre',
                      money(m.cardPending),
                      bold: true,
                    ),
                  ],
                ),
              ),
              _section(
                'Autosostenibilidad · ${_month(m)}',
                '¿Alcanzó lo que cobraste para mantener la tienda? Se suman los cobros y abonos y se resta lo que costó operar, incluso lo que pagaste de tu bolsillo. Un valor positivo indica cuánto sobró y uno negativo cuánto faltó. Se excluyen los préstamos personales y las devoluciones de inversión.',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _line(
                      'Disponible tras cubrir la operación',
                      money(m.selfFunded),
                      bold: true,
                    ),
                    const Text(
                      'Cobros de ventas y abonos menos los egresos totales para operar, incluidos los pagados con Inversión. Excluye préstamos personales y devoluciones de inversión. Un valor negativo indica un faltante.',
                    ),
                    const Divider(),
                    _line(
                      'Cobros de ventas',
                      money(m.complete && m.activity ? m.receipts : null),
                    ),
                    _line(
                      'Abonos de deudores',
                      money(m.complete && m.activity ? m.payments : null),
                    ),
                    _line(
                      'Menos cobros y abonos con tarjeta',
                      money(-m.cardSales - m.cardPayments),
                    ),
                    _line(
                      'Datáfono transferido antes de comisión',
                      money(m.cardSettled),
                    ),
                    _line(
                      'Devolución de inversión',
                      money(m.complete && m.activity ? m.refunds : null),
                    ),
                    _line(
                      'Disponible al cierre',
                      money(m.available),
                      bold: true,
                    ),
                    const Text(
                      'El flujo incorpora Datáfono al transferir y descuenta la comisión una vez. También descuenta egresos de Caja y Nequi y devoluciones de inversión. El disponible suma Caja, Nequi y Caja mayor.',
                    ),
                  ],
                ),
              ),
            ],
            4 => [
              _section(
                'Inversión por recuperar · $year',
                'Cada punto muestra cuánto dinero te queda por recuperar al cierre del mes. Si pagas algo para Valinor con tu dinero, el saldo sube. Cuando Valinor te devuelve dinero, baja. Pulsa un mes para ver los aportes y devoluciones.',
                Column(
                  children: [
                    _chart(annual, m, choose, [
                      ('Aportes', _gold, (v) => v.tracked ? v.funding : null),
                      ('Devuelto', _green, (v) => v.tracked ? v.refunds : null),
                      ('Pendiente', _blue, (v) => v.investmentEnd),
                    ], bars: 2),
                    _line('Inversión inicial', money(m.investmentStart)),
                    _line(
                      'Aportes netos de correcciones',
                      money(m.tracked && m.activity ? m.funding : null),
                    ),
                    _line(
                      'Devuelto al propietario',
                      money(m.tracked && m.activity ? m.refunds : null),
                    ),
                    _line(
                      'Inversión al cierre',
                      money(m.investmentEnd),
                      bold: true,
                    ),
                    if (m.investmentStart == null && m.investmentEnd != null)
                      const Text(
                        'El saldo final incluye la apertura de inversión del mes.',
                      ),
                  ],
                ),
              ),
              _invest(m),
            ],
            _ => [
              _section(
                'Deudas por cobrar · $year',
                'Cada punto muestra cuánto te debían los clientes al cierre de ese mes. La línea sube si se acumulan más deudas de las que se pagan y baja si los abonos superan las nuevas deudas. Pulsa un mes para ver el detalle.',
                Column(
                  children: [
                    _chart(annual, m, choose, [
                      ('Saldo al cierre', _blue, (v) => v.debtEnd),
                    ]),
                    _line('Saldo inicial', money(m.debtStart)),
                    _line(
                      'Nuevas deudas y préstamos',
                      money(m.complete && m.activity ? m.newDebts : null),
                    ),
                    _line(
                      'Abonos',
                      money(m.complete && m.activity ? m.payments : null),
                    ),
                    _line('Saldo al cierre', money(m.debtEnd), bold: true),
                  ],
                ),
              ),
            ],
          },
          if (info.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(info.join(' '), style: const TextStyle(color: _gold)),
            ),
          const SizedBox(height: 8),
          const Text(
            'Hora de Bogotá · Sin datos indica que falta información para el indicador. Los saldos pueden mantenerse entre meses.',
          ),
        ],
      );
    },
  );
  Widget _navigation() => LayoutBuilder(
    builder: (context, box) {
      const icons = [
        Icons.dashboard_outlined,
        Icons.point_of_sale_outlined,
        Icons.receipt_long_outlined,
        Icons.trending_up_rounded,
        Icons.savings_outlined,
        Icons.account_balance_wallet_outlined,
      ];
      final colors = Theme.of(context).colorScheme;
      final scale = math.max(
        1.0,
        MediaQuery.textScalerOf(context).scale(14) / 14,
      );
      final width = box.maxWidth / scale;
      final columns = width >= 810
          ? 6
          : width >= 405
          ? 3
          : width >= 270
          ? 2
          : 1;
      final showIcons = width / columns >= 156;
      return Column(
        spacing: 6,
        children: [
          for (
            var start = 0;
            start < balanceHelpSections.length;
            start += columns
          )
            Row(
              spacing: 6,
              children: [
                for (var i = start; i < start + columns; i++)
                  Expanded(
                    child: Semantics(
                      selected: i == _tab,
                      child: TextButton(
                        key: ValueKey('balance-tab-$i'),
                        onPressed: () => setState(() => _tab = i),
                        style: TextButton.styleFrom(
                          backgroundColor: i == _tab
                              ? colors.primary
                              : colors.surfaceContainerLow,
                          foregroundColor: i == _tab
                              ? colors.onPrimary
                              : colors.onSurface,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 10,
                          ),
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (showIcons) ...[
                              Icon(icons[i], size: 18),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  balanceHelpSections[i].$1,
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );

  Widget _section(String title, String explanation, Widget content) => Card(
    margin: const EdgeInsets.only(top: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              BalanceHelpButton.term((title, explanation)),
            ],
          ),
          const SizedBox(height: 10),
          content,
        ],
      ),
    ),
  );
  Widget _line(String label, String value, {bool bold = false}) => Container(
    color: bold ? const Color(0xffdef4ed) : null,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Flexible(
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    ),
  );
  Widget _cards(BalanceMonth m, BalanceMonth? previous) => LayoutBuilder(
    builder: (context, box) {
      final cols = box.maxWidth >= 1000
          ? 4
          : box.maxWidth >= 445
          ? 2
          : 1;
      Widget card(
        BalanceTerm term,
        int? value,
        int? prior,
        Color color, {
        bool closing = false,
      }) {
        final compare =
            value != null &&
            prior != null &&
            previous != null &&
            (closing || _comparable(m, previous));
        final change = compare
            ? BigInt.from(value) - BigInt.from(prior)
            : BigInt.zero;
        final reverse = term == investmentHelp || term == debtsHelp;
        final neutral =
            term == totalHelp || term == outflowsHelp || change == BigInt.zero;
        return Container(
          width: (box.maxWidth - 10 * (cols - 1)) / cols,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            border: Border(left: BorderSide(color: color, width: 4)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      term.$1,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  BalanceHelpButton.term(term),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  money(value),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                'Anterior · ${money(prior)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                compare ? _variation(change, prior) : 'Sin comparación',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: neutral || !compare
                      ? null
                      : (change.isNegative == reverse ? _green : _red),
                ),
              ),
            ],
          ),
        );
      }

      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          card(netSalesHelp, m.sales, previous?.sales, _green),
          card(totalHelp, m.totalOut, previous?.totalOut, _red),
          card(
            availableHelp,
            m.available,
            previous?.available,
            _green,
            closing: true,
          ),
          card(flowHelp, m.flow, previous?.flow, _blue),
          card(profitHelp, m.profit, previous?.profit, _green),
          card(sustainabilityHelp, m.selfFunded, previous?.selfFunded, _blue),
          card(debtsHelp, m.debtEnd, previous?.debtEnd, _gold, closing: true),
          card(
            investmentHelp,
            m.investmentEnd,
            previous?.investmentEnd,
            const Color(0xff6854a3),
            closing: true,
          ),
        ],
      );
    },
  );
  Widget _bars(Map<String, int> entries, Color color, {bool units = false}) {
    if (entries.isEmpty) return const Text('Sin datos');
    final rows = entries.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = entries.values.fold(
      BigInt.zero,
      (a, b) => a + BigInt.from(b),
    );
    final max = entries.values.fold(1, (a, b) => math.max(a, b.abs()));
    return Column(
      children: [
        for (final r in rows.take(units ? 10 : rows.length)) ...[
          _line(
            r.key,
            units
                ? '${r.value}'
                : '${money(r.value)}${total > BigInt.zero ? ' · ${_percent(BigInt.from(r.value), total)}' : ''}',
          ),
          LinearProgressIndicator(
            value: r.value.abs() / max,
            color: r.value < 0 ? _green : color,
            backgroundColor: color.withValues(alpha: .09),
            minHeight: 7,
            borderRadius: BorderRadius.circular(5),
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _table(
    List<BalanceMonth> list,
    BalanceMonth m,
    ValueChanged<BalanceMonth> choose,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: DataTable(
      showCheckboxColumn: false,
      columnSpacing: 24,
      horizontalMargin: 4,
      columns: [
        for (final label in [
          'Mes',
          'Ventas',
          'Egresos totales',
          'Flujo',
          'Ganancia est.',
          'Datos',
        ])
          DataColumn(label: Text(label)),
      ],
      rows: [
        for (final v in list)
          DataRow(
            selected: v == m,
            onSelectChanged: (_) => choose(v),
            cells: [
              DataCell(Text(_month(v))),
              for (final n in [v.sales, v.totalOut, v.flow, v.profit])
                DataCell(Text(money(n))),
              DataCell(Text(_status(v))),
            ],
          ),
      ],
    ),
  );
  Widget _chart(
    List<BalanceMonth> list,
    BalanceMonth selected,
    ValueChanged<BalanceMonth> choose,
    List<_Series> series, {
    int bars = 0,
  }) {
    final values = [
      for (final s in series) [for (final m in list) s.$3(m)],
    ];
    final data = values.expand((v) => v).whereType<int>();
    if (data.isEmpty) return const Text('Sin datos para este año');
    final high = data.fold(0, math.max), low = data.fold(0, math.min);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final (i, s) in series.indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    i < bars ? Icons.square_rounded : Icons.show_chart,
                    color: s.$2,
                    size: 17,
                  ),
                  const SizedBox(width: 4),
                  Text(s.$1),
                ],
              ),
            if (bars > 0 &&
                series.first.$2 == _green &&
                list.any((v) => v.estimated > 0))
              const Text(
                'Rayas = ventas estimadas',
                style: TextStyle(color: _gold),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(money(high), style: Theme.of(context).textTheme.bodySmall),
        SizedBox(
          height: bars == 0 ? 142 : 202,
          child: CustomPaint(
            painter: _Plot(
              values,
              [for (final s in series) s.$2],
              bars,
              list,
              list.indexOf(selected),
              low,
              high,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final v in list)
                  Expanded(
                    child: Tooltip(
                      message: [
                        '${_month(v)} · ${_status(v)}',
                        for (final s in series) '${s.$1} · ${money(s.$3(v))}',
                      ].join('\n'),
                      child: InkWell(
                        onTap: () => choose(v),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FittedBox(
                            child: Text(
                              _month(v).substring(0, 3),
                              style: TextStyle(
                                fontWeight: v == selected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: v == selected ? _green : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Text(money(low), style: Theme.of(context).textTheme.bodySmall),
        if (bars > 0)
          const Text(
            'Selecciona un mes en la gráfica para ver el detalle. Los espacios sin datos no se interpolan.',
          ),
      ],
    );
  }
}

typedef _Series = (String, Color, int? Function(BalanceMonth));

class _Plot extends CustomPainter {
  _Plot(
    this.values,
    this.colors,
    this.bars,
    this.months,
    this.selected,
    this.low,
    this.high,
  );
  final List<List<int?>> values;
  final List<Color> colors;
  final List<BalanceMonth> months;
  final int bars, selected, low, high;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / months.length, h = size.height - 32;
    double y(int value) =>
        6 +
        h *
            ((high.toDouble() - value) /
                (high == low ? 1 : high.toDouble() - low));
    final zero = y(0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(selected * w, 0, w, size.height),
        const Radius.circular(7),
      ),
      Paint()..color = const Color(0x16038367),
    );
    for (final level in [6.0, 6 + h * .5, 6 + h, zero]) {
      canvas.drawLine(
        Offset(0, level),
        Offset(size.width, level),
        Paint()
          ..color = level == zero
              ? const Color(0xff899f96)
              : const Color(0xffe1e9e5),
      );
    }
    for (final (i, series) in values.indexed) {
      final ink = Paint()
        ..color = colors[i]
        ..strokeWidth = 2.5;
      Offset? last;
      for (final (j, value) in series.indexed) {
        if (value == null) {
          last = null;
          continue;
        }
        final point = Offset((j + .5) * w, y(value));
        if (i < bars) {
          final width = math.min(30.0, w * .35);
          final left = point.dx + (i - 1) * width;
          final rect = Rect.fromLTRB(
            left + 1,
            math.min(zero, point.dy),
            left + width - 1,
            math.max(zero, point.dy),
          );
          canvas.drawRect(rect, ink);
          if (i == 0 && colors[i] == _green && months[j].estimated > 0) {
            canvas.save();
            canvas.clipRect(rect);
            for (double dy = rect.top; dy < rect.bottom + width; dy += 6) {
              canvas.drawLine(
                Offset(left, dy),
                Offset(left + width, dy - width),
                Paint()
                  ..color = Colors.white54
                  ..strokeWidth = 2,
              );
            }
            canvas.restore();
          }
        } else {
          if (last != null) canvas.drawLine(last, point, ink);
          canvas.drawCircle(point, selected == j ? 5 : 3.5, ink);
          last = point;
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Plot oldDelegate) => true;
}
