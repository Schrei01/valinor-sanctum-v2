# Confirmar compras — Desarrollo 0.57.1

Al pulsar **Registrar compra**, el formulario se valida y se muestra un diálogo con los productos y sus cantidades, el total pagado y la cuenta elegida en **Pagar desde**.

- **Aceptar** registra la compra con los controles de saldo, catálogo e inventario existentes.
- **Cancelar** cierra el diálogo y permite continuar en el formulario, conservando todos los productos y valores. No se prepara ninguna solicitud, se mueve dinero ni se modifica el inventario.

El guardado de una compra editada usa el mismo diálogo, titulado **Confirmar cambios**. Cancelar tampoco abandona la edición. Las solicitudes pendientes que ya fueron aceptadas conservan sus botones de reintento y su recuperación idempotente; no se pide otra confirmación para recuperar el mismo resultado.

El diálogo admite listas largas mediante desplazamiento, mantiene sus acciones visibles y evita abrir dos confirmaciones simultáneas. Si el formulario cambia de contexto mientras está abierto, no se guarda un contenido distinto del revisado. Las compras nuevas usan la fecha/hora al aceptar; las editadas conservan su fecha original y registran la corrección en su momento.

Versión **0.57.1+101**, esquema **32**, sin migración ni cambios de persistencia adicionales. Se consolida con la edición de compras de 0.57.0 en el PR22, aún pendiente de revisión del propietario. La entrega es portable de Desarrollo y mantiene Producción **1.14.0** y sus datos/configuración separados.

La validación contempla cancelación sin escrituras y con todos los campos intactos, aceptación única, edición, formularios inválidos y presentación a1120/400 píxeles. Las pruebas existentes de Compras siguen verificando cantidades, PVP, medios, compras múltiples y reintentos, ahora pasando por la confirmación. Los resultados efectivos, compilación y CI se registran en el PR y en `tmp/purchases-0571`.
