# Documento de Requisitos — Odoo Connect

## 1. Información general

| Campo | Valor |
| :--- | :--- |
| **Nombre del proyecto** | Odoo Connect |
| **Tipo** | Solución Open Source de mensajería corporativa *self-hosted / white-label* (App Flutter + Addon Odoo 18) |
| **Plataformas objetivo** | Android (APK/AAB) e iOS |
| **Versión de Odoo objetivo** | Odoo 18.0 (Community y Enterprise) |
| **Versión del documento** | 2.0 |
| **Estado** | En revisión |
| **Licencia propuesta** | MIT / Apache-2.0 (App Flutter) y LGPL-3.0 (Addon Odoo) |
| **Objetivo principal** | Reemplazar WhatsApp en la comunicación interna corporativa y superar las limitaciones de notificaciones de la PWA de Odoo Discuss, permitiendo que cada empresa compile y despliegue su propia app con su proyecto de Firebase. |

---

## 2. Objetivos y alcance

### 2.1 Objetivo general
Proveer un repositorio open source listo para que cualquier empresa o equipo de TI pueda:
1. Instalar un módulo ligero en su instancia de **Odoo 18** para gestionar tokens de dispositivos y enviar notificaciones push vía Firebase Cloud Messaging (FCM HTTP v1).
2. Personalizar (*white-label*) y compilar su propia aplicación móvil Flutter conectada a su servidor Odoo (o a múltiples servidores), ofreciendo mensajería corporativa en tiempo real, notificaciones push confiables y, de forma opcional, llamadas VoIP.

### 2.2 Alcance incluido — v1.0 (MVP Corporativo)
- **White-label / Configuración por build:** nombre de app, ícono, colores y soporte opcional de URL/DB preconfigurada (`DEFAULT_ODOO_URL`, `DEFAULT_ODOO_DB`).
- **Autenticación dinámica multi-servidor** con usuario/contraseña o **Odoo API Keys** (compatible con cuentas con 2FA).
- **Gestión de múltiples perfiles** de servidor guardados de forma cifrada.
- **Listado y gestión de canales** (`discuss.channel`) con estado en tiempo real vía WebSocket (`/websocket`).
- **Chat corporativo:** texto, renderizado HTML limpio (menciones `@usuario` y mensajes de chatter), adjuntos (imágenes comprimidas, documentos) y **notas de voz**.
- **Modo offline básico:** caché local de conversaciones/mensajes y cola de reenvío.
- **Notificaciones push nativas (FCM)** en foreground, background y terminated.
- **Addon oficial para Odoo 18 (`odoo_connect`):** modelo multi-dispositivo por usuario y disparo automático de notificaciones FCM HTTP v1 al crearse mensajes en `discuss.channel`.
- **Entorno Docker** (`docker-compose.yml`) con Odoo 18 CE preconfigurado para pruebas y contribuciones.

### 2.3 Alcance opcional / v2.0 (Feature Flag `ENABLE_VOIP`)
- **Llamadas VoIP** integradas con el sistema operativo (CallKit en iOS y pantalla nativa en Android vía `flutter_callkit_incoming`) con señalización WebRTC (idealmente alineada a `discuss.channel.rtc.session` de Odoo 18 o servidor configurable).
- Desactivado por defecto en v1 (`ENABLE_VOIP=false`) para no obligar a las empresas a desplegar infraestructura TURN/WebRTC si solo desean mensajería.

### 2.4 Fuera de alcance
- Módulos de Odoo distintos a Discuss/Messaging (Ventas, Inventario, Contabilidad, etc.).
- Videollamadas grupales masivas.
- Llamadas hacia redes telefónicas tradicionales (PSTN).
- Infraestructura centralizada/SaaS operada por el mantenedor del repositorio (cada empresa compila su APK y gestiona su Firebase).

---

## 3. Actores y usuarios

| Actor | Descripción |
| :--- | :--- |
| **Colaborador (Usuario final)** | Empleado con cuenta en la instancia corporativa de Odoo 18 que usa la app para comunicarse. |
| **Administrador de Odoo / TI** | Instala el addon `odoo_connect` en Odoo 18, configura las credenciales de servicio Firebase (JSON) y compila/distribuye la APK corporativa. |
| **Contribuidor Open Source** | Desarrollador que levanta el entorno local con Docker para mejorar la app o el addon. |

---

## 4. Requisitos funcionales — App Flutter

