# Producción 1.20.0+112

Incluye [Administración y descuentos](130-administracion-descuentos.md), mejoras de teclado en Compras y las [correcciones de Ventas](131-qa-ventas-edicion.md) de Desarrollo 0.62.0.

Guarda los cambios y cierra Producción antes de ejecutar `Valinor-Sanctum-1.20.0-Produccion-Instalar.exe`. La aplicación usa sanctum2.sqlite3 y legacy-treasury.json de Documentos. El primer arranque crea un respaldo antes de migrar al esquema 34. Las versiones anteriores no pueden abrir el esquema nuevo.

El propietario debe configurar la contraseña local en Administración antes de dejar el equipo a otros usuarios. No existe una clave predeterminada.
