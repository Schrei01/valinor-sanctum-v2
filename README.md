# Valinor Sanctum 2.0

Los cambios se entregan en ramas `codex/<incremento>` mediante Pull Requests. Antes del merge deben pasar las pruebas completas de GitHub y, para incrementos de la app, el propietario debe revisar Desarrollo. [Flujo Git vigente](docs/90-flujo-git-pull-requests.md).

**Desarrollo actual 0.70.0** reúne el registro de personas en Clientes y permite seleccionar esas mismas personas en Deudores y Ventas. [Funcionamiento y unificación](docs/138-clientes-unificados.md).

**Desarrollo 0.69.0** permite buscar productos por nombre o SKU en Eventos, elegir con flechas y Enter y escribir la cantidad directamente.

**Desarrollo 0.68.0** inicia los repartos nuevos en cero. En Ventas, «Total por asignar» se actualiza al escribir y solo permite guardar el reparto cuando queda en cero. Al editar una división guardada se recuperan los importes anteriores.

**Desarrollo 0.67.1** muestra el aviso de membresía desde tres días antes del vencimiento hasta el día siguiente inclusive, según la fecha de Bogotá. El historial y los avisos de cumpleaños se conservan.

**Desarrollo 0.67.0** admite comisiones de Datáfono con centavos y muestra el saldo exacto en Tesorería. [Detalle y límites](docs/134-datafono.md).

**Desarrollo 0.66.1** permite ocultar cada aviso de deudas, membresías o cumpleaños hasta el día siguiente en Bogotá. La versión 0.66.0 muestra un aviso durante los últimos 15 días del plazo de deuda. Al pulsarlo aparecen las personas y sus fechas límite en orden de vencimiento. La versión 0.65.1 abre el balance financiero al desbloquear Administración. Los códigos de descuento siguen disponibles en la segunda opción. La versión 0.65.0 añade [Datáfono y comisiones](docs/134-datafono.md) para ventas, abonos y transferencias. También incorpora el [balance financiero mensual](docs/133-balance-mensual.md) en Administración desde septiembre de 2025. Incluye comparación mensual, diagnóstico, meta de ganancia, inversión acumulada e inventario al costo y al PVP. Distingue los datos estimados de los registrados y señala meses parciales y en curso. El botón **?** explica cada vista, gráfica, sección y tarjeta del resumen.

**Desarrollo 0.62.0** incorpora Administración con contraseña y códigos de descuento por porcentaje o valor fijo, categorías elegibles, vigencia y usos opcionales. Ventas aplica un código por cuenta, sin combinarlo con el bono, y conserva el descuento en los reportes. También corrige la escritura inmediata en Unidades y las flechas/Enter de Categoría en Compras. [Funcionamiento](docs/130-administracion-descuentos.md).

**Desarrollo 0.58.0** permite registrar gastos de Tesorería desde **Inversión**: aumenta lo pendiente por recuperar y reconoce el gasto sin descontar Caja/Nequi. [Funcionamiento y alcance](docs/122-gastos-desde-inversion.md).

**Desarrollo 0.57.1** pide confirmar la compra antes de guardarla: **Aceptar** registra y **Cancelar** conserva el formulario para seguir editándolo. [Confirmación](docs/120-confirmar-compras.md). Conserva **Editar compra** en el historial: recupera los datos guardados y corrige esa misma compra, ajustando inventario, dinero e Inversión. Permite cambiar la cuenta de pago y conserva los costos de las ventas anteriores. [Funcionamiento y límites](docs/119-editar-compras.md).

