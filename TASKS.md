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
| 3. Categorización y contactos financieros | PROBADO parcialmente: motor local, reglas y modelo `FinancialContact`; destinatarios/transfers externos pendientes | PENDIENTE: API/sincronización de reglas y contactos | PROBADO parcialmente: reglas y contactos cifrados locales, por usuario; sincronización remota pendiente | EN PROGRESO: sugerencias confirmables, modos recordar/preguntar/solo una vez, olvidar regla y CRUD local de contactos | PROBADO parcialmente: normalización, reglas explícitas y categoría preferida de contacto siempre confirmable; confianza/prioridades avanzadas pendientes | PROBADO: pruebas del motor/contactos, migración v4→v9 y persistencia cifrada/aislamiento; 29 Flutter tests/analyze | No requiere prueba bancaria física para reglas locales |
| 4. Captura bancaria Android | PENDIENTE: parser/servicio/canal Kotlin | No se enviará texto de notificación al backend | PENDIENTE: cola local cifrada | PENDIENTE: consentimiento, estado, entidades individuales | PENDIENTE: allowlist, descarte de autenticación y datos sensibles | PENDIENTE: fixtures sintéticos claramente marcados | REQUIERE VALIDACIÓN FÍSICA antes de afirmar compatibilidad |
| 5. Bandeja de revisión | PENDIENTE | PENDIENTE para sincronización de estado | PENDIENTE local cifrado | PENDIENTE: confirmar/editar/ignorar/vincular | PENDIENTE: pendiente no altera cuentas/estadísticas | PENDIENTE | REQUIERE VALIDACIÓN FÍSICA para notifications |
| 6. Offline de todos los módulos | EN PROGRESO: movimientos, transferencias, aportes/retiros y reservas | PROBADO en backend y Replica Set aislado | EN PROGRESO: colas cifradas de movimientos, transferencias y ledger/reservas; reglas/contactos cifrados localmente; otros módulos y sincronización remota pendientes | EN PROGRESO: estados pendiente/conflicto y resolver reservas/transferencias; contactos disponibles offline | PROBADO parcialmente: resolución de conflictos de transferencia y ledger; revisar entradas rechazadas pendientes | PROBADO parcialmente: migración v4→v9, reintento/deduplicación de aportes, persistencia/conflictos de transferencias y CRUD local cifrado de reglas/contactos | REQUIERE VALIDACIÓN FÍSICA para modo avión, reinicio y reconexión |
| 7. PIN/biometría/privacidad Android | PENDIENTE | No aplica | PENDIENTE de preferencia segura | PENDIENTE | PENDIENTE | PENDIENTE Kotlin/Flutter | REQUIERE VALIDACIÓN FÍSICA de biometría y vista de recientes |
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
- [ ] Añadir evolución temporal y visualizaciones financieras completas basadas solo en datos reales.
- [ ] Permitir ocultar, reordenar y guardar la personalización de secciones.
- [ ] Añadir tarjetas de ahorro reservado, saldos disponibles y pendientes reales después de implementar sus modelos.

### Fase 6 — Navegación
- [~] Navegación inferior actual: Resumen, Movimientos y Finanzas; existe acción flotante para nuevo movimiento.
- [ ] Reemplazarla por Inicio, Movimientos, acción central de creación, Metas y Más; preservar estado al cambiar de sección.
- [ ] Añadir creación rápida de gasto, ingreso, transferencia y aporte con hápticos configurables.

### Fase 7 — Movimientos
- [~] CRUD de ingresos/gastos offline, edición/conflictos, categorías como texto, asociación opcional con cuenta/tarjeta y fecha.
- [ ] Añadir transferencias como tipo distinto, origen, etiquetas, hora/comercio/destinatario, filtros avanzados, ordenamiento, paginación y búsqueda.
- [ ] Añadir subcategorías, división de gastos, confirmación de eliminación, vínculo a operación bancaria y teclado/selector rápido.
- [ ] Añadir estado de sincronización por elemento y validación de integridad para todos los campos nuevos.

