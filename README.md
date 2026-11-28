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

La versión ARM64 release `1.0.4+5` está en `mobile\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`. Tiene código Android `2005`, paquete `com.financontrol.financontrol`, ABI `arm64-v8a`, firma v2 con el certificado original y tamaño de 21.678.858 bytes. La app rechaza HTTP y direcciones IP privadas en release.

### Firma y actualizaciones

El APK release debe firmarse siempre con la **misma** clave. Guarda el keystore en una ubicación privada, fuera del repositorio, y protege `mobile/android/key.properties`; ambos están excluidos de Git. Conserva una copia segura de la clave: perderla impide publicar una actualización instalable sobre la versión anterior. Cambiar `applicationId` también impide actualizar la instalación existente.

Para instalar la primera versión, copia el APK al teléfono y ábrelo, habilitando temporalmente la instalación desde esa fuente si Android lo solicita. Para actualizar, instala el APK release posterior firmado con la misma clave; Android conserva los datos de la app. Las actualizaciones del cliente no sustituyen los datos sincronizados en Atlas.

## Datos y funcionalidades

- Registro/login por correo, bcrypt, access tokens de corta duración, refresh tokens rotatorios almacenados como hash y aislamiento de movimientos por usuario.
- SQLite local cifra el contenido financiero con AES-GCM; los tokens y la clave local se guardan en Android Keystore mediante almacenamiento seguro.
- Ingresos/gastos se registran offline. Una cola durable reintenta con claves idempotentes; el servidor conserva versiones en conflicto y elige una versión activa determinista. Los cambios descartados de la selección activa permanecen en el archivo de conflictos bajo la cuenta del usuario.
- Las transferencias propias usan un ledger aparte (`/api/transfers`): principal, cuentas de origen/destino y comisión entera en COP. El principal solo mueve valor entre saldos; la comisión reduce el origen y cuenta como gasto. El cliente conserva una cola SQLite cifrada con reintentos, idempotencia por ID local, edición versionada y reversión. Se verificaron validaciones y lógica de saldo con pruebas automatizadas; la persistencia SQLite offline y la interacción no se han probado físicamente.
- SQLite conserva una copia cifrada de los registros de finanzas consultados. Movimientos, transferencias, aportes/retiros, reservas de metas, contactos y reglas tienen cola de escritura offline. Los demás módulos pueden usar su copia de lectura si ya se consultaron.
- El ledger de metas registra aportes, retiros, ediciones y reversiones con historial. Cada operación actualiza `savedAmount` en una transacción MongoDB. Las reservas se registran por cuenta y la edición general de metas preserva el saldo del ledger. Las transacciones se probaron en un replica set MongoDB efímero.
- El detalle de metas muestra ahorro esperado y real e hitos acumulados. La edición de hitos sincroniza con el servidor; la copia consultada se puede leer offline.
- En un movimiento se pueden seleccionar un contacto y un motivo explícito. Las reglas priorizan destinatario y motivo, destinatario, motivo y comercio. Contactos y reglas sincronizan por usuario mediante `/api/classification/contacts` y `/api/classification/rules`. En Finanzas → Contactos se administran reglas, se consultan los movimientos por contacto y se resuelven conflictos.
- Categorías, cuentas y efectivo, tarjetas, presupuestos semanales, quincenales, mensuales o de fechas personalizadas, metas, deudas y gastos recurrentes. El formulario permite asociar movimientos a cuentas y tarjetas.
- En "Mis cuentas" se pueden registrar varias cuentas y tarjetas por entidad, agregar alias y solo los últimos cuatro dígitos, archivarlas y consultar sus movimientos. El saldo calculado se muestra separado del saldo bancario verificado y de su fecha de conciliación.
- Dashboard por períodos, calendario de pagos, calculadora de transporte, reportes PDF/Excel/CSV y recordatorios locales de pagos.
- El dashboard permite filtrar por día, semana, quincena, mes, año o rango personalizado; compara el período anterior, muestra cuentas, presupuestos, pagos próximos y metas, e incluye un control para ocultar saldos. La paleta Material 3 usa amarillo cálido con superficies neutras en modo claro y oscuro.
- El tema visual centraliza paleta, estilos de componentes y colores semánticos; la pantalla de acceso, el icono vectorial y el splash usan la identidad amarilla/negra. La tipografía local, el rediseño completo de pantallas y la validación visual en emulador/dispositivo siguen pendientes.
- El simulador de metas calcula progreso, aportes diarios/semanales/quincenales/mensuales y una fecha estimada a partir del ahorro actual. La estimación usa el flujo neto de los últimos tres meses completos cuando hay movimientos registrados; simular no reserva dinero ni crea movimientos.
- La navegación ofrece Inicio, Movimientos, Crear, Metas y Más. En Más se puede abrir la bandeja bancaria, configurar el bloqueo de Android, importar movimientos CSV con vista previa o exportar informes. La importación admite el formato CSV de FinanControl, UTF-8, hasta 2 MiB y 2.500 filas, y detecta la reimportación del mismo archivo. Las filas idénticas dentro de un archivo se conservan como movimientos separados.
- En Más → Personalizar Inicio se pueden ocultar y reordenar secciones. La preferencia se guarda localmente por cuenta.
- Los ingresos, saldos, límites, categorías, fechas y demás valores se ingresan por usuario. El código no establece salarios, pensiones ni gastos personales.