**Desarrollo 0.56.0** aplica las reglas de crédito: bloqueo hasta saldo cero tras alcanzar COP 250.000 o completar 45 días con deuda continua; permite la compra que cruza el tope y avisa con ventana central y alarma sonora. Las deudas existentes inician el plazo el 01/12/2026. [Reglas y alcance](docs/117-reglas-credito-deudores.md). Conserva el cambio de 0.55.0, que agrega **Ver productos** junto a cada deuda registrada, con los productos y precios históricos de la compra y su valor fiado. [Detalle](docs/115-deudores-productos-de-la-deuda.md). Conserva el cambio de 0.54.0, que amplía **Membresías → Editar datos** con nombre y fecha de inicio, recalcula el vencimiento a un mes y conserva el bono. [Detalle](docs/113-membresias-editar-datos.md). Conserva el cambio de 0.53.0 en Compras: mantiene el PVP anterior al cambiar costo o cantidad y respeta la edición manual. [Detalle](docs/112-compras-conservar-pvp-anterior.md). Conserva el cambio de 0.52.0, que muestra en Ventas la deuda al registrar: saldo actual de la persona más el nuevo fiado. [Detalle](docs/110-ventas-deuda-resultante.md). Conserva la función que avisa los cumpleaños con siete días de antelación, incluso sin membresía activa, mediante franja superior y tarjeta personal. [Detalle](docs/108-avisos-cumpleanos.md). Conserva el selector que permite elegir el mes de nacimiento por nombre, con precarga del guardado y opción Sin especificar. [Detalle](docs/107-mes-nacimiento-lista.md). Conserva el cambio que sustituye los beneficios de la Mensualidad Élfica por un **bono de COP30.000** para consumir durante su período. En Ventas, asocia la persona y marca **Usar bono** en las líneas elegidas; el excedente conserva el pago normal o dividido. La mensualidad mantiene COP109.000, mes calendario, acceso ilimitado, inscripción/renovación con pagos parciales o deuda, correo/cumpleaños y avisos. [Funcionamiento y validación](docs/103-membresias-bono-tienda.md). Conserva el historial de **Deuda anterior** de 0.48. [Guía](docs/102-deudores-deuda-anterior.md). El diseño previo de boosters queda solo como [antecedente histórico](docs/101-membresias-elficas.md). La revisión 0.49.1 conserva las líneas sin cambios al recalcular el bono y corrige el fallo detectado por la suite completa de GitHub. [Corrección de CI](docs/104-correccion-ci-lineas-bono.md). La 0.49.2 separa el selector de persona existente y el nombre en el registro de Membresías. [Ajuste visual](docs/105-espacio-registro-membresias.md).

**Incrementos anteriores:** gastos gastos de **Agua, Energía y Envíos**, y amplía el menú de correcciones de Catálogo para nombre/PVP de productos y edición de Eventos con revisión de diferencias. [Guía y validación](docs/99-correcciones-catalogo-y-gastos.md). Conserva **Alquiler** por importe positivo en Ventas, con el mismo pago de la cuenta y sin inventario. [Guía y validación](docs/98-alquiler-valor-variable.md). Conserva Bulk Magic, Bulk Pokémon y Bulk Yu-Gi-Oh! con **Valor vendido** en la misma cuenta de Ventas. No cuenta cartas ni descuenta inventario; conserva pagos, deudas y división de la cuenta. [Guía y validación](docs/96-bulk-valor-variable.md). Conserva Compras: permite varios productos por compra, con un total pagado y medio comunes, una sola categoría y costos por producto conservados. Muestra la diferencia entre el total pagado y los costos. Cada formulario conserva el PVP sugerido y **Usar valor**. [Funcionamiento y validación](docs/95-compras-varios-productos.md). Conserva la mejora de Reportes: agrupa los ítems vendidos de Reportes por producto y medio de pago, suma cantidades e importes y los ordena alfabéticamente, con 10 grupos por página. [Detalle y validación](docs/94-reportes-items-agrupados.md). Conserva la cuenta inicial y el total de cuentas abiertas: abre una cuenta vacía al iniciar o entrar a Ventas cuando no hay ninguna y muestra el total de cuentas abiertas arriba a la derecha. [Detalle](docs/92-ventas-cuenta-inicial-y-total.md). Conserva la mejora que coloca el importe debajo del título en todas las tarjetas de Tesorería. [Distribución y validación](docs/89-tarjetas-tesoreria-verticales.md). Conserva en Tesorería Total disponible (Caja + Nequi + Caja mayor), Total potencial (Disponible + Deudas + Datáfono) y Total (Potencial − Inversión). [Detalle](docs/87-totales-tesoreria.md). Incluye la [corrección de los casos extremos detectados por CI](docs/88-correccion-ci-totales.md). La 0.39.0 agrega **Usar valor** junto al PVP anterior en Compras y retira **Usar sugerido**. El precio recuperado se conserva al cambiar costo o unidades. [Detalle y validación](docs/86-compras-usar-pvp-anterior.md). Conserva el espacio de Registrar préstamo en Deudores y el inicio maximizado. [Inicio maximizado](docs/82-inicio-maximizado.md). Incluye los préstamos desde Inversión de la 0.38.0: aumentan la deuda del cliente y la inversión por recuperar sin mover Caja/Nequi ni registrar una venta. [Detalle](docs/81-prestamos-inversion-038.md).
El costo fijo de Eventos financiado por Inversión se suma al saldo pendiente de recuperar y puede devolverse desde Caja o
Nequi. Los premios consumidos no duplican la inversión. **Ver historial** reúne
los movimientos anteriores y actuales sin un bloque adicional. Abre **Iniciar
Valinor Sanctum.cmd**; usa la base de desarrollo existente, con respaldo al migrar
al esquema 35. Producción 1.23.0 usa Documentos y el esquema 35.
[Descuentos y teclado en Producción 1.20.0](docs/132-produccion-1200.md).
[Funcionamiento de inversión](docs/68-inversion-por-recuperar.md). Tesorería ya no muestra Pagos a proveedores; las devoluciones de inversión usan Registrar devolución. [Ajuste 0.32.1](docs/69-tesoreria-sin-proveedores.md).