### Fase 8 — Cuentas y tarjetas
- [~] CRUD remoto de cuentas/tarjetas, entidades, alias, últimos cuatro dígitos, archivado, saldo inicial, conciliación manual y vista de movimientos.
- [ ] Implementar saldos calculados de forma contable con ingresos, gastos, transferencias, pagos, comisiones y tarjetas; distinguir disponible, reservado, verificado y deuda.
- [ ] Añadir carrusel y diseño por entidad, cupo usado/disponible correcto, acceso a registro y reactivación.

### Fase 9 — Integración bancaria por notificaciones
- [~] La captura permanece desactivada; los identificadores de paquete se documentaron, pero los formatos no se validaron en teléfono.
- [ ] Implementar servicio Kotlin, canal Flutter, consentimiento individual revocable, allowlist estricta, diagnóstico y recuperación ante reinicio/permisos.
- [ ] Implementar parsers experimentales independientes y cola local cifrada sin guardar/transmitir texto completo.
- [ ] Implementar idempotencia, importación controlada, bandeja de revisión y sincronización posterior.
- [!] Obtener muestras reales autorizadas, probarlas en Nequi/Bancolombia/Nu físicos y no declarar compatibilidad ni activar auto-registro hasta validar.

### Fase 10 — Categorización inteligente
- [~] Crear normalizador y motor local con reglas recordadas prioritarias y sugerencias locales que exigen confirmación; subcategorías y nivel de confianza pendientes.
- [~] Añadir diccionario inicial de comercios colombianos y reglas editables cifradas en SQLite; administración completa pendiente.
- [~] Aprender solo con selección explícita; implementar solo esta vez, recordar, preguntar siempre y olvidar. Sincronizar reglas por usuario después.

### Fase 11 — Contactos y destinatarios
- [~] Crear CRUD persistente local cifrado de contactos: alias, entidad, categoría preferida, nota privada y archivado. No se guarda ningún identificador bancario completo; falta sincronización remota e historial.
- [~] Usar categoría preferida de contacto solo como sugerencia que requiere confirmación; reglas específicas por motivo/destinatario y sincronización pendientes.
- [ ] No inferir el motivo de pago por monto o similitud de nombre.

### Fase 12 — Bandeja de revisión
- [ ] Crear bandeja persistente con estado pendiente/confirmado/ignorado/duplicado/vinculado, edición, cuenta y sugerencia de categoría.
- [ ] Mantener confirmación obligatoria por defecto; pendientes no deben modificar saldos, presupuesto ni estadísticas.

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
- [ ] Añadir hitos/submetas sin contar dos veces reservas, calendario y timeline de aportes.
- [~] Completar escenarios alternativos, capacidad real de ahorro y viabilidad explicable; el simulador inicial por frecuencia ya existe.
- [ ] Añadir seguimiento esperado/real, metas atrasadas/adelantadas, ordenamiento, filtros, búsqueda y notificaciones configurables.
- [~] Añadir detalle de meta, progreso circular/lineal, animación y estados iniciales; faltan fotografías/ilustraciones locales y pulido visual completo.
- [~] Garantizar con pruebas que la reserva no cambie saldos ni duplique movimientos y que se pueda liberar; falta conciliar reservas automáticamente al convertirlas en aportes/retiros.

### Fase 15 — Planificación, presupuestos y deudas
- [~] Presupuestos mensuales/quincenales, categorías, deudas, recurrentes y recordatorios con datos configurados por usuario.
- [ ] Completar presupuestos semanales/personalizados, historial, alertas/proyecciones y movimientos previstos separados de confirmados.
- [ ] Añadir ingresos recurrentes, pagos parciales, intereses, compras a cuotas y tratamiento correcto de pagos de tarjeta.
- [ ] Evitar duplicar una recurrencia contra un movimiento bancario/manual.

