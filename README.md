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

El Blueprint raíz [`render.yaml`](./render.yaml) define un servicio Node gratuito, ejecuta las pruebas durante la compilación y comprueba `/health`. El servicio desplegado responde en `https://financontrol-api.onrender.com` y su health check confirmó MongoDB conectado. Render termina HTTPS; el backend no sirve tráfico público sin pasar por ese proxy. El plan gratuito puede suspender el servicio por inactividad, así que no garantiza disponibilidad continua y puede tardar en responder al primer acceso.

1. Rota en Atlas la contraseña del usuario de base de datos y configúrala directamente en el secreto `MONGO_URI` de Render; no la incluyas en Git ni en el chat.
2. El Blueprint genera `JWT_ACCESS_SECRET`; nunca reutilices el `API_TOKEN` antiguo.
3. En Atlas, permite la conexión de salida del servicio Render según los rangos que Render muestre para la región Oregon. No habilites `0.0.0.0/0` como solución permanente.
4. Verifica `https://financontrol-api.onrender.com/health`. Debe responder `{"ok":true,"database":"connected"}`. Si el servicio gratuito está suspendido, la primera petición puede tardar en reactivarlo.

Los valores secretos no se incluyen en `render.yaml`; deben configurarse en el panel seguro de Render.

## Flutter y Android

Flutter usa por defecto `https://financontrol-api.onrender.com`; no requiere `localhost` ni `--dart-define` para producción. La app permite hasta 90 segundos para solicitudes a Render porque el plan gratuito puede tardar en iniciar. En un emulador, puedes sobrescribir la URL para desarrollo con `flutter run --dart-define="API_URL=http://10.0.2.2:3000"`. Esa dirección privada no debe usarse en producción.

```powershell
cd mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

La versión ARM64 release `1.0.3+4` se generó y verificó en `mobile\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk` (firma APK v2, paquete `com.financontrol.financontrol`, ABI `arm64-v8a`). La app rechaza HTTP en release y no permite direcciones IP privadas.

### Firma y actualizaciones

El APK release debe firmarse siempre con la **misma** clave. Guarda el keystore en una ubicación privada, fuera del repositorio, y protege `mobile/android/key.properties`; ambos están excluidos de Git. Conserva una copia segura de la clave: perderla impide publicar una actualización instalable sobre la versión anterior. Cambiar `applicationId` también impide actualizar la instalación existente.

Para instalar la primera versión, copia el APK al teléfono y ábrelo, habilitando temporalmente la instalación desde esa fuente si Android lo solicita. Para actualizar, instala el APK release posterior firmado con la misma clave; Android conserva los datos de la app. Las actualizaciones del cliente no sustituyen los datos sincronizados en Atlas.

## Datos y funcionalidades

- Registro/login por correo, bcrypt, access tokens de corta duración, refresh tokens rotatorios almacenados como hash y aislamiento de movimientos por usuario.
- SQLite local cifra el contenido financiero con AES-GCM; los tokens y la clave local se guardan en Android Keystore mediante almacenamiento seguro.
- Ingresos/gastos se registran offline. Una cola durable reintenta con claves idempotentes; el servidor conserva versiones en conflicto y elige una versión activa determinista. Los cambios descartados de la selección activa permanecen en el archivo de conflictos bajo la cuenta del usuario.
- Las transferencias propias usan un ledger aparte (`/api/transfers`): principal, cuentas de origen/destino y comisión entera en COP. El principal solo mueve valor entre saldos; la comisión reduce el origen y cuenta como gasto. El cliente conserva una cola SQLite cifrada con reintentos, idempotencia por ID local, edición versionada y reversión. Se verificaron validaciones y lógica de saldo con pruebas automatizadas; la persistencia SQLite offline y la interacción no se han probado físicamente.
- Los registros de finanzas consultados (incluidas las cuentas) se guardan como una copia local cifrada y pueden leerse sin red si ya se sincronizaron. La creación/edición/eliminación offline de esos módulos aún no está implementada; solo los movimientos y transferencias tienen cola de escritura offline.
- El avance del módulo de metas incorpora `GET/POST /api/goals/:goalId/entries`: cada aporte/retiro se registra como ledger aislado por usuario y, en una transacción MongoDB, actualiza `savedAmount` sin generar un gasto externo. Las ediciones genéricas de la meta ya no pueden sobrescribir ese saldo. La UI, reversión/edición de entradas, cola cifrada offline y validación de transacciones contra Atlas siguen pendientes; la compatibilidad con transacciones requiere MongoDB Atlas en replica set.
- Categorías, cuentas y efectivo, tarjetas, presupuestos mensuales/quincenales, metas, deudas y gastos recurrentes. El formulario permite asociar movimientos a cuentas y tarjetas.
- En "Mis cuentas" se pueden registrar varias cuentas y tarjetas por entidad, agregar alias y solo los últimos cuatro dígitos, archivarlas y consultar sus movimientos. El saldo calculado se muestra separado del saldo bancario verificado y de su fecha de conciliación.
- Dashboard por períodos, calendario de pagos, calculadora de transporte, reportes PDF/Excel/CSV y recordatorios locales de pagos.
- El dashboard permite filtrar por día, semana, quincena, mes, año o rango personalizado; compara el período anterior, muestra cuentas, presupuestos, pagos próximos y metas, e incluye un control para ocultar saldos. La paleta Material 3 usa amarillo cálido con superficies neutras en modo claro y oscuro.
- El tema visual centraliza paleta, estilos de componentes y colores semánticos; la pantalla de acceso, el icono vectorial y el splash usan la identidad amarilla/negra. La tipografía local, el rediseño completo de pantallas y la validación visual en emulador/dispositivo siguen pendientes.
- El simulador de metas calcula progreso, aportes diarios/semanales/quincenales/mensuales y una fecha estimada a partir del ahorro actual. La estimación usa el flujo neto de los últimos tres meses completos cuando hay movimientos registrados; simular no reserva dinero ni crea movimientos.
- Los ingresos, saldos, límites, categorías, fechas y demás valores se ingresan por usuario. El código no establece salarios, pensiones ni gastos personales.

## Integración bancaria Android

Se identificaron en las fichas oficiales de Google Play los paquetes de Nequi (`com.nequi.MobileApp`), Mi Bancolombia (`co.com.bancolombia.personas.superapp`) y Nu (`com.nu.production`). La identificación del paquete no significa que las notificaciones sean compatibles: la captura automática permanece desactivada porque no se han probado formatos reales ni parsers de cada entidad en un teléfono. No se solicitan permisos de acceso a notificaciones y no se guardan ni transmiten textos de notificaciones. Para habilitarla de forma segura primero se requiere validar muestras reales redactadas y probar los casos de autenticación, movimientos, duplicados y revocación del permiso en Android. Esta versión no implementa todavía la captura nativa ni la bandeja de revisión automática.

Los movimientos antiguos sin `userId` se conservan en Atlas, pero no se muestran a ninguna cuenta nueva. No se migran sin respaldo validado y autorización explícita del propietario.

## Seguimiento de alcance

Consulta [`TASKS.md`](./TASKS.md) para el estado auditado de los requisitos, las funciones verificadas y el trabajo pendiente. En particular, los módulos financieros distintos de movimientos todavía requieren caché y sincronización offline; no se deben interpretar sus formularios actuales como soporte offline.