Se conserva la última versión de cada edición. Publicar Producción mantiene la
última de Desarrollo; una nueva de Desarrollo puede retirar las anteriores de
Desarrollo. La mejora de [deudores visibles y total](docs/67-deudores-visibles-desarrollo.md)
de la 0.31 sigue incluida.

Repositorio independiente para la nueva aplicación de gestión comercial de Valinor.

**Estado: inventario inicial vendible, catálogo con existencias, compras de contado y ventas de mostrador (Producción 1.8.0/v27; Desarrollo 0.46.0/v27).** La carga inicial verificada deja productos y cantidades disponibles en **Ventas**, en un espacio limpio que conserva aparte las pruebas anteriores. **Catálogo** muestra eventos activos y productos físicos con unidades, con filtros de **Categoría**, **Proveedor** y nombre o SKU; **Todos los productos** limpia los criterios. Sus columnas son **Producto, PVP, Unidades y Proveedor**, según el [ajuste 0.9.1](docs/28-proveedor-catalogo.md). No crea productos; su menú de correcciones permite ajustar nombre y PVP de Comestibles/Artículos y editar Eventos conservando el historial. Los eventos pueden desactivarse conservando sus registros. Los agotados permanecen guardados para reponerlos desde **Compras**, donde se ingresa el costo total de las unidades, cantidad, PVP, proveedor, categoría Comestible o Artículo y SKU opcional. Se sugiere un PVP unitario de total/cantidad/0,65, editable incluso por debajo de la sugerencia, y se muestra el PVP anterior. El precio elegido aplica a todas las existencias y sus cambios quedan guardados. Al seleccionar un producto se completan SKU, categoría, PVP y proveedor; el costo total de la nueva compra se ingresa expresamente. Consulta [Compras por costo total e historial de PVP](docs/50-compras-total-historial-pvp.md). **Registrar compra** guarda juntos los productos de una misma categoría, sus existencias y el total pagado desde Efectivo, Nequi o Inversión, conservando los costos escritos y la diferencia. **Ventas** conserva varias cuentas con varias líneas y pago junto al total de la cuenta: Efectivo, Transferencia o Deudas. Transferencia usa la misma cuenta de Nequi; el nombre aparece en selección, resumen e historial de Ventas. Registrar venta confirma entrega y cobro juntos. En **Cuenta**, busca o elige una persona registrada en **Deudores** antes de elegir los pagos. Su nombre llena la cuenta y queda vinculado a ella. Para fiar, elige **Deudas** en el total o en la división de la cuenta; los productos vendidos se descuentan del inventario y el valor fiado queda por cobrar a su nombre. Puedes dividir el total entre pagos y deuda. **Deudores** reemplaza Cobros: registra personas, deuda anterior y abonos parciales o totales por Efectivo o Transferencia, actualizando deuda y caja juntos. Consulta [Deudores 0.16.0](docs/39-deudores.md). **Tesorería** reemplaza Pagos con Caja, Nequi, Caja mayor, Deudas de clientes y movimientos por cuenta. En Desarrollo, Total disponible suma Caja + Nequi + Caja mayor; Total potencial añade las Deudas y Total resta la Inversión por recuperar. **Registrar gasto** descuenta Caja o Nequi por motivo; **Transferir dinero** mueve fondos entre cuentas, incluyendo Caja mayor, con saldo suficiente y recuperación de reintentos. Consulta [gastos y transferencias](docs/32-gastos-transferencias.md) y [el alcance de Tesorería](docs/29-tesoreria.md). **Eventos** crea pasadías, torneos o ligas con categoría Evento, PVP manual y PU calculado. Permite varios productos y costo fijo desde Caja, Nequi o Inversión; exige mínimo positivo cuando hay costos o productos. Crear descuenta una sola vez los insumos y el costo fijo. Las inscripciones se venden desde Ventas sin stock propio ni costos repetidos. [Guía de Eventos 0.15.0](docs/38-eventos-operativos.md). **Reportes** presenta un comprobante compacto con saldos iniciales/finales de Caja y Nequi, ingresos por ventas a Caja y Nequi/Transferencia, ventas a Deudas, Total vendido y egresos de Caja/Nequi con su total. Incluye las transferencias entre cuentas del rango, agrupadas por origen/destino con cantidad de movimientos y total trasladado, separadas de ventas y egresos. Suma las formas de pago registradas en ventas confirmadas, sin duplicar abonos ni transferencias internas. Abre sin fecha inicial y espera a que se elija; la fecha final predeterminada es la fecha y hora actuales de Bogotá. Cada selector abre primero la fecha y luego la hora AM/PM. Debajo del comprobante muestra los ítems vendidos del rango, agrupados por nombre y medio de pago, con cantidades e importes sumados y orden alfabético. Incluye ventas antiguas y nuevas, de a 10 grupos por página. Todos los campos de importes y cantidades separan miles con punto al escribir, conservando la coma decimal en perfiles que la admiten. [Fechas, listado y formato de números 0.22.0](docs/51-reportes-items-numeros.md). Las ventas antiguas se calculan por cantidad × PVP archivado, identificadas como estimadas. Cuando faltan productos o precios, los valores calculables se marcan parciales y se indican los registros Sin información. [Transferencias en el reporte compacto 0.20.1](docs/49-transferencias-reporte.md). Arqueo sigue pendiente. La edición instalable se describe más abajo.