### Fase 16 — Estadísticas e informes
- [~] Reportes de movimiento PDF/Excel/CSV; el dashboard resume categorías del período.
- [ ] Añadir gráficas por período, categoría, cuenta, flujo de caja, patrimonio, ahorro, deudas, comercios y metas, con tooltips y datos reales.
- [ ] Mejorar la identidad visual de PDF/Excel y permitir interacción con movimientos fuente.
- [ ] Implementar importación CSV primero; PDF/Excel solo tras definir formatos y validación, sin modificar datos hasta vista previa/confirmación.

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
- [ ] Implementar cola de escritura y sincronización de cuentas, categorías, presupuestos, metas/aportes, deudas, contactos/reglas, pendientes y preferencias.
- [ ] Implementar migraciones, borrados/conflictos, reintentos acotados, indicadores y restauración en dispositivo nuevo.
- [!] La ejecución en segundo plano depende de restricciones Android; documentar límites y probar revocaciones/reinicio físicamente.

### Fase 19 — Seguridad
- [~] Contraseñas con bcrypt, sesiones rotatorias, HTTPS, aislamiento backend, token y SQLite cifrados, sin credenciales bancarias.
- [ ] Añadir PIN opcional/biometría usando APIs seguras, bloqueo automático y contenido financiero oculto en recientes/notificaciones.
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
- [x] Estado actual: `flutter analyze` limpio, `flutter test` (16) aprobadas y `npm test` backend (26) aprobado, incluida instancia MongoDB efímera.
- [x] Compilar el APK ARM64 release y verificar firma v2, paquete, versión y ABI.
- [ ] Ejecutar auditoría de dependencias/vulnerabilidades.
- [ ] Añadir pruebas focalizadas para metas, reservas, transferencias, categorización, deduplicación, offline, conflictos y validadores nuevos.
- [ ] Documentar el alcance/limitaciones de la auditoría de dependencias.
- [!] Pruebas Kotlin, banca y biometría requieren entorno/dispositivo apropiado.

### Fases 25–27 — Release, continuidad y reporte
- [x] APK actual: versión `1.0.3+4`, split ARM64, firma v2 válida con la configuración de release existente; no sustituir ni regenerar la clave.
- [x] Incrementar versión, compilar APK ARM64 release, verificar firma/package/ABI/tamaño e indicar ruta exacta.
- [x] Publicar el avance de transferencias y caché cifrada en GitHub (`8bcdfbc`), sin incluir `.env`, tokens, `key.properties`, keystore ni el lockfile raíz sin seguimiento.
- [ ] Actualizar este documento conforme se implementa y reportar probado, no probado, pendiente y limitaciones físicas sin exagerar compatibilidad.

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
- [x] Conectar edición por reemplazo y reversión compensatoria del ledger desde el detalle de meta; ambos requieren conexión y solo aceptan entradas ya sincronizadas.
- [x] Probar sincronización HTTP autenticada del ledger con servidor simulado: fallo temporal, reintento tras reabrir SQLite y deduplicación de la aportación.
- [x] Corregir el manejo 409 de transferencias: registrar ambas versiones cifradas en la tabla correcta; probar persistencia tras reinicio y resolución conservando local o servidor.
- [x] Implementar normalizador y diccionario inicial de comercios colombianos; sugerir sin autoaplicar categorías desconocidas.
- [x] Añadir reglas de comercio cifradas y aisladas por usuario con preferencias solo esta vez/recordar/preguntar siempre, actualización y olvido explícitos; migración SQLite v8.
- [x] Añadir pruebas para categorías colombianas, desconocidos, precedencia de reglas, cifrado, aislamiento y migración.
- [x] Añadir CRUD offline cifrado y aislado por usuario para contactos con alias, entidad, categoría preferida, nota privada y archivado; integrar la categoría del contacto como sugerencia siempre confirmable.
- [x] Revalidar Flutter: `flutter analyze` limpio y 29 pruebas aprobadas; backend `npm test` con 26 pruebas aprobadas.
- [ ] Siguiente tarea: implementar reglas por destinatario/motivo y su sincronización segura; integrar contactos con transferencias externas pendientes sin inferir motivos.
