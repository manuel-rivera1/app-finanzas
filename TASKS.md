# FinanControl — seguimiento de implementación

Auditoría del repositorio: 28 de noviembre de 2026. Estados basados en archivos y pruebas existentes; una interfaz o un campo no se considera funcionalidad completa.

**Leyenda:** `[x]` implementado y comprobado; `[~]` parcial, con trabajo pendiente; `[ ]` pendiente; `[!]` requiere evidencia externa o prueba física.

## Estados de aceptación (canónicos)

Valores permitidos: **PENDIENTE**, **EN PROGRESO**, **IMPLEMENTADO**, **PROBADO**, **REQUIERE VALIDACIÓN FÍSICA**. La tabla distingue partes que compilan de las que tienen pruebas automatizadas o integración externa.

### Bloque 1 — Transferencias internas

| Tarea | Modelo | Backend/API | Persistencia | Interfaz | Validaciones | Pruebas | Integración / física |
|---|---|---|---|---|---|---|---|
| Transferencia entre cuentas propias con comisión | PROBADO: `Transfer` en Dart y Mongoose; principal/comisión enteros | PROBADO: `GET/POST/PUT/DELETE /api/transfers`, reversión, idempotencia por usuario y versión optimista | PROBADO: cola cifrada y snapshots de conflicto cifrados, persistidos a través del reinicio | IMPLEMENTADO: selección explícita de versión local/servidor en la bandeja de transferencias | PROBADO: propietario, cuentas activas/distintas, montos seguros, comisión y fechas; decisiones deshabilitadas si servidor revirtió/eliminó | PROBADO: backend 7 pruebas de transferencias y Flutter analyze + 23 pruebas totales, incluidas migración, persistencia y resolución local/servidor | REQUIERE VALIDACIÓN FÍSICA para modo avión y reconexión |

### Bloques 2–8