**Ventas** ofrece productos activos con unidades, muestra sus existencias en las sugerencias y mantiene los servicios/eventos ilimitados. Los agotados no se ofrecen; la lista completa es desplazable. [Existencias 0.26.1](docs/58-ventas-existencias.md).

**Valinor** se configura automáticamente al crear una base vacía y abre Ventas. El logo del barco y las montañas identifica la interfaz y el icono nativo de Windows. [Inicio y marca 0.25.0](docs/56-inicio-valinor-identidad.md).

**Reportes** incorpora el saldo por deudor y su total al cierre seleccionado, junto a las transferencias; las notas explicativas quedan al final. Los totales de los módulos comparten estilo y tipografía. [Detalle 0.24.0](docs/55-reporte-deudores-totales.md).

**Catálogo** muestra el estimado total de existencias físicas a PVP, independiente de búsqueda, filtros y paginación. Solo **Pasadía** es un servicio ilimitado fuera de Compras: conserva su precio e historial y sus ventas registran las cantidades en Reportes. [Guía 0.23.0](docs/53-catalogo-ajustes-pasadia.md).

La [apertura de inventario 0.9.0](docs/27-inventario-inicial.md) usa la copia ajustada con categoría/proveedor, con costos cero confirmados, conversión monetaria exacta y conciliación. Es una apertura de Inventario contra Patrimonio: no crea compras, deudas ni pagos. La [apertura financiera 0.11.0](docs/30-apertura-tesoreria.md) incorpora los saldos de Caja, Nequi, Caja mayor y cartera anterior desde la misma copia verificada. Desde 0.18.0, la conversión conserva las ocho tablas originales completas y permite consultar saldos anteriores desde Reportes sin volver a mover dinero. Las ventas antiguas se archivan con sus datos originales, sin inventar precios/costos que no guardaban. [Conversión de la base](docs/44-conversion-base.md). Los perfiles, el selector local y el JSON de origen quedan privados en `data`, fuera de Git y ZIP. La [consulta separada de 0.8.0](docs/26-inventario-copia.md) sigue disponible para perfiles con un snapshot local. No hay sincronización con el POS original.

