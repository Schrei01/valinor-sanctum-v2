# Producción 1.18.0

Publica Desarrollo **0.60.0** con [selección de Producto mediante Tab](126-tab-producto-ventas.md). Tab desde Producto de Ventas elige el primer resultado visible y enfoca Cantidad, o Valor vendido para los ítems variables. Enter conserva el resultado resaltado. Shift+Tab, búsquedas sin coincidencias, listas cerradas con Escape y productos ya seleccionados conservan su navegación y datos. Elegir un producto solo modifica el borrador.

Compilación **1.18.0+108**, `SANCTUM_ENV=installed`, esquema **33** sin migración nueva. Lee `%USERPROFILE%\Documents\sanctum2.sqlite3` y `legacy-treasury.json`. Una base en33 conserva hechos y esquema; una anterior aplica las migraciones pendientes con respaldo automático verificado. Si falta la base, configura Valinor/COP/0 decimales. No reemplaza la base con datos de Desarrollo.

Instalador: `dist/Valinor-Sanctum-1.18.0-Produccion-Instalar.exe`, sin datos privados. El propietario guarda lo pendiente, cierra Producción y ejecuta el instalador. La preparación no instala sobre la operación, escribe en su base ni cierra sus ventanas. Se conserva Desarrollo **0.60.0+107**, portable, configuración, datos y ventanas.

Candidato y final se ensayan en rutas separadas de `tmp/release-1180`: instalación privada, arranque vacío, rechazo de actualización en uso, apertura de un snapshot de Documentos obtenido en lectura, preservación de historia y respaldo cuando corresponda, reinstalación, reapertura y desinstalación conservando BD/JSON. Se comprueban integridad, claves foráneas y archivos del paquete, sin compartir rutas modificables con la operación.

La petición acepta el incremento y autoriza integrar el PR25 consolidado después de su CI completo aprobado. La entrega final se reconstruye desde main integrado y debe conservar todo el árbol aprobado. El CI automático adicional de main se informa según su estado efectivo. Etiquetas inmutables `prod-1.18.0` y `dev-0.60.0`; hashes y resultados en el PR y evidencia privada. Limpiar anteriores de Producción solo después de verificar la publicación final, conservando la última distribución de Desarrollo.
