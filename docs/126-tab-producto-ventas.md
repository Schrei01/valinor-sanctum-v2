# Tab en Producto de Ventas — Desarrollo 0.60.0

Escribir el nombre o SKU de un producto y pulsar **Tab** selecciona el **primer resultado de la lista visible**, aunque las flechas hayan resaltado otro. El cursor pasa a **Cantidad** y selecciona su contenido, o a **Valor vendido** para Bulk y Alquiler. Enter sigue eligiendo el resultado resaltado.

Tab solo cambia la selección desde Producto de Ventas, con resultados visibles y la cuenta habilitada. Sin coincidencias o después de cerrar la lista con Escape, conserva el recorrido habitual de campos. Shift+Tab sigue retrocediendo. Volver a un producto ya elegido y pulsar Tab conserva la línea y su precio. Se reutiliza el callback de selección de RawAutocomplete para conservar nombre, disponibilidad, precio y foco.

Las pruebas de widgets ejercitan Tab real, primer resultado frente al resaltado, precio variable, ausencia de resultados, Shift+Tab, Escape y reentrada a un producto seleccionado. La suite existente verifica Enter, flechas, SKU, cantidades, cuentas, pagos y Ctrl+J. Consultar el PR y la evidencia privada en `tmp/tab-product-0600` para los resultados ejecutados.

Versión **0.60.0+107**, esquema **33** sin migración. Elegir un producto solo modifica el borrador; no confirma una venta, registra pagos ni descuenta inventario. Producción **1.17.0** conserva su instalador, bundle, instalación operativa y base de Documentos. La nueva entrega es de Desarrollo y requiere conformidad antes de integrarse o publicarse en Producción.