### RF-01 — Autenticación dinámica y soporte corporativo
- **Descripción:** El usuario puede autenticarse introduciendo URL del servidor Odoo, base de datos, usuario y contraseña o **API Key de Odoo**.
- **Criterios de aceptación:**
  - [ ] Si existen `DEFAULT_ODOO_URL` y `DEFAULT_ODOO_DB` definidos en el build *white-label*, los campos se prellenan (con opción de ocultarlos o permitir modo avanzado multi-servidor).
  - [ ] Validación de URL (`http://` o `https://`), soportando dominios web, IPs y `localhost`.
  - [ ] Advertencia visual cuando se usa HTTP sin TLS o una IP local/`localhost`.
  - [ ] Soporte de autenticación mediante contraseña estándar o API Key de Odoo 18 (necesario cuando el usuario tiene 2FA activo).
  - [ ] Mensajes de error claros para credenciales inválidas, servidor inaccesible o addon `odoo_connect` no instalado.
  - [ ] Estado de carga en el botón de login para evitar envíos duplicados.

### RF-02 — Persistencia y multi-perfil
- **Descripción:** Guardar varios perfiles de servidor y cambiar entre ellos sin reintroducir credenciales.
- **Criterios de aceptación:**
  - [ ] URL, DB y usuario se persisten localmente; `session_id` y credenciales/API Key se cifran con `flutter_secure_storage`.
  - [ ] Selección rápida y eliminación de perfiles desde login o configuración.
  - [ ] Rehidratación automática de sesión al abrir la app y renovación transparente si expira la cookie de sesión.

### RF-03 — Listado de conversaciones (Odoo 18 Discuss)
- **Descripción:** Mostrar los canales de `discuss.channel` (canales públicos/privados, grupos y chats directos) del usuario autenticado.
- **Criterios de aceptación:**
  - [ ] Consulta a `discuss.channel` en Odoo 18 separando o filtrando canales y mensajes directos.
  - [ ] Muestra avatar/ícono, nombre del canal, vista previa del último mensaje (texto limpio sin etiquetas HTML crudas), timestamp y contador de no leídos.
  - [ ] Actualización en tiempo real mediante **WebSocket (`/websocket`)** de Odoo 18 cuando la app está activa, más soporte de *pull-to-refresh*.
  - [ ] Estados de carga, lista vacía, sin conexión (leyendo desde caché local) y error.

### RF-04 — Pantalla de chat corporativo
- **Descripción:** Leer y enviar mensajes enriquecidos dentro de un canal de Odoo 18.
- **Criterios de aceptación:**
  - [ ] Lista cronológica de mensajes con paginación/scroll infinito.
  - [ ] Renderizado limpio del cuerpo HTML de `mail.message` (párrafos, enlaces, negritas, `@menciones` y referencias del chatter).
  - [ ] Envío de mensajes vía JSON-RPC (`message_post` sobre `discuss.channel`).
  - [ ] Envío y visualización de adjuntos (imágenes con compresión opcional y documentos) mediante `/web/content/<attachment_id>`.
  - [ ] Grabación y reproducción de **notas de voz** enviadas como adjunto de audio en `mail.message`.
  - [ ] Cola local offline: si no hay señal, el mensaje queda pendiente y se reintenta al recuperar conectividad.

### RF-05 — Notificaciones push (FCM)
- **Descripción:** Recibir notificaciones push nativas en cualquier estado de la app (foreground, background, terminated).
- **Criterios de aceptación:**
  - [ ] Inicialización con `firebase_core` y `firebase_messaging` usando el proyecto Firebase de la empresa.
  - [ ] Al iniciar sesión, la app registra su token FCM, plataforma (`android`/`ios`) e identificador de dispositivo en el endpoint del addon `odoo_connect`.
  - [ ] Solicitud de permisos en Android 13+ (`POST_NOTIFICATIONS`) e iOS.
  - [ ] **Foreground:** notificación local vía `flutter_local_notifications` (suprimida si el usuario ya está viendo ese canal).
  - [ ] **Background / Terminated:** al tocar la notificación, `go_router` navega directamente al `channel_id` correspondiente.
  - [ ] Refresco automático del token (`onTokenRefresh`) y baja del dispositivo al cerrar sesión.

