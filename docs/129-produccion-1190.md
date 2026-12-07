# Producción 1.19.0

Publica Desarrollo **0.61.0** con [teclado en Compras](128-teclado-compras.md). Las flechas resaltan y mantienen visible la sugerencia de Producto; Enter selecciona esa opción o la primera sin flechas. Se conserva el autollenado y se enfoca Unidades. Ctrl+J agrega otro formulario desde Unidades, Costo total de las unidades o PVP y enfoca su Nombre. Se mantienen datos anteriores, límite100, categoría común, confirmación y recuperación. Ventas conserva sus atajos.

Compilación **1.19.0+110**, `SANCTUM_ENV=installed`, esquema **33** sin migración nueva. Lee `%USERPROFILE%\Documents\sanctum2.sqlite3` y `legacy-treasury.json`. Una base en33 conserva hechos y esquema; una anterior aplica las migraciones pendientes con respaldo automático verificado. Si falta la base, configura Valinor/COP/0 decimales. El instalador no incluye datos ni sustituye la base por la de Desarrollo.

Instalador: `dist/Valinor-Sanctum-1.19.0-Produccion-Instalar.exe`. El propietario guarda lo pendiente, cierra Producción y ejecuta el instalador. La preparación no instala sobre la operación ni escribe en su BD ni cierra sus ventanas. Se conserva Desarrollo **0.61.0+109**, portable, datos, configuración y ventanas.

Candidato y final se ensayan en rutas separadas de `tmp/release-1190`: instalación privada, arranque vacío, rechazo de actualización en uso, apertura del snapshot de Documentos obtenido en lectura, preservación de historia y respaldo cuando corresponda, reinstalación, reapertura y desinstalación conservando BD/JSON. Se verifican integridad, claves foráneas, archivos del paquete y preservación de Desarrollo e instalación operativa.

El propietario integró el incremento en PR26. La petición autoriza integrar el nuevo PR de publicación después de su CI completo aprobado. La entrega final se reconstruye desde main integrado y debe conservar todo el árbol aprobado. El CI adicional de main se informa según su estado real. Etiquetas inmutables `prod-1.19.0` y `dev-0.61.0`; resultados y hashes en el PR y evidencia privada. Limpiar anteriores de Producción solo tras verificar la final, conservando la última de Desarrollo.
