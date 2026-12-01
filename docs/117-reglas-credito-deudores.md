# Reglas de crédito — Desarrollo 0.56.0

Una persona habilitada que deba menos de COP 250.000 puede registrar una compra o préstamo que lleve su deuda a ese importe o lo supere. Esa operación se permite; las siguientes operaciones que aumenten su deuda quedan bloqueadas hasta que su saldo llegue a cero. Bajar de 250.000 mediante abonos parciales no habilita el crédito.

También se bloquean nuevas deudas al completar 45 días calendario de Bogotá con deuda continua. Los abonos y fiados posteriores no reinician el plazo. Al quedar en cero se limpian ambos bloqueos; el siguiente fiado inicia un nuevo período.

Por decisión del propietario, las deudas existentes al aplicar la migración comienzan el **1 de diciembre de 2026**, independientemente de sus fechas históricas. Su primer bloqueo por antigüedad será el **15 de enero de 2027 a las 00:00 de Bogotá** si no se han cancelado. Si el saldo existente ya alcanza 250.000, el bloqueo por importe es inmediato. Las fechas originales y los movimientos anteriores permanecen intactos. Para las nuevas deudas se usa el día en que se confirma la operación, sin adelantar o retrasar el plazo mediante fechas de negocio retroactivas.

El control se realiza dentro de la transacción, tanto al preparar como al confirmar Ventas (incluida la división de pagos y mensualidades), préstamos desde Inversión y altas/asignaciones adicionales de deuda a una persona existente. El registro inicial de una persona puede reconocer su deuda anterior; esta también inicia el período y puede bloquear los siguientes fiados. Se permite seguir abonando y comprar sin adquirir deuda. La parte pagada con efectivo, transferencia o bono de membresía no es nuevo fiado ni provoca por sí sola el bloqueo por importe. El bloqueo no se evita cambiando el estado activo de la persona, cerrando/reabriendo la app ni usando otra cuenta de Ventas.

Cuando se intenta fiar estando bloqueado, aparece una ventana centrada con una o ambas causas y la condición de pagar toda la deuda. Se solicita una alarma al sistema de audio de Windows. Una preparación rechazada conserva la cuenta editable; si el bloqueo ocurrió entre preparación y confirmación, se conserva el mecanismo **Corregir cuenta** para liberar la solicitud y cambiar el pago sin duplicar movimientos. Las solicitudes de préstamos pendientes pueden descartarse como antes. Un reintento de una operación ya confirmada recupera su resultado sin aplicar nuevamente deuda ni inventario.

## Persistencia y entrega

Versión **0.56.0+98**, esquema **31**, migración nueva con respaldo verificado automático desde el esquema anterior. Agrega `credit_policy_start` (fecha de inicio y punto de corte de comandos) y `credit_policy_baselines` (saldo inicial por persona); ambas tablas quedan inmutables después de sembrarlas. El bloqueo se reconstruye desde esa base y los cargos/abonos confirmados posteriores, ordenados por registro. La reconciliación contra el saldo actual debe coincidir antes de permitir nuevo fiado. No se modifican migraciones publicadas ni movimientos históricos.

Producción **1.13.0**, su instalador, base, configuración y ventana se conservan separados. Este incremento se entrega únicamente en Desarrollo, mediante PR hacia `main`; no autoriza su integración ni una versión nueva de Producción.

La validación se registra en la entrega y en el PR: reglas de dominio, transacciones reales SQLite, migración con preservación de todas las tablas previas, alarmas y ventana a dos anchos, regresiones completas, análisis y compilación Windows. Los ensayos y registros privados se guardan en `tmp/credit-0560`; nunca se publican datos de personas reales.