## Integración bancaria Android

Más → Bandeja bancaria permite activar la captura experimental por entidad después de conceder acceso a notificaciones en Android. Los parsers para Nequi, Mi Bancolombia y Nu tienen pruebas con muestras sintéticas. La compatibilidad queda pendiente de validación con notificaciones reales y autorizadas en teléfono.

El servicio analiza en memoria solo los paquetes admitidos y guarda, cifrados y en el dispositivo, un identificador de deduplicación, entidad, monto, dirección y fecha. La bandeja permite editar, confirmar, ignorar y vincular con un movimiento existente. Solo una confirmación crea un movimiento, que se sincroniza por el flujo habitual. La captura original y sus estados de revisión permanecen en el dispositivo.

La allowlist usa los paquetes `com.nequi.MobileApp`, `co.com.bancolombia.personas.superapp` y `com.nu.production`.

Más → Privacidad permite proteger el contenido de la vista de recientes y las capturas de pantalla, o exigir al abrir la app y al volver de segundo plano la credencial del dispositivo o biometría fuerte en versiones de Android compatibles.

Los recordatorios programados muestran un aviso genérico. Al refrescar su programación desde Finanzas se reemplazan los que se hayan creado con una versión anterior.

Los movimientos antiguos sin `userId` se conservan en Atlas, pero no se muestran a ninguna cuenta nueva. No se migran sin respaldo validado y autorización explícita del propietario.

## Seguimiento de alcance

Consulta [`TASKS.md`](./TASKS.md) para las pruebas ejecutadas, el trabajo pendiente y las validaciones que requieren Android físico.


### Continuación local (parcial): cola de escritura de módulos financieros

Esta actualización de código, basada en `dbde9cc`, añade una cola cifrada SQLite v12 para categorías, presupuestos, deudas, recurrentes y el módulo de ajustes. En Finanzas se muestran altas, ediciones y borrados pendientes. Los borradores aún no enviados pueden editarse o descartarse; una escritura cuyo resultado es incierto conserva su identificador y carga hasta recibir respuesta. Ante conflictos confirmados (409), el usuario compara las versiones y decide; no se resucitan registros borrados por el servidor.

La API compatible anuncia `X-FinanControl-Finance-Protocol: 1` y utiliza rutas `/versioned`. Hasta que la nueva API esté desplegada, el cliente conserva la cola y evita escrituras sin control de versión. Las rutas anteriores siguen disponibles para los APK antiguos. Las altas de cuentas/tarjetas/metas y sus referencias dependientes todavía requieren trabajo; no es un offline completo.

Validación de esta actualización: se ejecutaron las 3 pruebas independientes `node --test backend/test/finance-write-protocol.test.js` y comprobaciones de sintaxis JavaScript y SQL mediante SQLite de Python. Las pruebas integrales de MongoDB efímero y Flutter/SQLite añadidas deben ejecutarse en la máquina con dependencias y SDK instalados:

```sh
cd backend
npm test
cd ../mobile
flutter analyze
flutter test
```

No se ha generado un APK ni publicado o desplegado esta actualización. No instalar una versión de producción con estos cambios sin completar la validación. Mantener las credenciales y la firma Android existentes fuera de Git. Consultar `TASKS.md` para el alcance restante.

## Segunda etapa — cuentas, tarjetas, metas y privacidad

La primera etapa fue validada por el desarrollador en Windows: 35 pruebas backend, 52 Flutter y análisis limpio. Esta segunda etapa extiende la cola cifrada a cuentas, tarjetas y metadatos de metas. La vista de gestión distingue borradores de registros confirmados; los borradores no afectan los totales ni admiten operaciones dependientes hasta obtener el identificador remoto. Los registros financieros existentes se archivan en lugar de borrarse desde esta vista. Los aportes y retiros conservan su ledger; los hitos mantienen su flujo existente.

Se añaden filtros, prioridad, estado, descripción, iconos, fecha inicial, tarjetas de cuentas y metas, plan de aportes y mejoras del inicio en ambos temas. El bloqueo de privacidad nativo permite elegir bloqueo inmediato o tras 30, 60 o 300 segundos en segundo plano, usando la credencial o biometría del dispositivo. No es un PIN independiente de FinanControl.

Validación en esta etapa: cuatro pruebas independientes de metadatos de metas y sintaxis JavaScript. Ejecutar nuevamente todas las pruebas backend, Flutter y JVM en Windows antes de publicar. Pendientes: validación física de privacidad y bancos, pruebas visuales, fotos e hitos offline y operaciones dependientes de altas aún no sincronizadas. No se ha generado APK ni desplegado esta etapa.
