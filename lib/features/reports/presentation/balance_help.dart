import 'package:flutter/material.dart';

typedef BalanceTerm = (String, String);

const netSalesHelp = (
  'Ventas netas',
  'Es lo que vendiste después de aplicar descuentos y bonos. Incluye lo que fiaste, aunque todavía no te lo hayan pagado.',
);
const outflowsHelp = (
  'Egresos',
  'Incluye compras, gastos y eventos de Caja y Nequi y las comisiones de Datáfono. Si pagaste el arriendo con Inversión, ese pago reduce la ganancia y queda fuera de estos egresos.',
);
const totalHelp = (
  'Egresos totales',
  'Suma los pagos operativos de Caja, Nequi e Inversión y las comisiones de Datáfono. Excluye préstamos personales y devoluciones. El arriendo pagado con Inversión sí cuenta aquí.',
);
const availableHelp = (
  'Disponible',
  'Es la suma de Caja, Nequi y Caja mayor al corte. Datáfono entra al transferir. Una venta fiada solo aumenta el disponible cuando se cobra.',
);
const flowHelp = (
  'Flujo neto',
  'Indica cuánto aumentó o disminuyó el dinero disponible. Suma los cobros de ventas y los abonos, y resta los egresos y lo que Valinor te devolvió. Datáfono aporta el neto cuando se transfiere. Mover dinero entre Caja, Nequi y Caja mayor deja el flujo igual.',
);
const profitHelp = (
  'Ganancia estimada',
  'Es lo que queda de las ventas después de restar el costo de lo vendido, los gastos y los costos de eventos. También cuenta los ajustes de inventario. Depende de que los costos estén bien registrados.',
);
const debtsHelp = (
  'Deudas por cobrar',
  'Es lo que los clientes todavía le deben a Valinor al cierre del mes, incluidas las deudas de meses anteriores.',
);
const investmentHelp = (
  'Inversión por recuperar',
  'Es el dinero que adelantaste de tu bolsillo y que Valinor todavía debe devolverte.',
);

const sustainabilityHelp = (
  'Autosostenibilidad',
  'Muestra si lo cobrado en el mes alcanzaba para cubrir la operación, incluso lo que pagaste de tu bolsillo. Si sale negativo, indica cuánto faltó. Excluye los préstamos personales y las devoluciones de inversión.',
);

