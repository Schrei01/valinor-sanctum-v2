# Teclado en Compras — Desarrollo 0.61.0

En **Nombre del producto**, escribir nombre o SKU y recorrer las sugerencias con **flechas arriba/abajo**. La opción resaltada se mantiene visible. **Enter** selecciona esa opción; sin flechas conserva la primera coincidencia. Se mantienen filtros, disponibilidad para reponer, proveedor, SKU y PVP anterior. El cursor pasa a **Unidades**, con su contenido seleccionado.

**Ctrl+J**, únicamente desde **Unidades**, **Costo total de las unidades** o **PVP unitario**, agrega otro formulario de producto al final de la compra y enfoca su **Nombre del producto**. Usa el mismo flujo que Agregar producto. Conserva los campos anteriores, categoría común, total pagado y medio de financiación. No requiere terminar el formulario anterior para agregar otro.

El atajo no agrega productos desde Nombre, SKU, Proveedor, Total pagado u otros controles. Se limita a cien formularios y respeta bloqueos durante confirmación, carga o recuperación de solicitudes. Tampoco confirma ni prepara compras. En Ventas se conserva Ctrl+J solo en Cantidad.

Versión **0.61.0+109**, esquema **33** sin migración. El ajuste modifica interacción y foco; conserva cálculos y persistencia. Producción **1.18.0** mantiene sus archivos, instalación y base de Documentos. Pruebas y verificación del portable en el PR y la evidencia privada de `tmp/purchase-keyboard-0610`.