Consulta [el incremento 07 y sus verificaciones](docs/23-incremento-07.md), [su contrato](docs/22-contrato-incremento-07.md), [el nuevo formulario de Compras](docs/images/stock-intake.png) y [la pantalla de Ventas](docs/images/quick-sales.png). Ambas imágenes usan datos sintéticos. Los incrementos anteriores conservan sus cortes históricos.

El ajuste 0.7.2 se describe en [Filtros del catálogo](docs/25-filtros-catalogo.md), con [lista de categorías](docs/images/catalog-category-options.png) y [productos filtrados](docs/images/catalog-filtered.png). Son vistas de pruebas con datos sintéticos. La entrega 0.7.1 se conserva como antecedente en [Catálogo de consulta](docs/24-catalogo-consulta.md).

La **edición de Producción 1.23.0** se instala con `dist/Valinor-Sanctum-1.23.0-Produccion-Instalar.exe`. Se identifica como **Producción** en ventana, interfaz y accesos; usa `%USERPROFILE%\Documents\sanctum2.sqlite3` y `legacy-treasury.json`. Incluye flechas y Enter en Producto de Compras, Ctrl+J desde Unidades/Costo/PVP y los atajos anteriores de Ventas. Si falta la base, crea Valinor/COP/0 decimales; si existe, conserva sus datos y usa el esquema 35, aplicando migraciones pendientes con respaldo previo si fuera anterior. Instalación, actualización y desinstalación conservan base e historial. El paquete no incluye datos privados. [Producción 1.23.0, actualización y verificaciones](docs/137-produccion-1230.md).

La **edición de desarrollo portable 0.66.1** está en `dist/ValinorSanctum2` y en `dist/valinor-sanctum-2-0.66.1-development-windows-x64.zip`. **Iniciar Valinor Sanctum.cmd** abre esta edición y usa la base `data/development/valinor/sanctum2.sqlite3`, seleccionada por `data/development/active-workspace.json`. Conserva DLL y carpeta data junto al ejecutable; el ZIP no incluye la base. [Confirmación de compras](docs/120-confirmar-compras.md).

En **Eventos**, **Pagar costo fijo desde** permite elegir **Inversión** además de Caja y Nequi. El costo fijo pagado personalmente aumenta Inversión por recuperar; los premios consumen existencias sin aumentar otra vez esa deuda. [Eventos con inversión 0.33.0](docs/70-eventos-inversion.md).

La **forma de pago** se elige junto al total y aplica a toda la cuenta. **Dividir cuenta** reparte el total entre Efectivo, Transferencia y Deudas, usando la persona del encabezado. Al guardar bloquea el selector con **Pago dividido**. **Editar división** revisa los importes; **Volver a pago único** limpia el reparto y pide elegir un medio. Si cambia el consumo, hay que revisar la división antes de registrar, incluso tras reabrir. Reportes e historial conservan los importes por medio y los productos se entregan una sola vez. [Pago por cuenta 0.30.0](docs/64-pago-por-cuenta.md).

Ambas ediciones conservan sus datos en ubicaciones distintas. Desarrollo portable 0.67.1 mantiene su base independiente en el esquema 35. Producción 1.23.0 usa Documentos y conserva el esquema 35 y los ingresos pendientes; las bases anteriores se migran con respaldo previo. Los ejecutables anteriores no pueden abrir bases de versiones más nuevas. El original permanece solo lectura y no comparte base con esta app.

Si aparece `database v10 is newer than supported v9` u otro aviso de base más nueva, se ha abierto un bundle antiguo. Cierra esa ventana y abre el acceso de la edición correspondiente: Producción instalada o Desarrollo desde la raíz. No borres ni reinicies la base para resolver un ejecutable antiguo.

## Separación de proyectos

