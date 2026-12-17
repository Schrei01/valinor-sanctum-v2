# Producción 1.21.0+122

Incluye los cambios de Desarrollo 0.66.1. Administración abre el [balance financiero mensual](133-balance-mensual.md). Se admite [Datáfono](134-datafono.md) para ventas y abonos, con comisión al retirar dinero. Las deudas generan un aviso durante los últimos 15 días del plazo de 45 días. Cada aviso se puede ocultar hasta el siguiente día de Bogotá.

Guarda los cambios y cierra Producción antes de ejecutar `Valinor-Sanctum-1.21.0-Produccion-Instalar.exe`. La aplicación mantiene `sanctum2.sqlite3` y `legacy-treasury.json` en Documentos. Al abrir una base anterior crea un respaldo y aplica el esquema 35. Las versiones anteriores no pueden abrir el esquema 35.

La preferencia de avisos se guarda en `sanctum2.sqlite3.alerts` junto a la base. El instalador no contiene registros de la tienda.
