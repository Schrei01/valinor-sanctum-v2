# Balance financiero mensual en Desarrollo 0.64.1

Abre **Administración**, ingresa tu contraseña y elige **Balance financiero**. Selecciona el año y el mes o pulsa una columna de la gráfica o una fila de la tabla. El botón de actualizar vuelve a consultar los movimientos. El corte usa la hora de Bogotá e incluye el minuto de la consulta. La consulta es de solo lectura y conserva el esquema 34.

Pulsa **?** junto a Actualizar para consultar la ayuda de la vista abierta. Cada gráfica, sección y tarjeta de Resumen tiene su propio **?** para consultar solo ese indicador. Cierra la ayuda con **Cerrar** o **Esc** para volver al mismo mes.

## Cómo interpretar el historial

- Las ventas comienzan el 2 de septiembre de 2025. Las barras rayadas incluyen importes estimados a partir de la cantidad y el PVP del catálogo importado. Cambiar el precio actual de un producto no cambia esa estimación. Si falta el precio o la cantidad, el panel indica cuántas líneas quedaron fuera de la suma.
- Hay saldos de deudas desde el 10 de octubre de 2025 y egresos históricos de Caja y Nequi desde el 22 de marzo de 2026. Los saldos históricos toman el último valor conocido antes del cierre. Cuando falta una de las cuentas, el disponible queda sin datos.
- Octubre de 2026 mezcla operaciones importadas y nuevas. La apertura de Inversión forma parte del saldo al cierre y queda fuera de los aportes del mes.
- Desde noviembre de 2026 se muestran flujo, ganancia estimada y autosostenibilidad si hay actividad y cobertura suficiente. El mes actual muestra lo acumulado hasta la consulta. El mes abierto se compara con los mismos días del anterior, hasta el mismo minuto en Bogotá, o con el mes anterior completo si así lo eliges. Si el mes previo es más corto se usa su cierre. Con base cero solo se muestra la diferencia en pesos.
- **Sin datos** indica que falta información. **Parcial** avisa que la cobertura del mes es incompleta. **Estimado** señala ventas reconstruidas. **En curso** indica que el mes sigue abierto.

## Qué mide cada vista

**Resumen** muestra las ventas netas con crédito incluido, los egresos totales, el flujo, la ganancia estimada y los saldos pendientes. El disponible suma Caja, Nequi y Caja mayor. La gráfica compara los meses del año elegido.

El diagnóstico al final del Resumen explica los cambios y la capacidad de cubrir la operación. El inventario usa el costo de las existencias al corte y el PVP registrado hasta esa fecha. No se extrapolan los precios actuales a períodos anteriores.

El flujo suma cobros directos y abonos, y resta egresos de Caja y Nequi y devoluciones de inversión. Los traslados internos quedan fuera. Para evaluar si el negocio puede sostenerse, se descuentan además los costos de operación que asumió el propietario y se excluyen las devoluciones de capital y los préstamos personales. Un resultado negativo indica cuánto faltó para cubrir la operación con lo recaudado ese mes.

**Ventas** separa formas de pago, categorías actuales y unidades vendidas. El ticket promedio divide el total por las cuentas vendidas. El promedio diario incluye los días calendario transcurridos. Las ventas importadas se agrupan sin categoría. Las membresías, descuentos y bonos corresponden al sistema nuevo y los importes ya reflejan las rebajas aplicadas.

**Egresos** agrupa compras y correcciones, costos de eventos y gastos por motivo. El total suma lo pagado desde Caja y Nequi y lo financiado con Inversión para operar. Los préstamos personales y las devoluciones quedan fuera.

**Rentabilidad** permite definir, cambiar o quitar la meta de ganancia para el mes seleccionado. Queda guardada localmente junto a la base en un archivo por mes llamado `sanctum2.sqlite3.meta-AAAA-M`. La ganancia bruta descuenta solo el costo de lo vendido. Los ajustes de inventario se muestran por separado con el resultado antes y después. La ganancia estimada resta a las ventas netas el costo registrado de la mercancía vendida y los gastos, incluidos los financiados por inversión. El costo de los eventos se reconoce cuando se genera para evitar contarlo otra vez al vender inscripciones. El margen divide ese resultado por las ventas netas. La estimación depende de los costos registrados en la aplicación.

**Inversión** compara aportes, devoluciones y saldo pendiente. Los totales acumulados incluyen los movimientos conocidos hasta el corte. El saldo heredado se identifica aparte porque se desconoce cuánto se aportó y recuperó antes de la apertura. La dependencia divide el aporte operativo neto por los egresos totales. Se omite si faltan datos o las correcciones impiden calcular una proporción válida.

**Cartera** muestra las deudas iniciales, los nuevos créditos, los abonos y el saldo al cierre. Si una venta se fía en noviembre y se cobra en diciembre, noviembre registra la venta y la deuda. Diciembre registra el abono y la disminución de la deuda sin volver a sumar la venta.
