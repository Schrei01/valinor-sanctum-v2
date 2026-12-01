# Editar compras — Desarrollo 0.57.0

En **Compras → Historial de ingresos**, cada compra registrada ofrece **Editar compra**. Recupera su categoría, cuenta de pago, total pagado y formularios de productos con cantidades, costos declarados, PVP, proveedor y SKU guardados. También admite los ingresos individuales de versiones anteriores. Se pueden añadir o retirar formularios, manteniendo una sola categoría. **Guardar cambios** corrige esa compra; **Cancelar edición** abandona los cambios sin escribirlos. Antes de reemplazar otro formulario con datos se pide confirmar su descarte.

La fecha original del ingreso se conserva. La corrección tiene su propia fecha de registro y una revisión creciente. El historial muestra una sola compra con su última revisión, aun cuando un ingreso individual pase a tener varios productos. No vuelve a registrar íntegramente la compra ni borra sus hechos anteriores.

## Dinero e inventario

- Un cambio de 100.000 a 120.000 en la misma cuenta cobra solo 20.000 adicionales. Un cambio de 100.000 a 90.000 devuelve 10.000 a Caja/Nequi o reduce Inversión en ese importe.
- Cambiar **Pagar desde** devuelve el cargo a la cuenta anterior y cobra el importe corregido a la elegida. La operación completa se confirma o se revierte dentro de una misma transacción. Se exige saldo suficiente en la cuenta resultante y no se permite reducir Inversión por debajo de cero.
- El costo declarado de los productos y el total pagado permanecen independientes. Su diferencia se conserva. El costo de inventario reconcilia con el pago real mediante el reparto entero ya usado por Compras.
- Solo se retiran/reponen las existencias disponibles procedentes de esa compra. Las ventas, consumos de eventos y correcciones de cantidad ya confirmados conservan sus unidades y costos históricos. No se permite dejar la compra por debajo de la cantidad ya consumida de ella ni retirar un producto consumido. El aviso identifica el producto y la cantidad mínima.
- Las existencias remanentes corregidas conservan la prioridad FIFO de la compra original, con una capa nueva fechada en la corrección. No se pueden consumir retroactivamente antes de que exista la corrección. Las diferencias de costo atribuibles a unidades ya consumidas se reconocen en la fecha de corrección.
- Cambiar explícitamente el PVP aplica el nuevo precio al catálogo y agrega su historial. Dejar intacto el PVP histórico no restaura ese precio si el catálogo ya tiene otro posterior. Los cambios de nombre mantienen el comportamiento del formulario existente: seleccionar otro producto o crear uno nuevo cambia su identidad; no renombra automáticamente un artículo consumido.

Los productos agotados siguen ocultos donde corresponde. Pasadía, servicios y eventos conservan sus flujos propios; no reciben mercancía desde esta edición.

## Persistencia, reportes y recuperación

Versión **0.57.0+100**, esquema **32**. La migración agrega solicitudes, revisiones, componentes contables, ajustes de capas y enlaces al historial de precios. Conserva las migraciones publicadas y los datos previos. Antes de migrar una base existente se crea y verifica el respaldo automático.

El recibo original, sus pagos y las ventas existentes permanecen inmutables. Cada corrección guarda antes/después y sus diferencias en documentos nuevos. Las vistas de consulta ofrecen la compra vigente y un historial de variaciones de gasto por producto/categoría. Los reportes de egresos y Tesorería muestran el cargo o devolución en la fecha efectiva de corrección. Una devolución aislada puede producir un egreso negativo en ese rango; no es una venta ni un ingreso comercial nuevo.

Si no se puede confirmar la respuesta, el formulario permanece bloqueado y permite **Reintentar la misma corrección**. Se recupera también al reabrir la app. La solicitud se valida nuevamente contra la revisión, el catálogo, las existencias y la financiación; un cambio intermedio exige revisar, sin aplicar parcialmente la compra. Un reintento confirmado recupera el resultado sin repetir dinero ni stock.

## Verificación y entrega

Las pruebas específicas ejercitan carga histórica, ingresos individuales, adición/retiro de productos, cambios de cuenta, rebajas en Caja e Inversión, FIFO posterior, unidades consumidas, PVP posterior conservado, solicitudes pendientes, pérdida de respuesta, conflictos, rollback y protección de hechos/asientos. Incluyen migración31→32 con comparación de filas y respaldo, y formulario a1120/400 píxeles. Los resultados efectivos de la suite completa, análisis, compilación y CI se registran en el PR y en la evidencia privada de `tmp/purchases-0570`.

Se publica únicamente el portable de Desarrollo para revisión. Se conserva la última Producción **1.14.0**, sin instalar ni modificar su base de Documentos. El PR permanece abierto hasta la conformidad del propietario y el CI completo aprobado.