| Proyecto | Ruta | Tratamiento |
|---|---|---|
| POS original | `C:\proyectos\valinor_ludoteca` | Solo lectura; continúa operando sin cambios |
| Valinor Sanctum 2.0 | `C:\proyectos\valinor_sanctum_2` | Nuevo repositorio Git; ubicación confirmada por el propietario |

La auditoría se hizo sobre el código del original, revisión `b94861326bcd9936a9515c104897703cb4f65347`, el 18 de octubre de 2026, fecha local de Bogotá. No se abrió ninguna base productiva ni se ejecutaron migraciones o la aplicación original.

## Documentación de este incremento

1. [Diagnóstico técnico, alcance y reutilización](docs/01-diagnostico.md).
2. [Auditoría del esquema, migraciones y persistencia](docs/02-auditoria-datos.md).
3. [Auditoría funcional de la operación](docs/03-auditoria-operacion.md).
4. [Arquitectura propuesta y aislamiento](docs/04-arquitectura.md).
5. [Modelo financiero y esquema preliminar de datos](docs/05-modelo-financiero.md).
6. [Preguntas de negocio, métricas y recomendaciones](docs/06-matriz-negocio.md).
7. [Compatibilidad e importación futura](docs/07-migracion.md).
8. [Prioridades, pruebas y criterios de aceptación](docs/08-plan-validacion.md).
9. [Evidencia y límites de la verificación](docs/09-verificacion.md).
10. [Fundación implementada y verificaciones del corte anterior](docs/10-incremento-01.md).
11. [Toolchain instalado, ejecutable Windows y paquete completo](docs/11-validacion-windows.md).
12. [Contrato del incremento de catálogo y recepción](docs/12-contrato-incremento-02.md).
13. [Catálogo, compras a crédito y validación 0.2.0](docs/13-incremento-02.md).
14. [Contrato de cuentas abiertas y ventas a crédito 0.3.0](docs/14-contrato-incremento-03.md).
15. [Cuentas abiertas, ventas a crédito y validación 0.3.0](docs/15-incremento-03.md).
16. [Contrato de cobros y abonos 0.4.0](docs/16-contrato-incremento-04.md).
17. [Cobros, saldos y validación 0.4.0](docs/17-incremento-04.md).
18. [Contrato de pagos a proveedores 0.5.0](docs/18-contrato-incremento-05.md).
19. [Pagos a proveedores y validación 0.5.0](docs/19-incremento-05.md).
20. [Contrato de ventas de mostrador 0.6.1](docs/20-contrato-incremento-06.md).
21. [Mostrador y validación 0.6.1](docs/21-incremento-06.md).
22. [Contrato de compras de contado e ingreso al catálogo](docs/22-contrato-incremento-07.md).
23. [Compras, historial de ingresos y validación 0.7.0](docs/23-incremento-07.md).
24. [Catálogo de consulta y validación 0.7.1](docs/24-catalogo-consulta.md).
25. [Filtros combinados del catálogo 0.7.2](docs/25-filtros-catalogo.md).
26. [Consulta separada de inventario 0.8.0](docs/26-inventario-copia.md).
27. [Inventario inicial disponible para vender 0.9.0](docs/27-inventario-inicial.md).
28. [Columna Proveedor en Catálogo 0.9.1](docs/28-proveedor-catalogo.md).
29. [Tesorería, saldos y movimientos 0.10.0](docs/29-tesoreria.md).
30. [Saldos e historial de la copia en Tesorería 0.11.0](docs/30-apertura-tesoreria.md).
31. [Autocompletar productos en Compras 0.11.1](docs/31-autocompletar-compras.md).
32. [Gastos y transferencias en Tesorería 0.12.0](docs/32-gastos-transferencias.md).
33. [Ventas con Deudas y Transferencia en Compras 0.13.0](docs/33-ventas-deudas.md).
34. [Transferencia en Compras 0.13.1 — alcance sustituido por 0.13.2](docs/34-transferencia-compras.md).
35. [Nombres de pago: Nequi en Compras y Transferencia en Ventas 0.13.2](docs/35-nombres-pago-ventas.md).
36. [Eventos vacío y categorías de Compras 0.14.0](docs/36-eventos.md).
37. [Requerimientos de la sección Eventos: acuerdos y pendientes](docs/37-requerimientos-eventos.md).
38. [Eventos operativos: creación, costos e inscripciones 0.15.0](docs/38-eventos-operativos.md).
39. [Deudores: personas, ventas fiadas y abonos 0.16.0](docs/39-deudores.md).
40. [Reportes: saldos, ventas, costos y gráficas 0.17.0](docs/40-reportes.md).
41. [Fecha y hora de Reportes 0.17.1](docs/41-horarios-reportes.md).
42. [Reportes básicos: Caja y Nequi, fecha y hora AM/PM 0.17.2](docs/42-reportes-basicos.md).
43. [Limpieza automática de entregas anteriores](docs/43-retencion-entregas.md).
44. [Conversión compatible e historial completo de saldos 0.18.0](docs/44-conversion-base.md).
45. [Menú simplificado y COP con 0 decimales 0.18.1](docs/45-menu-simplificado.md).
46. [Ventas por medio de pago en Reportes 0.19.0](docs/46-reportes-ventas.md).
47. [Ventas antiguas y nuevas en el rango 0.19.1](docs/47-ventas-historicas-rango.md).
48. [Reporte compacto con egresos 0.20.0](docs/48-reporte-compacto-egresos.md).
49. [Transferencias entre cuentas en Reportes 0.20.1](docs/49-transferencias-reporte.md).
50. [Compras por costo total e historial de PVP 0.21.0](docs/50-compras-total-historial-pvp.md).
51. [Reportes: fechas iniciales, ítems paginados y números con miles 0.22.0](docs/51-reportes-items-numeros.md).
52. [Orden del formulario de Compras y apertura condicional 0.22.1](docs/52-orden-compras.md).
53. [Estimado de catálogo y Pasadía ilimitado 0.23.0](docs/53-catalogo-ajustes-pasadia.md).
54. [SDK de GitHub Actions y asignación de cartera de ejemplo 0.23.1](docs/54-ci-cartera-ejemplo.md).
55. [Deudores al cierre y totales uniformes 0.24.0](docs/55-reporte-deudores-totales.md).
56. [Inicio automático y logo de Valinor 0.25.0](docs/56-inicio-valinor-identidad.md).
57. [Personas de Deudores en las cuentas de Ventas 0.26.0](docs/57-ventas-cuentas-deudores.md).
58. [Existencias en el selector de Ventas 0.26.1](docs/58-ventas-existencias.md).
59. [Pruebas de jornada comercial: cuentas, pagos, deudas y navegación](docs/59-pruebas-jornada-comercial.md).
60. [Instalador Windows y base en Documentos 0.27.0](docs/60-instalador-windows.md).
61. [Edición de desarrollo portable 0.27.0](docs/61-desarrollo-027.md).
62. [Pagos divididos por línea de Ventas 0.28.0](docs/62-pagos-divididos.md).
63. [Dividir el total de la cuenta 0.29.0](docs/63-dividir-cuenta.md).
64. [Forma de pago junto al total de la cuenta 0.30.0](docs/64-pago-por-cuenta.md).
65. [Preparación de una base compatible para revisión en desarrollo](docs/65-preparacion-produccion.md).
66. [Producción 1.0.0 y desarrollo 0.30.0 conservado](docs/66-produccion-1.0.md).

