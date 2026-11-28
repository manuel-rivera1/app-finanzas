# FinanControl

Aplicación Flutter para finanzas personales colombianas, con API Express y MongoDB Atlas. No inserta movimientos ficticios.

## Backend local

Requiere Node.js 22 o superior. Configura `backend/.env` a partir de `backend/.env.example`, con la URI de Atlas y un `JWT_ACCESS_SECRET` aleatorio de al menos 32 caracteres. No compartas secretos en el chat ni los agregues a Git.

```powershell
cd backend
npm ci
npm test
npm start
```

La API local usa el puerto `3000`. Comprueba la conexión en `http://localhost:3000/health`. El servicio requiere MongoDB conectado y devuelve 503 si la base no está disponible.

## Despliegue en Render

El Blueprint raíz [`render.yaml`](./render.yaml) define un servicio Node gratuito, ejecuta las pruebas durante la compilación y comprueba `/health`. Render termina HTTPS en su dominio público `https://financontrol-api.onrender.com`; el backend no sirve tráfico público sin pasar por ese proxy. El plan gratuito puede suspender el servicio por inactividad, así que no garantiza disponibilidad continua y puede tardar en responder al primer acceso. Para disponibilidad permanente, Render requiere un plan de pago.

1. Rota en Atlas la contraseña del usuario de base de datos utilizado durante el desarrollo. No uses la contraseña anterior.
2. Autoriza el repositorio `manuel-rivera1/app-finanzas` en Render y crea el servicio desde `render.yaml`.
3. En los secretos del servicio Render, establece `MONGO_URI` con la URI URL-encoded de Atlas y la base `financontrol`. El Blueprint genera `JWT_ACCESS_SECRET`; nunca reutilices el `API_TOKEN` antiguo.
4. En Atlas, permite la conexión de salida del servicio Render según los rangos que Render muestre para la región Oregon. No habilites `0.0.0.0/0` como solución permanente.
5. Espera el estado `Live` y verifica `https://financontrol-api.onrender.com/health`. Debe responder `{"ok":true,"database":"connected"}`. Si el servicio gratuito está suspendido, la primera petición puede tardar en reactivarlo.

Los valores secretos no se incluyen en `render.yaml`; Render los solicita de forma segura. No se ha desplegado el servicio ni se ha probado ese dominio público todavía.

## Flutter y Android

En un emulador, la API de desarrollo puede usarse con `flutter run --dart-define="API_URL=http://10.0.2.2:3000"`. En el teléfono, una dirección privada de desarrollo depende de la red Wi-Fi y del computador; no la uses para producción.

Una vez que Render esté desplegado y su health check esté correcto:

```powershell
cd mobile
flutter pub get
flutter analyze
flutter build apk --release --dart-define="API_URL=https://financontrol-api.onrender.com"
```

El APK release se genera en `mobile\build\app\outputs\flutter-apk\app-release.apk`. La app rechaza HTTP en release y no permite direcciones IP privadas.

### Firma y actualizaciones

El APK release debe firmarse siempre con la **misma** clave. Guarda el keystore en una ubicación privada, fuera del repositorio, y protege `mobile/android/key.properties`; ambos están excluidos de Git. Conserva una copia segura de la clave: perderla impide publicar una actualización instalable sobre la versión anterior. Cambiar `applicationId` también impide actualizar la instalación existente.

Para instalar la primera versión, copia el APK al teléfono y ábrelo, habilitando temporalmente la instalación desde esa fuente si Android lo solicita. Para actualizar, instala el APK release posterior firmado con la misma clave; Android conserva los datos de la app. Las actualizaciones del cliente no sustituyen los datos sincronizados en Atlas.

## Datos y funcionalidades

- Registro/login por correo, bcrypt, access tokens de corta duración, refresh tokens rotatorios almacenados como hash y aislamiento de movimientos por usuario.
- SQLite local cifra el contenido financiero con AES-GCM; los tokens y la clave local se guardan en Android Keystore mediante almacenamiento seguro.
- Ingresos/gastos se registran offline. Una cola durable reintenta con claves idempotentes; el servidor conserva versiones en conflicto y elige una versión activa determinista. Los cambios descartados de la selección activa permanecen en el archivo de conflictos bajo la cuenta del usuario.
- Categorías, cuentas y efectivo, tarjetas, presupuestos mensuales/quincenales, metas, deudas y gastos recurrentes. El formulario permite asociar movimientos a cuentas y tarjetas.
- Dashboard por períodos, calendario de pagos, calculadora de transporte, reportes PDF/XLSX y recordatorios locales de pagos.
- Los ingresos, saldos, límites, categorías, fechas y demás valores se ingresan por usuario. El código no establece salarios, pensiones ni gastos personales.

Los movimientos antiguos sin `userId` se conservan en Atlas, pero no se muestran a ninguna cuenta nueva. No se migran sin respaldo validado y autorización explícita del propietario.