### RF-06 — Configuración y branding *White-Label*
- **Descripción:** Preferencias del usuario y personalización por empresa en tiempo de compilación.
- **Criterios de aceptación:**
  - [ ] Cambiar perfil activo o cerrar sesión (desregistrando el token FCM en Odoo).
  - [ ] Activar/desactivar sonido/vibración de notificaciones.
  - [ ] Forzar sincronización manual de token FCM y ver estado de conexión (WebSocket / Addon Odoo).
  - [ ] Archivo de configuración centralizado + script/workflow para generar APK personalizada con ícono, nombre y `applicationId` de la empresa.

### RF-07 — Llamadas VoIP (Opcional — v2.0 / `ENABLE_VOIP`)
- **Descripción:** Recibir y realizar llamadas VoIP integradas con el sistema operativo cuando la empresa habilite el módulo.
- **Criterios de aceptación:**
  - [ ] Controlado por flag de compilación (`ENABLE_VOIP`).
  - [ ] Integración con pantalla nativa de llamada entrante (CallKit en iOS y ConnectionService/Full-Screen Intent en Android vía `flutter_callkit_incoming`).
  - [ ] Pantalla de llamada con avatar, nombre, mute, altavoz, contestar y colgar.
  - [ ] Señalización WebRTC con servidores STUN/TURN configurables (evaluando compatibilidad con `discuss.channel.rtc.session` de Odoo 18).
  - [ ] Manejo de estados: sonando, conectada, rechazada, finalizada y pérdida de red.

---

## 5. Requisitos funcionales — Addon Odoo 18 (`odoo_connect`)

### RA-01 — Registro multi-dispositivo por usuario
- Modelo `odoo_connect.device` asociado a `res.users` (`One2many`) con campos: `user_id`, `fcm_token` (único), `platform` (`android`/`ios`), `device_name`, `active`, `last_seen`.
- Endpoints JSON-RPC autenticados (`/odoo_connect/device/register` y `/odoo_connect/device/unregister`) accesibles para usuarios internos estándar sin requerir permisos de escritura directos sobre `res.users`.

### RA-02 — Configuración de Firebase en Odoo
- Pantalla en **Ajustes → Odoo Connect** (`res.config.settings`) para cargar la cuenta de servicio de Firebase (JSON) y habilitar/deshabilitar notificaciones push.
- Botón de prueba ("Enviar notificación de prueba") para validar la configuración desde Odoo.

### RA-03 — Envío de Push vía FCM HTTP v1
- Al crearse un `mail.message` en un `discuss.channel`:
  - Identificar a los miembros del canal con las mismas reglas que Odoo Discuss (excluyendo al autor, respetando silencios por canal y por usuario, y "solo menciones" en canales públicos), reutilizando `discuss.channel._notify_thread_by_web_push`.
  - Enviar notificación push vía **Firebase Cloud Messaging HTTP v1 API** con payload de datos (`channel_id`, `message_id`, `author_name`, `preview`).
  - Desactivar automáticamente tokens inválidos o expirados (`UNREGISTERED`, o `INVALID_ARGUMENT` solo cuando el error se refiere al token) y archivar por cron los tokens sin actividad en 270 días.
  - Ejecución asíncrona/no bloqueante (cola o hilo seguro) para no ralentizar el envío de mensajes en Odoo Web.

---

## 6. Requisitos no funcionales

| ID | Requisito | Descripción |
| :--- | :--- | :--- |
| RNF-01 | **Arquitectura** | Clean Architecture pragmática por features (`data` / `domain` / `presentation`) con Riverpod. |
| RNF-02 | **Rendimiento** | Arranque en < 3 s; lista de canales visible desde caché en < 1 s y sincronizada en < 2 s en red local. |
| RNF-03 | **Seguridad** | Secretos locales en `flutter_secure_storage`. Sin secretos privados embebidos en `.env` de la app. HTTPS recomendado con advertencia en HTTP. |
| RNF-04 | **Manejo de errores** | Uso de `Either` (`fpdart`) o clases selladas (`sealed class Result<T>`) con mensajes amigables al usuario. |
| RNF-05 | **Internacionalización** | Soporte inicial `es` y `en` con `flutter_localizations`. |
| RNF-06 | **Diseño** | Material 3 con tema claro/oscuro y paleta personalizable por empresa. |
| RNF-07 | **Calidad de código** | `flutter analyze` limpio (`flutter_lints`); addon Odoo cumpliendo convenciones OCA/Odoo 18. |
| RNF-08 | **Testing** | Unit tests para repositorios/cliente Odoo, widget tests para flujos clave y tests Python para el addon Odoo. |
| RNF-09 | **Compatibilidad** | Android 8.0+ (API 26), iOS 14+ y Odoo 18.0. |
| RNF-10 | **Reproducibilidad** | `README.md` paso a paso + `docker-compose.yml` funcional + GitHub Actions para CI y build de APK. |

