# QA de Ventas en Desarrollo 0.62.0

Se prueban las ediciones en la pantalla de Ventas y, por separado, sus efectos con el controlador de la app, el almacén real de ventas y una base SQLite sintética. Los importes están en pesos colombianos. Las pruebas no necesitan la base del negocio.

## Fallos reproducidos y corregidos

| Secuencia | Resultado previo | Comportamiento verificado |
| --- | --- | --- |
| Escribir una búsqueda en la tercera línea y quitar la segunda | Desaparecía el texto sin confirmar | La tercera conserva su identificador y su búsqueda. |
| Elegir el segundo resultado con flecha, reemplazar la búsqueda y pulsar Enter | Se conservaba la posición anterior | La nueva búsqueda comienza en el primer resultado. Las flechas permiten cambiarlo. |
| Agotar el primer artículo desde otra cuenta y pulsar Enter | La lista visible difería de la selección interna | Enter usa la disponibilidad actual. Si no hay coincidencias la línea queda sin asignar. |
| Reemplazar «agua» por «snack» y pulsar Tab antes del repintado | Podía seleccionar agua | Tab usa el primer resultado del texto actual. |

Los fallos de selección podían llevar al cajero a confirmar un producto distinto del solicitado. No se observó una salida de inventario provocada únicamente por editar o borrar una línea.

## Conciliación del escenario con SQLite

Se abren cinco cuentas a lo largo de la prueba. La primera tiene un producto de $10.000, un Pasadía intermedio y agua de $3.000. Se quita el Pasadía, se agrega otra línea y se cambian los productos durante un guardado. Se vacía y rellena la segunda cuenta. Se descartan la tercera y la quinta, esta última mientras se guarda. La segunda se cobra primero. La cuarta intenta consumir nueve unidades cuando solo quedan siete.

| Operación | Producto | Agua | Caja | Nequi | Ventas confirmadas |
| --- | ---: | ---: | ---: | ---: | ---: |
| Inicio, borradores y cancelación de la tercera | 10 | 14 | $0 | $0 | 0 |
| Cobro de la segunda y cancelación de la quinta | 10 | 12 | $0 | $6.000 | 1 |
| Cobro de la primera, con el mismo producto en dos líneas | 7 | 11 | $33.000 | $6.000 | 2 |
| Rechazo de la cuarta por falta de unidades | 7 | 11 | $33.000 | $6.000 | 2 |
| Corrección y cobro de la cuarta | 0 | 11 | $103.000 | $6.000 | 3 |
| Reintento de una confirmación ya registrada | 0 | 11 | $103.000 | $6.000 | 3 |

En cada control se comparan las cuentas guardadas, las cantidades del catálogo y de Ventas, las líneas vendidas, las salidas físicas y Tesorería. Al final se verifican integridad y claves externas. El Pasadía retirado no quedó en la venta. El producto agotado dejó de estar disponible.

## Repetición

Desde la raíz del proyecto en PowerShell se pueden repetir los diez casos nuevos y las tres jornadas de 20 personas con esta orden.

```powershell
.\scripts\flutter.ps1 test --no-pub --reporter expanded --dart-define="SANCTUM_WORKSPACE_ROOT=$pwd" test/widgets/sales_edit_keyboard_qa_test.dart test/integration/sales_edit_inventory_qa_test.dart test/integration/business_day_stress_test.dart
```

Las pruebas de interfaz usan la pantalla real y un almacén simulado para controlar el orden de los eventos de teclado. Las jornadas emplean SQLite en archivos temporales y comprueban reapertura, pagos mixtos, deudas, eventos, traslados y reintentos. Los resultados se limitan a los escenarios probados.
