# Teclado en Ventas y Catálogo — Desarrollo 0.59.0

En **Ventas → Producto**, escribir el nombre o SKU. Las flechas arriba/abajo recorren las sugerencias y la fila resaltada se mantiene visible. **Enter** confirma la opción resaltada; sin usar flechas selecciona la primera coincidencia, conservando la selección y disponibilidad del autocompletado existente. Después pasa a Cantidad, o a Valor vendido en los productos de precio variable.

**Ctrl+J**, solo con el cursor en **Cantidad de Ventas**, agrega una línea a esa misma cuenta y enfoca su Producto. No actúa desde Producto, nombre de cuenta, valor vendido, Compras u otra sección. Reutiliza Agregar venta, con sus bloqueos, pago de la cuenta y máximo de cien líneas. Agregar un borrador no confirma ventas ni descuenta stock o dinero.

Una cuenta nueva enfoca su primer Producto, incluida la cuenta vacía creada automáticamente al entrar en Ventas. El foco se solicita una vez mediante estado transitorio del editor, sin persistirlo en la base ni reclamarlo al guardar o actualizar otra cuenta. Agregar líneas también enfoca su Producto.

En **Catálogo → Ctrl+D → corrección**, el cursor comienza en la búsqueda de Producto/Evento. Al seleccionar, pasa a Cantidad, Nombre o PVP según la corrección; en Eventos pasa al Nombre después de cargar sus componentes. Los campos bloqueados por una solicitud pendiente no reciben foco de edición. Se conserva el ámbito de Ctrl+D exclusivamente en Catálogo y no se anuncia este menú en Compras.

En **Cambio de unidades**, **Enter** ejecuta el mismo flujo que Aplicar ajuste. Un valor inválido conserva el campo para corregirlo; el bloqueo en curso y las solicitudes durables evitan duplicar el ajuste. Los nombres/PVP y los eventos mantienen su revisión y confirmación explícitas.

Sin migración ni modificación del esquema **33**. Desarrollo **0.59.0+105** conserva su almacenamiento independiente; Producción **1.16.0** y su instalación se mantienen. Las pruebas cubren navegación, visibilidad, selección con/sin flechas, foco de nuevas cuentas y líneas, alcance de Ctrl+J al cambiar de pestaña, foco de correcciones y aplicación con Enter. Validación efectiva, paquete y límites en el PR y evidencia privada de `tmp/shortcuts-0590`.