| Bloque/tarea | Modelo | Backend/API | Persistencia | Interfaz | Validaciones | Pruebas | Integración / física |
|---|---|---|---|---|---|---|---|
| 2. Metas avanzadas y aportes/retiros/reservas/hitos | EN PROGRESO: modelo, ledger y reserva por cuenta | PROBADO: ledger transaccional y reserva validada por saldo | PROBADO parcialmente: SQLite cifrada, reintento HTTP tras fallo y persistencia tras reiniciar; otras colas offline pendientes | EN PROGRESO: detalle, historial, edición/reversión y reservas local-first | PROBADO: atomicidad, idempotencia, saldo disponible y límites de reserva en réplica de pruebas | PROBADO: backend e integración aislada; 27 Flutter tests/analyze | Pendiente validar UI visualmente; no requiere teléfono para continuar |
| Ledger de aportes/retiros a metas | PROBADO: `GoalEntry` con versiones, ediciones compensatorias y reversión auditable | IMPLEMENTADO: GET/POST/PUT/reverse autenticados y por usuario | PROBADO parcialmente: cola cifrada y sincronización autenticada con fallo/reintento; persistencia tras reinicio y deduplicación confirmadas | EN PROGRESO: detalle, historial, edición/reversión online/offline y resolución explícita | PROBADO: idempotencia, saldo insuficiente, edición/reversión, aislamiento y retiros concurrentes | PROBADO: 7 pruebas unitarias y una integración MongoDB efímera; 27 Flutter tests/analyze | PROBADO: ruta desplegada en Render; no se escribieron datos de producción |
| 3. Categorización y contactos financieros | PROBADO: reglas de comercio, destinatario, motivo y coincidencia conjunta | PROBADO: API autenticada con versiones e idempotencia por usuario en MongoDB aislado | PROBADO: SQLite cifrado, reintentos, borrados y restauración en un segundo dispositivo simulado | IMPLEMENTADO: destinatario/motivo explícitos, edición/olvido de reglas y resolución de conflictos | PROBADO: coincidencias exactas normalizadas, prioridad de reglas y sugerencias confirmables | PROBADO: Dart y API con MongoDB efímero | Pendiente validar en dos teléfonos |
| 4. Captura bancaria Android | IMPLEMENTADO: servicio, canales Flutter y parsers distintos para Nequi, Mi Bancolombia y Nu | El texto original permanece en memoria nativa durante el análisis | IMPLEMENTADO: cola cifrada con Android Keystore de hasta 200 capturas sin importar | IMPLEMENTADO: consentimiento revocable por entidad y estado de acceso | PROBADO: allowlist exacta, descarte de contenido sensible o ambiguo y deduplicación | PROBADO: 7 pruebas JVM con muestras sintéticas | REQUIERE VALIDACIÓN FÍSICA en las tres entidades |
| 5. Bandeja de revisión | PROBADO: pendiente, confirmado, ignorado, duplicado y vinculado | IMPLEMENTADO: el movimiento confirmado usa la sincronización existente; estados de revisión locales | PROBADO: persistencia cifrada aislada por cuenta | IMPLEMENTADO: editar, confirmar, ignorar y vincular a un movimiento existente | PROBADO: solo una confirmación añade un movimiento y se guarda atómicamente | PROBADO: pruebas SQLite de aislamiento, deduplicación y confirmación | REQUIERE VALIDACIÓN FÍSICA con notificaciones reales |
| 6. Offline de todos los módulos | EN PROGRESO: movimientos, transferencias, aportes/retiros, reservas, contactos, reglas y bandeja | PROBADO en MongoDB aislado para ledger y contactos/reglas | PROBADO: colas cifradas para los módulos indicados y bandeja local | IMPLEMENTADO: resolución de conflictos en transferencias, metas y contactos/reglas | PROBADO: reintentos, deduplicación y restauración de contactos/reglas | PROBADO: migración SQLite v4→v11 y persistencia | REQUIERE VALIDACIÓN FÍSICA en modo avión, reinicio y reconexión |
| 7. PIN/biometría/privacidad Android | IMPLEMENTADO: protección opcional con credencial de Android o biometría fuerte | No aplica | IMPLEMENTADO: preferencias locales y bloqueo al volver de segundo plano | IMPLEMENTADO: controles de privacidad en Más | IMPLEMENTADO: Android verifica la credencial; opción de proteger la vista de recientes y capturas | PROBADO: pruebas del controlador Flutter | REQUIERE VALIDACIÓN FÍSICA de credencial, biometría y recientes |
| 8. Rediseño integral restante | EN PROGRESO: tema central existe | No aplica | PENDIENTE para preferencias | EN PROGRESO solo acceso, icono/splash; demás pantallas pendientes | PENDIENTE: accesibilidad, escalado y tema claro/oscuro integral | PENDIENTE: widget/screenshot tests | REQUIERE VALIDACIÓN FÍSICA/visual al contar con emulador o teléfono |

## Arquitectura y entrega actual

- [x] Flutter con API Express y MongoDB Atlas; APK de producción ya existente firmado para `com.financontrol.financontrol`.
- [x] El APK usa HTTPS en `https://financontrol-api.onrender.com`; la configuración de producción rechaza hosts privados y HTTP.
- [x] Backend: registro/inicio de sesión, bcrypt, access token breve, refresh token rotatorio guardado como hash, límite de intentos y aislamiento por usuario.
- [x] Movimientos de ingreso/gasto: persistencia SQLite local con payload AES-GCM, clave en almacenamiento seguro, cola de reintentos, idempotencia y archivo de conflictos.
- [x] Registros remotos con validación y aislamiento para categorías, cuentas, tarjetas, presupuestos, metas, deudas, recurrentes y ajustes.
- [x] Exportación de movimientos a PDF, Excel y CSV; dashboard con filtros de período, comparación, resumen, pagos próximos y ocultamiento de saldos.
- [x] El `package-lock.json` raíz sin seguimiento no tiene un `package.json` raíz y no es necesario para las dependencias (que están en `backend/package-lock.json` y `mobile/pubspec.lock`); se conserva intacto.
- [x] Validación de transferencias y caché de lectura cifrada: `flutter analyze` limpio y pruebas completas; las cifras históricas se detallan en commits posteriores.
- [x] Validación del ledger de metas: suite backend completa con 26 pruebas aprobadas, incluida integración MongoDB Replica Set efímero; sin conexión a producción.
- [x] Verificación posterior a publicación: `/health` devuelve `{"ok":true,"database":"connected"}` y las rutas protegidas responden 401 sin autenticación.