## Decisiones aprobadas

- Conservar Flutter Desktop y SQLite, con Windows como primer destino y operación offline.
- Construir módulos de presentación, aplicación, dominio y persistencia, manteniendo Provider como opción inicial de inyección y estado de interfaz.
- Confirmar cada operación comercial y sus efectos financieros/inventario en una sola transacción; manejar dinero en enteros y conservar precios y costos históricos.
- Usar un libro financiero interno de asientos balanceados, generado automáticamente, para distinguir ventas, cobros, compras, gastos, transferencias y capital.
- Proponer FIFO por capas para valoración de productos; aprobar esta política antes de implementarla y mostrar por separado los costos desconocidos.
- Persistir cuentas abiertas. La prioridad del MVP es registrar venta y cobro inmediato desde una única pantalla llamada Ventas; se retiró el acceso al formulario anterior.
- Compras registra mercancía pagada de contado y su salida de Efectivo/Nequi, creando el producto desde el mismo formulario. No exige un recorrido de crédito ni un pago posterior.
- Crear almacenamiento e identificadores exclusivos para 2.0; inicialización vacía y saldos iniciales declarados por el usuario.
- Mantener objetivos y umbrales de negocio configurables, sin cifras de ventas, salarios o beneficios preestablecidas.

El propietario aprobó el diseño el 18 de octubre de 2026. El desarrollo usa datos sintéticos y bases exclusivas dentro del repositorio. La edición de producción fue autorizada el 28/10/2026 y se entrega con instalador y comprobaciones aisladas; su instalación operativa se hace desde ese ejecutable. No existe sincronización con el POS original.

