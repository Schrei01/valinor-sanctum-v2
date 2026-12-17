# Datáfono en Desarrollo 0.65.0

Al cerrar una venta, elige **Datáfono** o reparte la cuenta entre Efectivo, Transferencia, Datáfono y Deudas. También puedes cobrar una membresía o registrar un abono por Datáfono. El abono reduce la deuda en ese momento. El saldo de Datáfono empieza en cero y solo recibe ventas y abonos.

En **Tesorería → Transferir dinero** selecciona Datáfono como origen y Caja, Nequi o Caja mayor como destino. Escribe el valor bruto que vas a retirar y la comisión en COP o en porcentaje con hasta dos decimales. Introduce 0 si fue gratis. Revisa el neto antes de confirmar. El porcentaje se redondea al peso más cercano con la configuración de Valinor. La operación conserva la comisión efectiva en dinero.

Si cobras $100.000 en noviembre y transfieres $60.000 en diciembre al 3,5 %, quedan $40.000 en Datáfono. El destino recibe $57.900 y los $2.100 de comisión se registran como egreso de diciembre. La venta conserva su valor de noviembre.

- Disponible suma Caja, Nequi y Caja mayor. Potencial incluye también Datáfono y las deudas de los clientes. Total descuenta la inversión pendiente.
- Reportes separa ventas, abonos, saldos, egresos y transferencias. El importe trasladado es bruto y la ruta muestra también el neto cuando hay comisión.
- En Administración, el balance mensual muestra el saldo pendiente, lo retirado y la comisión efectiva sobre lo retirado. El flujo incorpora el neto al retirar. La comisión reduce la ganancia estimada y la autosostenibilidad una vez.

El esquema 35 conserva las compras, las ventas y los borradores anteriores. La transferencia, su comisión y el valor recibido se registran en un único asiento. La migración genera un respaldo al abrir una base existente. Este incremento solo se publica en Desarrollo.