## Requisitos por fase

### Fase 1 — Auditoría del proyecto
- [x] Inventariar fuentes Flutter/Dart, rutas/modelos de backend, pruebas, configuración Android y documentos.
- [x] Distinguir las funciones persistentes de los formularios/campos que aún son solo básicos.

### Fase 2 — Dirección visual
- [~] Aplicar la identidad amarilla `#FFD60A`, negro y superficies blancas/neutras en tema claro y oscuro.
- [ ] Completar el rediseño compositivo de todas las pantallas, con referencia visual consistente y sin depender de tarjetas repetidas.
- [ ] Incorporar una tipografía local con licencia compatible y documentada; actualmente se usa la fuente del sistema.

### Fase 3 — Sistema de diseño
- [~] Centralizar colores, estilos Material 3, componentes de formulario, tarjetas, botones, navegación y semántica ingreso/gasto/transferencia en `mobile/lib/theme/app_theme.dart`.
- [ ] Extraer componentes reutilizables para tarjetas de cuenta, movimiento, meta, estados vacíos, carga y errores, y migrar las pantallas existentes.
- [ ] Validar contraste, escalado de texto, accesibilidad y preferencia de movimiento reducido.

### Fase 4 — Marca, icono y splash
- [~] Actualizar el vector de marca y el splash nativo para el tema claro/oscuro.
- [ ] Verificar recorte en lanzadores Android y validar visualmente el splash en dispositivo.

### Fase 5 — Dashboard
- [~] Mantener períodos día/semana/quincena/mes/año/personalizado, totales reales de movimientos, comparación, cuentas, presupuestos, recordatorios, metas, accesos rápidos, exportación y ocultamiento de saldos.
- [~] Evolución del flujo por período con ingresos, gastos y comisiones reales. Quedan otras visualizaciones financieras.
- [x] Ocultar y reordenar secciones de Inicio y guardar la personalización local por cuenta.
- [~] Acceso a la bandeja con la cantidad real de pendientes. Queda consolidar ahorro reservado y saldos disponibles.

### Fase 6 — Navegación
- [x] Navegación de Inicio, Movimientos, creación, Metas y Más. Conserva las secciones visitadas al cambiar de pestaña.
- [x] Creación rápida de gasto, ingreso, transferencia propia y aporte con hápticos configurables.

### Fase 7 — Movimientos
- [~] CRUD de ingresos/gastos offline, edición/conflictos, categorías como texto, asociación opcional con cuenta/tarjeta y fecha.
- [~] Transferencias propias con ledger separado, destinatario y motivo explícitos, búsqueda y filtros de ingreso/gasto. Quedan origen, etiquetas, hora y filtros por más campos.
- [ ] Añadir subcategorías, división de gastos, confirmación de eliminación, vínculo a operación bancaria y teclado/selector rápido.
- [ ] Añadir estado de sincronización por elemento y validación de integridad para todos los campos nuevos.

### Fase 8 — Cuentas y tarjetas
- [~] CRUD remoto de cuentas/tarjetas, entidades, alias, últimos cuatro dígitos, archivado, saldo inicial, conciliación manual y vista de movimientos.
- [ ] Implementar saldos calculados de forma contable con ingresos, gastos, transferencias, pagos, comisiones y tarjetas; distinguir disponible, reservado, verificado y deuda.
- [ ] Añadir carrusel y diseño por entidad, cupo usado/disponible correcto, acceso a registro y reactivación.

### Fase 9 — Integración bancaria por notificaciones
- [x] Servicio Kotlin y canales Flutter con consentimiento por entidad, allowlist y estado de permiso/servicio. La captura es opcional y experimental.
- [x] Parsers independientes, pruebas sintéticas y cola cifrada que conserva únicamente datos estructurados mínimos.
- [x] Deduplicación, importación controlada a la bandeja y sincronización después de confirmar. Queda comprobar revocación, desconexión y reinicio en Android físico.
- [!] Obtener muestras reales autorizadas, probarlas en Nequi/Bancolombia/Nu físicos y no declarar compatibilidad ni activar auto-registro hasta validar.