## Ejecutar las verificaciones

El SDK portable y sus cachés están en .tooling, ignorados por Git. Los scripts restauran el entorno del proceso y no cambian PATH global.

~~~powershell
./scripts/flutter.ps1 pub get --enforce-lockfile
./scripts/flutter.ps1 analyze
./scripts/flutter.ps1 test --reporter expanded
./scripts/dart.ps1 run tool/verify_sales_flow.dart
./scripts/dart.ps1 run tool/verify_collections_flow.dart
./scripts/dart.ps1 run tool/verify_supplier_payments_flow.dart
./scripts/dart.ps1 run tool/verify_quick_sales_flow.dart
./scripts/dart.ps1 run tool/verify_stock_intake_flow.dart
./scripts/flutter.ps1 run -d windows
./scripts/flutter.ps1 build windows --release --no-pub --dart-define=SANCTUM_ENV=installed
./scripts/package-windows.ps1 -Edition Installed
./scripts/build-installer.ps1
~~~

El empaquetador publica cada edición por separado: Producción en `dist/ValinorSanctum2-Produccion` y Desarrollo en `dist/ValinorSanctum2`. Para republicar el ZIP productivo: `./scripts/publish-local-bundle.ps1 -ArchivePath dist/valinor-sanctum-2-1.0.0-production-windows-x64.zip -Edition Installed`. La limpieza se limita a esa edición y protege Desarrollo 0.30.0. Hay que cerrar la copia de la edición que se actualiza; la otra puede permanecer abierta. Conserva temporalmente el bundle anterior para rollback. Para revisar sin borrar: `./scripts/clean-old-distributions.ps1 -Edition Installed -DryRun`. La distribución de desarrollo 0.30.0 queda congelada; no recompilar ni publicar sobre su carpeta para esta entrega.

Resultados 0.11.0: 500 pruebas aprobadas y tres omitidas por permisos de enlaces del host. Incluyen apertura financiera, reintentos, precisión, historial y conservación de registros; análisis limpio y formato de 121 Dart sin cambios. Esquema v9 aditivo con respaldo previo y migraciones v1–v8 intactas.

Actualización 0.11.1: autocompletado de Compras también desde la apertura de inventario, con datos editables y limpieza al cambiar de producto. 50 pruebas específicas aprobadas, análisis limpio y seis Dart modificados con formato limpio. Esquema v9 sin cambios.

Actualización 0.13.0: Ventas permite líneas en Deudas a nombre del cliente y cuentas mixtas; Compras presenta Transferencia como alias local de Nequi. 601 pruebas aprobadas, tres omitidas por enlaces del host, análisis y formato limpios. Esquema v11 con respaldo previo y conservación verificada de datos, saldos e inventario. La verificación y sus límites se registran en [la entrega 0.13.0](docs/33-ventas-deudas.md).

Corrección 0.13.1: el historial y los avisos de Compras también muestran Transferencia. Se conserva Nequi en los registros guardados y en las demás secciones; [ver alcance y validación](docs/34-transferencia-compras.md).

Corrección 0.13.2: Nequi permanece en Compras y Transferencia se muestra en Ventas (opciones, resumen e historial), usando la misma cuenta y conservando los registros. Esta aclaración sustituye el alcance de 0.13.0/0.13.1; [ver detalle](docs/35-nombres-pago-ventas.md).

Actualización 0.14.0: Compras deja de ofrecer Evento como categoría y Eventos tiene su propia sección vacía, antes de Sistema. Se conservan categorías, productos e historial existentes; [ver detalle](docs/36-eventos.md).
