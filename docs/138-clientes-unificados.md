# Desarrollo 0.70.0 — Clientes

Clientes reúne las personas que antes se registraban desde Deudores o Membresías. Los deudores existentes aparecen aunque nunca hayan contratado una mensualidad. Se pueden completar sus datos y adquirir una membresía conservando su identidad.

Deudores permite seleccionar clientes existentes, incluso con saldo cero, para consultar su historial o registrar un préstamo o una deuda anterior. Las altas se realizan desde Clientes.

Las unificaciones de personas se preparan por separado sobre una copia mediante tool/merge_client_copy.cjs, con un plan de nombres confirmado y un archivo de auditoría externo al repositorio. La herramienta exige resolver operaciones pendientes y rechaza conflictos entre dos fichas de membresía o dos saldos iniciales. Conserva las fechas, los importes y las descripciones históricas. Combina la base del cálculo de crédito y verifica integridad y relaciones antes de confirmar la copia. La sustitución de la base requiere respaldo y que la edición correspondiente esté cerrada. No se incluyen nombres ni datos privados en el instalador.