### Fase 10 — Categorización inteligente
- [~] Crear normalizador y motor local con reglas recordadas prioritarias y sugerencias locales que exigen confirmación; subcategorías y nivel de confianza pendientes.
- [~] Añadir diccionario inicial de comercios colombianos y reglas editables cifradas en SQLite; administración completa pendiente.
- [x] Aprender con selección explícita: solo esta vez, recordar, preguntar siempre y olvidar. Sincronización por usuario y resolución de conflictos en Contactos.

### Fase 11 — Contactos y destinatarios
- [x] CRUD offline cifrado, sincronización con MongoDB e historial de movimientos vinculados a cada contacto.
- [x] Selección explícita de destinatario y motivo. Prioridad: destinatario y motivo, destinatario, motivo, comercio. La categoría preferida del contacto se ofrece como sugerencia confirmable.

### Fase 12 — Bandeja de revisión
- [x] Bandeja cifrada con estado pendiente/confirmado/ignorado/duplicado/vinculado, edición y selección de cuenta/categoría.
- [x] Confirmación explícita y atómica. Los pendientes quedan fuera de saldos, presupuestos y estadísticas.
- [ ] Diseñar sincronización opcional de los estados de revisión con datos mínimos y sin texto de la notificación.

### Fase 13 — Transferencias e integridad
- [x] Añadir modelo Mongoose/Dart, endpoint autenticado, ledger separado, cuota idempotente, editado versionado, eliminación auditable y reversión idempotente.
- [x] Implementar cola local cifrada de transferencias y aplicar deltas a saldos de cuentas; el principal no cambia patrimonio, solo la comisión reduce el neto.
- [x] Incorporar comisiones a egresos del dashboard y presupuestos sin tratar el principal como gasto.
- [ ] Conciliar movimientos bancarios relacionados sin unir operaciones ambiguas; evitar doble conteo de compras con tarjeta y pago de tarjeta.
- [x] Probar transferencias sin comisión, con comisión, destino/origen, reversión, serialización, idempotencia, propiedad y versión concurrente.
- [x] Guardar local/servidor como snapshots cifrados ante HTTP 409 y ofrecer resolución explícita; no reintentar en bucle mientras el conflicto espera decisión.
- [ ] Añadir pruebas SQLite enfocadas para restauración de conflictos, selección de cada versión y migración v4→v5.

### Fase 14 — Metas de ahorro
- [~] CRUD remoto básico con nombre, objetivo, ahorrado, aporte mensual estimado y fecha objetivo.
- [x] Añadir simulador no destructivo con progreso, requerimientos diarios/semanales/quincenales/mensuales, proyección de fecha y contexto del flujo neto observado; no crea movimientos ni reservas.
- [ ] Añadir tipos, prioridad, estados, múltiples cuentas, reserva de dinero, aportes/retiros con historial y vinculación opcional a movimientos.
- [x] Ledger backend transaccional de aportes/retiros, edición por reemplazo auditable y reversión compensatoria; saldo no se puede alterar con CRUD genérico.
- [x] Validar transacciones, idempotencia y carreras de retiro contra MongoDB Replica Set efímero (`mongodb-memory-server`), aislado de producción.
- [x] Integrar detalle de meta, historial, edición por reemplazo y reversión compensatoria en Flutter.
- [x] Encolar cifrados offline aportes, retiros, ediciones y reversiones con ajuste local atómico; ofrecer reintento o descarte de cambios rechazados.
- [~] Sincronización offline local-first implementada; falta validar reintentos HTTP contra servidor simulado y recuperación tras cierre/reinicio.
- [x] Implementar reserva única por cuenta/meta en backend, validando propiedad, saldo calculado (saldo inicial + movimientos + transferencias), otras reservas y monto pendiente de la meta; liberación atómica y pruebas aisladas.
- [x] Conectar creación/edición/liberación de reservas al detalle Flutter; caché y cola offline cifrada con estados de sincronización.
- [~] Hitos de monto con historial de aportes y sincronización versionada, sin afectar reservas ni saldo. Quedan edición de hitos offline y calendario.
- [~] Completar escenarios alternativos, capacidad real de ahorro y viabilidad explicable; el simulador inicial por frecuencia ya existe.
- [~] Seguimiento esperado/real y cálculo de adelanto o atraso en el detalle. Quedan ordenamiento, filtros, búsqueda y notificaciones configurables.
- [~] Añadir detalle de meta, progreso circular/lineal, animación y estados iniciales; faltan fotografías/ilustraciones locales y pulido visual completo.
- [~] Garantizar con pruebas que la reserva no cambie saldos ni duplique movimientos y que se pueda liberar; falta conciliar reservas automáticamente al convertirlas en aportes/retiros.

