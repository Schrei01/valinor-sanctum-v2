# Gastos desde Inversión — Desarrollo 0.58.0

En **Tesorería → Registrar gasto → Pagar desde**, elegir **Inversión**, indicar valor, motivo y observación opcional. Se conservan Arriendo, Aseo, Agua, Energía, Envíos y Otro. Los gastos históricos de Servicios mantienen su clasificación.

Un arriendo de COP 500.000 pagado con dinero del propietario aumenta en COP 500.000 **Inversión por recuperar** y registra ese gasto. Caja, Nequi y Caja mayor conservan sus saldos. El movimiento aparece en el historial de Inversión con su motivo y observación. Las devoluciones posteriores siguen realizándose con **Registrar devolución** desde Caja o Nequi.

El asiento debita Gastos de funcionamiento y acredita la obligación con el propietario. No crea una compra, una venta, stock ni deuda de un cliente. Reportes reconoce el gasto de funcionamiento en el período; los egresos monetarios de Caja/Nequi siguen representando únicamente dinero salido de esas cuentas, sin imputarles un pago hecho por el propietario.

Esquema **33**: `investment_expense_requests` conserva la solicitud y su recuperación; `investment_expenses` conserva importe, motivo y observación inmutables ligados al documento y asiento. Migración aditiva con respaldo automático verificado; no reescribe hechos anteriores ni migraciones publicadas. Se comprueban cuentas contables activas, perfil monetario, valor positivo, capacidad monetaria y cronología de Inversión al preparar y al confirmar. Confirmación y reintentos comparten transacción y resultado; un fallo revierte todos los hechos.

Las pruebas usan bases sintéticas y carpetas privadas de `tmp`. Cubren motivos, impacto exacto en saldos y reportes, recuperación tras cierre, idempotencia, atomicidad, bloqueo de cuenta, cronología, sobreflujo, prueba SQL de asiento y preservación de filas/respaldo al migrar desde 32. La interfaz se ejercita a 1120 y 400 píxeles. Los resultados efectivos de validación y entrega quedan en el PR y la evidencia privada.

Desarrollo **0.58.0+103**, sin publicación nueva de Producción ni modificación de sus datos. El acceso habitual de Desarrollo conserva su base independiente. La integración y una futura Producción requieren conformidad del propietario y CI completo aprobado.
