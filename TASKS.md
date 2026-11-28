# FinanControl — seguimiento de implementación

Auditoría del repositorio: 28 de noviembre de 2026. Estados basados en archivos y pruebas existentes; una interfaz o un campo no se considera funcionalidad completa.

**Leyenda:** `[x]` implementado y comprobado; `[~]` parcial, con trabajo pendiente; `[ ]` pendiente; `[!]` requiere evidencia externa o prueba física.

## Arquitectura y entrega actual

- [x] Flutter con API Express y MongoDB Atlas; APK de producción ya existente firmado para `com.financontrol.financontrol`.
- [x] El APK usa HTTPS en `https://financontrol-api.onrender.com`; la configuración de producción rechaza hosts privados y HTTP.
- [x] Backend: registro/inicio de sesión, bcrypt, access token breve, refresh token rotatorio guardado como hash, límite de intentos y aislamiento por usuario.
- [x] Movimientos de ingreso/gasto: persistencia SQLite local con payload AES-GCM, clave en almacenamiento seguro, cola de reintentos, idempotencia y archivo de conflictos.
- [x] Registros remotos con validación y aislamiento para categorías, cuentas, tarjetas, presupuestos, metas, deudas, recurrentes y ajustes.
- [x] Exportación de movimientos a PDF, Excel y CSV; dashboard con filtros de período, comparación, resumen, pagos próximos y ocultamiento de saldos.
- [x] El `package-lock.json` raíz sin seguimiento no tiene un `package.json` raíz y no es necesario para las dependencias (que están en `backend/package-lock.json` y `mobile/pubspec.lock`); se conserva intacto.
- [x] Validación de esta continuación: `flutter analyze` limpio, 10 pruebas Flutter aprobadas (5 de períodos y 5 de proyección) y 10 pruebas backend aprobadas.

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
- [ ] Crear normalizador y motor local con reglas generales, personalizadas con prioridad, categorías/subcategorías y sugerencias con nivel de confianza.
- [ ] Añadir diccionario de comercios colombianos y reglas editables.
- [ ] Aprender solo de correcciones explícitas, permitir apagar/aplicar/eliminar aprendizaje y sincronizar reglas con aislamiento por usuario.

### Fase 11 — Contactos y destinatarios
- [ ] Crear CRUD persistente de contactos financieros, alias, entidad, identificador parcial disponible, notas, historial y archivado.
- [ ] Permitir regla por contacto/motivo, recordar solo con consentimiento y preguntar siempre ante ambigüedad.
- [ ] No inferir el motivo de pago por monto o similitud de nombre.

### Fase 12 — Bandeja de revisión
- [ ] Crear bandeja persistente con estado pendiente/confirmado/ignorado/duplicado/vinculado, edición, cuenta y sugerencia de categoría.
- [ ] Mantener confirmación obligatoria por defecto; pendientes no deben modificar saldos, presupuesto ni estadísticas.

### Fase 13 — Transferencias e integridad
- [ ] Añadir modelo/API/almacenamiento para transferencias internas, comisiones separadas, reversión e idempotencia.
- [ ] Conciliar movimientos relacionados sin unir operaciones ambiguas; evitar doble conteo de compras con tarjeta y pago de tarjeta.
- [ ] Probar transferencia de mismo propietario sin alterar ingreso, gasto ni patrimonio.

### Fase 14 — Metas de ahorro
- [~] CRUD remoto básico con nombre, objetivo, ahorrado, aporte mensual estimado y fecha objetivo.
- [x] Añadir simulador no destructivo con progreso, requerimientos diarios/semanales/quincenales/mensuales, proyección de fecha y contexto del flujo neto observado; no crea movimientos ni reservas.
- [ ] Añadir tipos, prioridad, estados, múltiples cuentas, reserva de dinero, aportes/retiros con historial y vinculación opcional a movimientos.
- [ ] Añadir hitos/submetas sin contar dos veces reservas, calendario y timeline de aportes.
- [~] Completar escenarios alternativos, capacidad real de ahorro y viabilidad explicable; el simulador inicial por frecuencia ya existe.
- [ ] Añadir seguimiento esperado/real, metas atrasadas/adelantadas, ordenamiento, filtros, búsqueda y notificaciones configurables.
- [ ] Añadir detalle inmersivo, imágenes locales comprimidas, progreso circular/lineal, animación y estados accesibles.
- [ ] Garantizar con pruebas que reservar/aportar no reduzca patrimonio ni duplique el movimiento, y que un retiro libere la reserva correctamente.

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
- [~] Offline-first y sincronización solo para movimientos; la cola maneja idempotencia/conflictos de movimiento.
- [ ] Persistir y sincronizar cuentas, categorías, presupuestos, metas/aportes, deudas, contactos/reglas, transferencias, pendientes y preferencias.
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
- [x] En esta continuación: `flutter analyze` limpio, `flutter test` (10) y `npm test` backend (10) aprobados.
- [x] Compilar el APK ARM64 release y verificar firma v2, paquete, versión y ABI.
- [ ] Ejecutar auditoría de dependencias/vulnerabilidades.
- [ ] Añadir pruebas focalizadas para metas, reservas, transferencias, categorización, deduplicación, offline, conflictos y validadores nuevos.
- [ ] Documentar el alcance/limitaciones de la auditoría de dependencias.
- [!] Pruebas Kotlin, banca y biometría requieren entorno/dispositivo apropiado.

### Fases 25–27 — Release, continuidad y reporte
- [x] APK actual: versión `1.0.3+4`, split ARM64, firma v2 válida con la configuración de release existente; no sustituir ni regenerar la clave.
- [x] Incrementar versión, compilar APK ARM64 release, verificar firma/package/ABI/tamaño e indicar ruta exacta.
- [ ] Publicar en GitHub únicamente cambios intencionados y sin `.env`, tokens, `key.properties` ni keystore; mantener intacto el lockfile raíz ajeno.
- [ ] Actualizar este documento conforme se implementa y reportar probado, no probado, pendiente y limitaciones físicas sin exagerar compatibilidad.

## Trabajo de esta continuación

- [x] Crear este inventario verificable antes de declarar completitud.
- [x] Implementar el tema Material 3 centralizado y semántica de colores.
- [x] Actualizar composición de acceso, vector de marca y splash claro/oscuro.
- [x] Implementar y probar el simulador inicial de ahorro sin efectos contables.
- [x] Ejecutar análisis y pruebas focalizadas; corregir la expectativa errónea y validar de nuevo.
- [x] Generar y verificar el APK ARM64 `1.0.3+4` con la configuración de firma existente.