### Fase 15 — Planificación, presupuestos y deudas
- [~] Presupuestos mensuales/quincenales, categorías, deudas, recurrentes y recordatorios con datos configurados por usuario.
- [~] Presupuestos semanales y personalizados con validación de fechas y comisiones. Quedan historial, alertas, proyecciones y movimientos previstos.
- [ ] Añadir ingresos recurrentes, pagos parciales, intereses, compras a cuotas y tratamiento correcto de pagos de tarjeta.
- [ ] Evitar duplicar una recurrencia contra un movimiento bancario/manual.

### Fase 16 — Estadísticas e informes
- [~] Reportes de movimiento PDF/Excel/CSV; el dashboard resume categorías del período.
- [ ] Añadir gráficas por período, categoría, cuenta, flujo de caja, patrimonio, ahorro, deudas, comercios y metas, con tooltips y datos reales.
- [ ] Mejorar la identidad visual de PDF/Excel y permitir interacción con movimientos fuente.
- [~] Importación CSV con vista previa, validación, confirmación y guardado offline atómico. Quedan importación PDF/Excel y validación física del selector Android.

### Fase 17 — Experiencia integral
- [~] Tema sistema/claro/oscuro persistente, validaciones de formularios, animación de cambio de login, mensajes de Render y recordatorios locales.
- [ ] Añadir skeletons, vacíos ilustrados, onboarding/tutorial opcional, confirmaciones, accesibilidad, escalado y movimiento reducido.
- [ ] Prevenir dobles envíos en todos los flujos y ofrecer errores recuperables/localizados.

### Fase 18 — Offline completo
- [~] Offline-first y sincronización para movimientos; colas adicionales de transferencias, ledger de metas y reservas.
- [x] Cachear cifrados los registros financieros ya consultados y usar esa copia para lectura sin red con aviso explícito.
- [x] Persistir y sincronizar transferencias con cola cifrada e idempotencia local.
- [x] Persistir aportes/retiros y sus ediciones/reversiones en cola SQLite cifrada; actualizar/restaurar la caché del saldo en transacciones locales.
- [x] Añadir migración SQLite v7 y cola local cifrada de reservas por cuenta/meta, reintentos, estados de conflicto y resolución por reintento o descarte.
- [x] Añadir pruebas SQLite FFI que ejecutan migración v4→v7 y verifican persistencia cifrada, operaciones offline del ledger, reservas, liberación y resolución de conflictos.
- [~] Resolver explícitamente entradas de meta rechazadas con reintento local o descarte y restauración local del original.
- [x] Cola de escritura y sincronización de contactos y reglas, con borrados, versiones y reintentos.
- [ ] Extender la cola de escritura a cuentas, categorías, presupuestos, CRUD general de metas, deudas, recurrentes, pendientes y preferencias.
- [ ] Implementar migraciones, borrados/conflictos, reintentos acotados, indicadores y restauración en dispositivo nuevo.
- [!] La ejecución en segundo plano depende de restricciones Android; documentar límites y probar revocaciones/reinicio físicamente.

### Fase 19 — Seguridad
- [~] Contraseñas con bcrypt, sesiones rotatorias, HTTPS, aislamiento backend, token y SQLite cifrados, sin credenciales bancarias.
- [~] Bloqueo opcional con credencial del dispositivo o biometría fuerte, protección de capturas y recientes, y contenido genérico en recordatorios. Los avisos previos se reemplazan al actualizar su programación en Finanzas. Queda validar físicamente.
- [ ] Auditar sesión multiusuario local, revocación, exportación y cierre de sesión; nunca guardar PIN en texto plano.