---

## 7. Stack técnico

| Componente | Tecnología |
| :--- | :--- |
| **App móvil** | Flutter (Dart 3.x) |
| **Estado** | Riverpod (`flutter_riverpod`) |
| **Navegación** | `go_router` |
| **Cliente Odoo 18** | Cliente propio sobre `dio` (JSON-RPC) + `web_socket_channel` (`/websocket`) |
| **Renderizado HTML** | `flutter_html` (o parser ligero sanitizado) |
| **Audio / Adjuntos** | `record` + `just_audio` + `image_picker` / `file_picker` |
| **Push** | `firebase_core` + `firebase_messaging` + `flutter_local_notifications` |
| **Persistencia** | `flutter_secure_storage` + `hive` (caché offline) + `shared_preferences` |
| **VoIP (v2 opcional)** | `flutter_callkit_incoming` + `flutter_webrtc` |
| **Addon Odoo 18** | Python 3.10+, Odoo 18 ORM, `google-auth` + `requests` (FCM HTTP v1) |
| **Infra local / CI** | Docker Compose (Odoo 18 + PostgreSQL 16) + GitHub Actions |

---

## 8. Estructura del monorepo

```text
odoo_connect/
├── app/                          # Aplicación Flutter
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app.dart
│   │   ├── core/                 # config (white-label), router, theme, network (dio/ws), utils
│   │   ├── data/                 # models, repositories, services (odoo_rpc, push, storage)
│   │   ├── features/             # auth, channels, chat, calls (opcional), settings
│   │   └── shared/               # widgets reutilizables
│   ├── test/
│   └── pubspec.yaml
├── odoo_addon/
│   └── odoo_connect/             # Módulo instalable en Odoo 18
│       ├── __manifest__.py
│       ├── models/               # odoo_connect_device.py, discuss_channel.py, fcm_service.py, res_config_settings.py
│       ├── controllers/          # main.py (register/unregister device)
│       ├── security/             # ir.model.access.csv
│       ├── views/                # res_config_settings_views.xml
│       └── tests/
├── docker/
│   └── docker-compose.yml        # Odoo 18 CE + Postgres + montaje de odoo_addon
├── docs/
│   ├── REQUIREMENTS.md
│   ├── FIREBASE_SETUP.md
│   └── WHITELABEL_BUILD.md
├── .github/workflows/            # CI (analyze/test) y build de APK
└── README.md
```

---

## 9. Criterios de aceptación globales (v1.0)

- [ ] `docker compose up` levanta Odoo 18 CE con el addon `odoo_connect` instalado.
- [ ] Login exitoso contra Odoo 18 (usuario/contraseña y API Key).
- [ ] Listado de `discuss.channel` y envío/recepción de mensajes en tiempo real vía WebSocket.
- [ ] Mensajes HTML, adjuntos y notas de voz funcionan entre la app y Odoo Web.
- [ ] Al enviar un mensaje desde Odoo Web con la app cerrada, llega la notificación push y al tocarla abre el canal correcto.
- [ ] Al cerrar sesión se desregistra el token y dejan de llegar notificaciones.
- [ ] `flutter analyze`, `flutter test` y tests del addon Odoo pasan sin errores.
- [ ] Un tercero puede compilar su propia APK *white-label* siguiendo únicamente la documentación.

---

## 10. Riesgos y mitigaciones

| Riesgo | Impacto | Mitigación |
| :--- | :--- | :--- |
| Cambios en payloads internos de `/websocket` de Odoo 18 | Medio | Encapsular el protocolo en un servicio dedicado con fallback a polling ligero. |
| Tokens FCM expirados o múltiples dispositivos por usuario | Alto | Modelo `odoo_connect.device` (`One2many`) y limpieza automática ante errores de FCM. |
| Bloqueo del envío de mensajes en Odoo por latencia de FCM | Alto | Envío push con timeout corto y ejecución asíncrona (hilo/cola) con manejo de excepciones. |
| Dificultad para compilar APK/IPA por empresas sin experiencia en Flutter | Medio | Workflow de GitHub Actions preconfigurado y guía paso a paso de *white-label*. |
| Complejidad de VoIP/CallKit/TURN retrasando el lanzamiento | Alto | Aislar VoIP tras `ENABLE_VOIP` y liberarlo en v2.0 tras estabilizar v1.0. |
