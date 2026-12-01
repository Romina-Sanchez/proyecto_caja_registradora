# Backend anterior (herramientas de migración)

La app Firebase ya no necesita ejecutar este servidor Express para operar. Este backend y su SQLite se conservan temporalmente para pruebas antiguas y para transferir una instalación previa a Cloud Firestore.

## Migración única desde SQLite

Requiere Node.js 22+, dependencias de este directorio, una cuenta de servicio de Firebase segura y acceso al proyecto de destino:

```powershell
cd backend
npm ci
$env:GOOGLE_CLOUD_PROJECT = 'caja-inteligente'
$env:GOOGLE_APPLICATION_CREDENTIALS = 'C:\ruta-segura\firebase-admin.json'
node tools/import_sqlite_to_firestore.js .\data\minimarket.sqlite --dry-run
node tools/import_sqlite_to_firestore.js .\data\minimarket.sqlite
```

El modo `--dry-run` solo informa cuántos productos, movimientos y ventas detecta. Antes de la importación real, guarda una copia del SQLite y verifica que el proyecto Firebase de destino sea el correcto. El script marca la importación terminada en `settings/sqliteMigrationV1` y no permite ejecutarla otra vez sobre el mismo proyecto; no borres el archivo de origen hasta verificar los datos en la app.

El código `src/` es la API heredada y no debe usarse como central para las nuevas instalaciones.