### Fase 20 — Configuración
- [~] Tema, nombre de usuario y programación de recordatorios básicos.
- [ ] Centralizar perfil, privacidad, PIN/biometría, hápticos, animación, dashboard, integraciones, reglas, sincronización, exportación, versión y diagnóstico.

### Fase 21 — Arquitectura y rendimiento
- [~] Separación inicial Flutter (data/model/provider/screen/service) y Express (middleware/model/route); CRUD genérico de finanzas.
- [ ] Auditar consultas/índices, paginación, caché y reconstrucciones; modularizar servicios nuevos sin duplicar lógica.
- [ ] Medir arranque, memoria, batería e APK; comprimir imágenes y retirar dependencias solo tras comprobar sus usos.

### Fase 22 — Infraestructura gratuita
- [x] API pública HTTPS, URL de producción y configuración de Render/Atlas documentadas; no se usa localhost en release.
- [~] Render Free puede suspenderse y no garantiza disponibilidad 24/7; probar/revisar tiempos de espera y mensajes de despertar.
- [ ] No publicar secretos; conservar exclusiones `.env`, `key.properties` y keystore.

### Fase 23 — Validación visual
- [ ] Revisar splash, login, dashboard, movimientos, formularios, cuentas, metas/detalle/simulador, estadísticas, ajustes y pendientes en claro/oscuro.
- [ ] Comprobar contraste, desbordamientos, textos ampliados, teclado, estados y navegación en emulador/dispositivo.
- [!] No hay evidencia de dispositivo/emulador conectado en esta auditoría; no afirmar capturas ni aprobación visual.

### Fase 24 — Calidad
- [x] Verificación actual: análisis Flutter limpio, 49 pruebas Flutter, 31 pruebas backend con MongoDB efímero y 7 pruebas JVM de captura experimental.
- [x] Compilar el APK ARM64 release y verificar firma v2, paquete, versión y ABI.
- [x] `npm audit` sin vulnerabilidades conocidas en las dependencias Node consultadas.
- [ ] Añadir pruebas focalizadas para metas, reservas, transferencias, categorización, deduplicación, offline, conflictos y validadores nuevos.
- [x] La auditoría Node usa el registro npm y el lockfile del backend. Queda una auditoría separada de Dart y Gradle.
- [!] Las pruebas JVM con muestras sintéticas se ejecutaron en terminal. Banca y biometría requieren dispositivo.

### Fases 25–27 — Release, continuidad y reporte
- [x] APK actual `1.0.4+5` (Android `2005`), split `arm64-v8a` y firma v2 con el mismo certificado del APK `1.0.3+4`. Paquete `com.financontrol.financontrol`.
- [x] Incrementar versión, compilar APK ARM64 release, verificar firma/package/ABI/tamaño e indicar ruta exacta.
- [x] Publicar el avance de transferencias y caché cifrada en GitHub (`8bcdfbc`), sin incluir `.env`, tokens, `key.properties`, keystore ni el lockfile raíz sin seguimiento.
- [x] Actualizar este documento con pruebas, trabajo restante y validaciones físicas pendientes.

## Trabajo de esta continuación

