part of 'balance_panel.dart';

bool _comparable(BalanceMonth a, BalanceMonth b) =>
    !a.partial && !b.partial && a.historical == b.historical;

extension _Details on _BalancePanelState {
  String _variation(BigInt change, int base) {
    if (change == BigInt.zero) return 'Sin cambio';
    final amount = change.abs().isValidInt
        ? money(change.abs().toInt())
        : change.abs().toString();
    return '${change.isNegative ? '−' : '+'}$amount${base == 0 ? '' : ' · ${_percent(change, BigInt.from(base))}'}';
  }

  Widget _diagnosis(BalanceMonth m, BalanceMonth? b) {
    final notes = <String>[];
    if (!m.activity) {
      notes.add('No hay movimientos registrados en este período.');
    }
    if (b != null && _comparable(m, b)) {
      for (final (name, current, prior) in [
        ('Las ventas', m.sales, b.sales),
        ('Los egresos totales', m.totalOut, b.totalOut),
      ]) {
        if (current == null || prior == null) continue;
        final diff = BigInt.from(current) - BigInt.from(prior);
        notes.add(
          diff == BigInt.zero
              ? '$name se mantuvieron iguales.'
              : '$name ${diff.isNegative ? 'bajaron' : 'subieron'} ${money(diff.abs().toInt())} frente a ${_month(b).toLowerCase()}.',
        );
      }
      if (m.profit != null &&
          b.profit != null &&
          (m.sales ?? 0) > 0 &&
          (b.sales ?? 0) > 0) {
        final points = 100 * (m.profit! / m.sales! - b.profit! / b.sales!);
        if (points.abs() >= 0.05) {
          notes.add(
            'El margen ${points < 0 ? 'bajó' : 'subió'} ${points.abs().toStringAsFixed(1).replaceAll('.', ',')} puntos porcentuales.',
          );
        }
      }
    }
    if (m.selfFunded != null) {
      notes.add(
        m.selfFunded! < 0
            ? 'Faltaron ${money(-m.selfFunded!)} para cubrir la operación.'
            : 'Lo cobrado cubrió la operación. Quedaron ${money(m.selfFunded)}.',
      );
    }
    if (m.investmentStart != null && m.investmentEnd != null) {
      final reduction = m.investmentStart! - m.investmentEnd!;
      if (reduction != 0) {
        notes.add(
          'La inversión pendiente ${reduction > 0 ? 'disminuyó' : 'aumentó'} ${money(reduction.abs())} desde el inicio del mes.',
        );
      }
    }
    if (m.goal != null && m.profit != null) {
      notes.add(
        m.profit! >= m.goal!
            ? 'Alcanzaste la meta de ganancia.'
            : 'Faltan ${money(m.goal! - m.profit!)} para tu meta de ganancia.',
      );
    }
    if (notes.isEmpty) {
      notes.add('No hay dos períodos comparables con información suficiente.');
    }
    return _section(
      'Diagnóstico del mes',
      'Se basa en lo registrado hasta el corte. Si elegiste el mes anterior completo, comparas el avance actual con todos los días de aquel mes.',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final n in notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text('•  $n'),
            ),
        ],
      ),
    );
  }

  Widget _outgoing(BalanceMonth m, BalanceMonth? b) {
    final prior = b?.combined ?? <String, int>{};
    final current = m.combined;
    final keys = {...current.keys, ...prior.keys}.toList()..sort();
    return _section(
      'Egresos totales',
      'Suma los pagos del negocio y los de tu bolsillo para operar. Un aumento puede deberse a reposición de mercancía. Los importes anteriores a la apertura de Inversión solo cubren Caja y Nequi.',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _line(
            'Caja y Nequi',
            money(
              m.outflows == null ? null : reportSum([m.outflows!, -m.cardFees]),
            ),
          ),
          if (m.cardFees > 0) _line('Comisión de tarjeta', money(m.cardFees)),
          _line(
            'Inversión para operar',
            money(m.tracked && m.activity ? m.operatingFunding : null),
          ),
          _line('Total registrado', money(m.totalOut), bold: true),
          if (!m.complete)
            const Text(
              'Cobertura limitada. Solo se suman los importes conocidos.',
            ),
          if (keys.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 20,
                horizontalMargin: 4,
                columns: [
                  for (final t in [
                    'Motivo',
                    'Anterior',
                    'Seleccionado',
                    'Variación',
                  ])
                    DataColumn(label: Text(t)),
                ],
                rows: [
                  for (final k in keys)
                    DataRow(
                      cells: [
                        DataCell(Text(k)),
                        DataCell(
                          Text(
                            money(
                              prior[k] ??
                                  (b?.totalOut != null && b!.complete
                                      ? 0
                                      : null),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            money(
                              current[k] ??
                                  (m.totalOut != null && m.complete ? 0 : null),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            b != null &&
                                    b.totalOut != null &&
                                    m.totalOut != null &&
                                    _comparable(m, b) &&
                                    ((m.complete && b.complete) ||
                                        (current.containsKey(k) &&
                                            prior.containsKey(k)))
                                ? _variation(
                                    BigInt.from(current[k] ?? 0) -
                                        BigInt.from(prior[k] ?? 0),
                                    prior[k] ?? 0,
                                  )
                                : '—',
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _invest(BalanceMonth m) {
    final valid = m.tracked && m.activity;
    final dependence =
        m.complete &&
        (m.totalOut ?? 0) > 0 &&
        m.operatingFunding >= 0 &&
        m.outflows! >= 0;
    return _section(
      'Destino y recuperación de la inversión',
      'Los aportes incluyen los préstamos personales. La dependencia solo mide qué parte de los egresos operativos financiaste tú. La apertura es el saldo heredado y se muestra aparte.',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _line(
            'Reducción neta del mes',
            money(valid ? reportSum([m.refunds, -m.funding]) : null),
            bold: true,
          ),
          _line(
            'Dependencia de inversión',
            dependence
                ? _percent(
                    BigInt.from(m.operatingFunding),
                    BigInt.from(m.totalOut!),
                  )
                : 'Sin datos',
          ),
          _bars(m.fundedByType, _gold),
          const Divider(),
          const Text(
            'Acumulado desde la apertura hasta el corte',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          _line('Saldo heredado', money(m.openingInvestment)),
          _line('Aportes acumulados con correcciones', money(m.allFunding)),
          _line('Total recuperado', money(m.allRefunds)),
          _line('Pendiente', money(m.investmentEnd), bold: true),
        ],
      ),
    );
  }

  Widget _goal(BalanceMonth m) {
    final goal = m.goal, result = m.profit;
    return _section(
      'Meta de ganancia · ${_month(m)}',
      'Elige cuánto quieres ganar después de los ajustes. La meta se guarda para este mes en este equipo. No genera movimientos.',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _line(
            'Objetivo mensual',
            goal == null ? 'Sin definir' : money(goal),
            bold: true,
          ),
          if (goal != null && goal > 0 && result != null) ...[
            _line('Avance', _percent(BigInt.from(result), BigInt.from(goal))),
            LinearProgressIndicator(
              value: (result / goal).clamp(0.0, 1.0),
              minHeight: 8,
            ),
            _line(
              result >= goal
                  ? 'Meta alcanzada · excedente'
                  : 'Falta para la meta',
              money((result - goal).abs()),
            ),
          ],
          if (widget.store is GoalStore)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.flag_outlined),
                label: Text(goal == null ? 'Definir meta' : 'Editar meta'),
                onPressed: () => _editGoal(m),
              ),
            ),
        ],
      ),
    );
  }
}
