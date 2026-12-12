# Administración y descuentos — Desarrollo 0.62.0

El panel **Administración** solicita una contraseña local. La primera entrada permite crearla y confirmarla; no hay una contraseña compartida ni predeterminada. Salir del panel o suspender la aplicación cierra la sesión administrativa. Desde el panel se puede cambiar la contraseña verificando la anterior.

Los códigos admiten **porcentaje** entero de 1 a 100 o **valor fijo** en la moneda del negocio. Cada código tiene categorías elegibles, fechas opcionales de inicio y vencimiento, límite opcional de usos y estado activo/inactivo. El código se busca sin distinguir mayúsculas/minúsculas. Desactivarlo conserva sus usos anteriores.

Solo se incluyen productos que pertenezcan a las categorías seleccionadas. Los ítems sin categoría, incluida la configuración actual de Mensualidad Élfica, no reciben descuento por estos códigos.

En **Ventas**, escribir el código en la cuenta y pulsar **Aplicar**. Se muestran subtotal, descuento y total neto. Se admite un código por cuenta. **No se permite combinar descuento y bono de membresía**, aunque se pretendan usar en productos distintos de esa cuenta; retirar uno para usar el otro. La selección de categorías del código determina qué consumos reciben descuento; los restantes conservan su importe.

El porcentaje se calcula sobre el subtotal elegible y se redondea una sola vez a la unidad monetaria mínima; el importe se reparte proporcionalmente entre líneas con restos mayores y desempate por orden de pantalla. Un valor fijo superior al consumo elegible se limita a ese consumo. El total no puede ser negativo. Una cuenta totalmente descontada no cobra dinero ni agrega deuda.

Agregar, quitar o cambiar consumos recalcula el descuento e invalida cualquier reparto de pagos que deba revisarse. El uso se consume únicamente al confirmar la venta, dentro de la misma transacción que inventario, cobros y deuda. Preparar una cuenta no reserva un uso. Reintentar una confirmación no vuelve a consumir el código. Antes de confirmar se valida nuevamente vigencia, estado, versión y usos disponibles.

El catálogo conserva su PVP, costo y cantidades. La venta conserva sus importes originales y una instantánea del descuento, con una liquidación interna sin movimiento de Caja/Nequi. Solo el remanente fiado aumenta la deuda; el descuento no es un abono de deudas anteriores. Reportes conserva cantidades y costos y calcula ventas netas después de descuentos.

Incluye la corrección pendiente de **Compras**: Enter en Producto enfoca y selecciona Unidades y permite reemplazarlas escribiendo inmediatamente; Categoría se abre y recorre con flechas y se confirma con Enter.

Versión **0.62.0+111**, esquema **34**. Se aplica una migración nueva con respaldo automático; no se reescriben migraciones publicadas. Producción **1.19.0** conserva su instalador, archivos y base de Documentos. La entrega de Desarrollo y las comprobaciones se documentarán con sus resultados efectivos en el PR.
