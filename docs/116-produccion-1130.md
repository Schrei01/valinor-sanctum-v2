# Producción 1.13.0

Publica Desarrollo 0.55.0. En **Deudores → Deudas registradas**, la flecha **Ver productos** despliega nombre histórico, cantidad, PVP e importe de los productos de la compra original. Distingue el total de la compra del valor fiado cuando hubo pagos parciales o bono. Las deudas anteriores, préstamos e historia sin detalle lo explican expresamente. [Funcionamiento del detalle](115-deudores-productos-de-la-deuda.md).

Compilación `1.13.0+97` con `SANCTUM_ENV=installed`. Usa `%USERPROFILE%\Documents\sanctum2.sqlite3` y `legacy-treasury.json`; conserva el esquema30. Esta entrega no introduce migraciones ni modifica saldos, productos o inventario por consultar las deudas. Si falta la base, crea Valinor/COP/0 decimales; las bases anteriores compatibles utilizan las migraciones existentes y sus respaldos.

Instalador: `dist/Valinor-Sanctum-1.13.0-Produccion-Instalar.exe`. No incluye bases ni historial privados. El propietario cierra Producción y ejecuta el instalador cuando corresponda; preparar la entrega no instala sobre la operación ni abre su base con escritura. No hace falta copiar la base de Desarrollo.

Se conserva Desarrollo0.55.0+96, su portable, datos y configuración. Los ensayos de candidato y entrega final usan ubicaciones privadas de `tmp`: instalación, arranque vacío, apertura de snapshot, bloqueo al actualizar con la app abierta, reinstalación, reapertura y desinstalación. Se cotejan archivos del paquete, integridad, claves foráneas, filas históricas y conservación de la base y del JSON.

La publicación requiere CI completo aprobado del PR19 actualizado, integración autorizada y reconstrucción desde el commit integrado y aprobado. Etiqueta inmutable `prod-1.13.0`. La limpieza retira únicamente las distribuciones anteriores de Producción después de verificar la entrega. Evidencia privada fuera de Git: `tmp/release-1130`.