const balanceHelpSections = <(String, List<BalanceTerm>)>[
  (
    'Resumen',
    [
      netSalesHelp,
      outflowsHelp,
      totalHelp,
      availableHelp,
      flowHelp,
      profitHelp,
      debtsHelp,
      investmentHelp,
      sustainabilityHelp,
      (
        'Cobros de ventas y abonos',
        'Los cobros son pagos al vender. Un abono es dinero que recibes por una deuda y se cuenta una sola vez como entrada de dinero.',
      ),
      (
        'Devolución de inversión',
        'Es lo que Valinor te pagó para devolverte tus aportes. Reduce el flujo y el dinero que te debe. La ganancia se mantiene igual.',
      ),
      (
        'Disponible al cierre',
        'Suma Caja, Nequi y Caja mayor al final del mes o hasta la consulta si el mes sigue en curso.',
      ),
      (
        'Comparación mensual',
        'El porcentaje indica cuánto subió o bajó cada valor frente al mes anterior. En la gráfica, las barras muestran ventas y egresos totales, y la línea azul muestra el flujo.',
      ),
    ],
  ),
  (
    'Ventas',
    [
      netSalesHelp,
      (
        'Cobros directos y ventas a crédito',
        'Los cobros directos son lo que recibiste al vender. La parte que el cliente dejó pendiente es la venta a crédito.',
      ),
      (
        'Cuentas vendidas',
        'Cada cuenta que cerraste con una venta cuenta una vez, aunque tenga varios productos o formas de pago.',
      ),
      (
        'Ticket promedio',
        'Es lo que vendiste en promedio por cada cuenta cerrada.',
      ),
      (
        'Promedio diario',
        'Reparte las ventas entre todos los días transcurridos del mes, incluidos los días sin ventas.',
      ),
      (
        'Mejor día',
        'Es el día con mayor valor vendido, sumando todas las cuentas.',
      ),
      (
        'Membresías vendidas',
        'Cuenta las mensualidades vendidas en el mes, incluidas las renovaciones.',
      ),
      (
        'Descuentos y bonos',
        'Los descuentos son las rebajas aplicadas con códigos. Los bonos son el saldo de membresía usado en compras. Ambos ya se descontaron del total vendido.',
      ),
      (
        'Medios de pago y categorías',
        'Muestran cómo pagaron los clientes y qué tipos de productos o servicios generaron las ventas.',
      ),
      (
        'Más vendidos',
        'Ordena los productos por unidades vendidas. Un producto puede encabezar la lista aunque otro haya generado más dinero.',
      ),
    ],
  ),
  (
    'Egresos',
    [
      outflowsHelp,
      (
        'Compras',
        'Aquí figura lo que pagaste por la mercancía, con sus correcciones. Si compras para surtir la tienda, el dinero sale al pagar y el costo se descuenta de la ganancia cuando vendes.',
      ),
      totalHelp,
    ],
  ),
  (
    'Rentabilidad',
    [
      profitHelp,
      (
        'Meta mensual',
        'Define cuánto quieres ganar en ese mes. Se compara con el resultado después de ajustes.',
      ),
      (
        'Costo de lo vendido',
        'Es lo que le costaron a Valinor los productos que vendiste este mes, aunque los hayas comprado antes.',
      ),
      (
        'Gastos y costos de eventos',
        'Incluye arriendo, servicios y otros gastos, incluso si los pagaste con Inversión. Los eventos cuentan cuando se genera el costo. Los ajustes de inventario se muestran por separado a su costo.',
      ),
      (
        'Resultado operativo',
        'Es la ganancia estimada del mes. Si es negativo, los costos y gastos registrados superaron las ventas.',
      ),
      (
        'Margen',
        'Indica qué porcentaje de lo vendido quedó como ganancia o cuánto se perdió en proporción a las ventas.',
      ),
    ],
  ),
  (
    'Inversión',
    [
      (
        'Dependencia',
        'Parte de los egresos totales que pagaste personalmente. Se excluyen los préstamos.',
      ),
      investmentHelp,
      (
        'Inversión inicial y al cierre',
        'Muestran cuánto te debía Valinor al empezar el mes y cuánto te debe al terminarlo o al momento de consultar.',
      ),
      (
        'Aportes netos de correcciones',
        'Suma lo que adelantaste para compras, eventos, gastos y préstamos. Si corregiste una compra, se tiene en cuenta el cambio de valor.',
      ),
      (
        'Devuelto al propietario',
        'Es lo que recuperaste de tu inversión durante el mes. Reduce el saldo que Valinor te debe.',
      ),
    ],
  ),
  (
    'Cartera',
    [
      debtsHelp,
      (
        'Saldo inicial y saldo al cierre',
        'El inicial es lo que estaba pendiente al empezar el mes. El cierre es lo que sigue pendiente después de los movimientos del mes.',
      ),
      (
        'Nuevas deudas y préstamos',
        'Suma lo que los clientes dejaron fiado, los préstamos que recibieron y las deudas anteriores registradas por primera vez.',
      ),
      (
        'Abonos',
        'Son pagos de deudas. Aumentan el dinero disponible y reducen lo que te deben, sin volver a sumar una venta.',
      ),
    ],
  ),
];

class BalanceHelpButton extends StatelessWidget {
  const BalanceHelpButton.section(this.section, {super.key}) : term = null;
  const BalanceHelpButton.term(this.term, {super.key}) : section = null;

  final int? section;
  final BalanceTerm? term;

  @override
  Widget build(BuildContext context) {
    final entry = term;
    final group = entry == null ? balanceHelpSections[section!] : null;
    final title = entry?.$1 ?? 'Ayuda de ${group!.$1}';
    return IconButton(
      tooltip: entry == null ? title : '¿Qué significa $title?',
      icon: const Icon(Icons.help_outline_rounded),
      iconSize: entry == null ? 24 : 19,
      visualDensity: entry == null
          ? VisualDensity.standard
          : VisualDensity.compact,
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: SizedBox(
            width: 500,
            child: entry != null
                ? Text(entry.$2)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (name, description) in group!.$2) ...[
                        Text(
                          name,
                          style: Theme.of(dialog).textTheme.titleSmall
                              ?.copyWith(
                                color: Theme.of(dialog).colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        const SizedBox(height: 3),
                        Text(description),
                        const SizedBox(height: 14),
                      ],
                      const Divider(),
                      Text(
                        'Cómo leer el historial',
                        style: Theme.of(dialog).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Registrado indica que el importe viene de la operación. Estimado y las barras rayadas señalan ventas calculadas con precios del catálogo antiguo. Parcial indica que falta información. En curso significa que el mes aún no termina. Sin datos significa que falta información para calcular el valor y no equivale a cero.',
                      ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }
}