- [x] Crear este inventario verificable antes de declarar completitud.
- [x] Implementar el tema Material 3 centralizado y semántica de colores.
- [x] Actualizar composición de acceso, vector de marca y splash claro/oscuro.
- [x] Implementar y probar el simulador inicial de ahorro sin efectos contables.
- [x] Ejecutar análisis y pruebas focalizadas; corregir la expectativa errónea y validar de nuevo.
- [x] Generar y verificar el APK ARM64 `1.0.3+4` con la configuración de firma existente.
- [x] Implementar el ledger separado de transferencias propias, endpoints protegidos e idempotentes, validaciones de propiedad/versión y reversión.
- [x] Añadir cola cifrada local de transferencias, cuentas consultables desde caché cifrada offline y aviso cuando se muestran datos cacheados.
- [x] Verificar `flutter analyze`, 14 pruebas Flutter, 17 pruebas backend, Render `/health` y montaje autenticado de `/api/transfers`.
- [x] Implementar migración SQLite v5, snapshots cifrados de conflicto, acciones explícitas para conservar local/servidor y bloquear cambios mientras se resuelve.
- [x] Revalidar Flutter: `flutter analyze` limpio y 21 pruebas aprobadas, incluidas migración SQLite v4→v7, persistencia cifrada offline, estado de conflicto y límites de ledger/reservas.
- [x] Revalidar backend: `npm test` con 26 pruebas aprobadas; la integración MongoDB efímera ahora cubre reserva idempotente, saldo disponible, límite de meta, propiedad y liberación.
- [x] Publicar el avance como commit `8bcdfbc`; preservar el `package-lock.json` raíz sin seguimiento.
- [x] Iniciar el Bloque 2 con endpoints de aportes/retiros transaccionales e idempotentes; el CRUD genérico preserva `savedAmount` en ediciones posteriores.
- [x] Confirmar despliegue Render: `/health` conectado y `/api/goals/:goalId/entries` devuelve 401 sin token.
- [x] Completar edición auditada y reversión compensatoria del ledger de metas; validar con MongoDB efímero en Replica Set, incluyendo aislamiento y retiros concurrentes.
- [x] Crear pantalla de detalle de metas con progreso animado, simulador, proyección, registro local-first de aportes/retiros e historial con estados de sincronización.
- [x] Añadir persistencia SQLite cifrada y cola idempotente para aportes/retiros nuevos; saldo de metas cacheado se ajusta atómicamente y se reconcilia tras sincronizar.
- [x] Conectar edición por reemplazo y reversión compensatoria del ledger desde el detalle de meta. Estas acciones se encolan offline para entradas que ya se sincronizaron.
- [x] Probar sincronización HTTP autenticada del ledger con servidor simulado: fallo temporal, reintento tras reabrir SQLite y deduplicación de la aportación.
- [x] Corregir el manejo 409 de transferencias: registrar ambas versiones cifradas en la tabla correcta; probar persistencia tras reinicio y resolución conservando local o servidor.
- [x] Implementar normalizador y diccionario inicial de comercios colombianos; sugerir sin autoaplicar categorías desconocidas.
- [x] Añadir reglas de comercio cifradas y aisladas por usuario con preferencias solo esta vez/recordar/preguntar siempre, actualización y olvido explícitos; migración SQLite v8.
- [x] Añadir pruebas para categorías colombianas, desconocidos, precedencia de reglas, cifrado, aislamiento y migración.
- [x] Añadir CRUD offline cifrado y aislado por usuario para contactos con alias, entidad, categoría preferida, nota privada y archivado; integrar la categoría del contacto como sugerencia siempre confirmable.
- [x] Revalidar Flutter: `flutter analyze` limpio y 29 pruebas aprobadas; backend `npm test` con 26 pruebas aprobadas.
- [x] Completar reglas por destinatario/motivo, sincronización de contactos/reglas y selección explícita de ambos campos al revisar movimientos bancarios.
- [x] Implementar captura experimental Android y bandeja local de revisión.
- [x] Incorporar navegación, búsqueda, evolución del flujo, importación CSV y privacidad Android.
- [x] Añadir presupuestos semanales/personalizados, hitos de metas y seguimiento esperado/real.
- [x] Compilar y verificar el APK ARM64 en `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (21.678.858 bytes).
- [ ] Siguiente tarea: extender las escrituras offline al CRUD general de metas, cuentas, categorías, presupuestos, deudas y recurrentes. Validar captura, revocación, privacidad, selector CSV y reconexión en Android físico.
  - Punto de partida: la API de módulos ya devuelve versiones, admite `clientId` en altas y conserva borrados. Flutter aún escribe directamente por HTTP y mantiene la caché cifrada de lectura. Preservar el saldo del ledger, hitos, reservas y referencias de cuenta al introducir la cola.


## Continuación local a partir de dbde9cc — primera etapa de escrituras offline (sin release)

- [~] Categorías, presupuestos, deudas, recurrentes y ajustes: se añadió cola SQLite v12 cifrada por usuario, vista local optimista, edición/alta/borrado, reintentos con identidad estable y revisión de conflictos. La pantalla Finanzas muestra las operaciones pendientes, incluidas eliminaciones; permite descartar cambios no enviados o comparar y resolver conflictos confirmados. Los cambios ya intentados quedan bloqueados para edición hasta conocer el resultado, para evitar reenviar cargas diferentes con la misma identidad.
- [~] API de módulos: rutas `/api/finance/:type/versioned` (POST) y `/api/finance/:type/:id/versioned` (PUT/DELETE), con control de versión, recibo de última mutación, borrados persistentes, aislamiento por usuario y protocolo `X-FinanControl-Finance-Protocol: 1`. Se mantienen las rutas originales para compatibilidad. La cola no envía escrituras si detecta una API antigua; deben pasar las pruebas y desplegarse backend y cliente compatibles. Los clientes antiguos siguen usando sus escrituras originales sin control de versión obligatorio.
- [x] Comprobación local ejecutada en esta continuación: sintaxis JavaScript del backend y esquema/consulta de pendientes en SQLite mediante Python, y 3 pruebas independientes de validación/reintentos del protocolo (`node --test backend/test/finance-write-protocol.test.js`).
- [~] Se añadieron pruebas de integración en MongoDB efímero y pruebas Flutter/SQLite de migración, cifrado, aislamiento, borrado local, reintento e incompatibilidad de servidor. **No ejecutadas en esta continuación**: el entorno no tiene Flutter/Dart y npm no pudo resolver registry.npmjs.org (EAI_AGAIN). Ejecutar `npm test`, `flutter analyze` y `flutter test` en la máquina de desarrollo antes de publicar. No se ha validado la compilación Flutter.
- [ ] Siguiente tarea: tras verificar esta etapa, extender las altas/ediciones/borrados offline a cuentas, tarjetas y CRUD general de metas, con referencias estables, dependencia ordenada de movimientos/transferencias/ledger/reservas y conservación de saldos e hitos. Completar el resto de preferencias y estados de revisión remotos, así como reconciliación de metas y demás pendientes anteriores. No marcar offline completo.
- [!] Sin pruebas físicas ni despliegue en Render realizados en esta continuación; no se ha escrito en Atlas de producción, generado APK, incrementado versión ni publicado código. El APK previo no incorpora esta cola.

## Segunda etapa de escrituras offline y experiencia visual

- [~] Cuentas, tarjetas y metadatos generales de metas: cola cifrada, alta/edición offline, descarte de borradores sin enviar, gestión de conflictos y archivado de registros confirmados. La vista financiera excluye borradores y las operaciones dependientes esperan la sincronización de su referencia. Pendiente ejecución integral y vinculación offline a nuevas referencias locales.
- [~] Metas: metadatos validados, prioridad, estado, descripción, fecha inicial, iconos, búsqueda, filtros, tarjetas y plan de aportes. Se conserva el ledger, simulador, reservas e hitos existentes. Pendientes fotografías, mejoras restantes, escritura offline de hitos y validación de integridad entre módulos.
- [~] Privacidad: bloqueo nativo configurable al volver del segundo plano, con PIN/patrón/contraseña o biometría del dispositivo. Pendiente prueba física; no se implementa PIN independiente.
- [~] Diseño: renovación de inicio, tarjetas de cuentas y metas y detalle de meta; pendiente revisión visual de estas y demás pantallas en ambos temas.
- [x] Primera etapa validada por el desarrollador: 35 pruebas backend, 52 Flutter, análisis limpio.
- [x] Segunda etapa: cuatro pruebas independientes de metadatos ejecutadas y sintaxis JS comprobada.
- [ ] Ejecutar suite backend, Flutter, JVM, análisis y compilación en Windows; validar captura bancaria y privacidad en dispositivo real. No se ha publicado, desplegado ni generado APK en esta etapa.

### Calendario y sistema visual
- [x] Calendario mensual de aportes y retiros activos, con selección de fecha y neto mensual.
- [x] Encabezados visuales compartidos en acceso, registro y revisión bancaria; estilos globales de listas, chips y acción flotante.
- [ ] Validar análisis y pruebas Flutter de esta actualización y revisar tamaños de pantalla físicos.
- [ ] Fotografías personalizadas, hitos editables offline y calendario de aportes futuros persistente.
- [ ] Revisión visual completa de cada pantalla y pruebas bancarias físicas.
