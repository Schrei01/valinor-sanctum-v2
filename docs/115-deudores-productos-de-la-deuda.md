# Productos de la deuda — Desarrollo 0.55.0

En **Deudores**, selecciona una persona y busca **Deudas registradas**. La flecha al lado de cada deuda (**Ver productos**) despliega los productos de aquella compra, con nombre, cantidad, PVP e importe. Vuelve a pulsarla para ocultarlos. Cada deuda se abre de manera independiente y se conserva la paginación de diez registros.

El detalle usa los nombres y precios históricos de la venta confirmada, aunque el producto haya cambiado de nombre, precio o disponibilidad en Catálogo. Las cantidades aparecen una sola vez por producto, incluso si el pago se repartió entre Efectivo, Transferencia y Deudas o incluyó bono. Los abonos posteriores no modifican la compra original.

El **Total de la compra** se distingue del **Valor fiado**: una compra de 25.000 con 10.000 cubiertos al registrar muestra 25.000 de compra y 15.000 fiados. El listado es el recibo completo que originó la deuda, incluidos productos cubiertos al registrar; no atribuye a esos productos una deuda nueva ni significa que todo su importe siga pendiente.

Las deudas anteriores registradas como saldo y los préstamos desde Inversión explican que no tienen productos asociados. Si falta información histórica se indica, sin reconstruir precios a partir del catálogo actual.

Versión `0.55.0+96`, esquema30 sin migración. Se agregan campos de lectura al modelo de deudas y una consulta de los renglones originales de venta; expandir/contraer no escribe datos. Se conservan dinero, deudas, abonos, inventario, compras y ventas, y las etiquetas existentes de Valor fiado/Deuda anterior. La entrega es de Desarrollo para revisión; Producción1.12 y sus datos quedan separados.
