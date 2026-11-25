# Odoo Connect

[![Odoo 18.0](https://img.shields.io/badge/Odoo-18.0-714B67?style=flat-square&logo=odoo&logoColor=white)](https://www.odoo.com/)
[![Flutter 3.x](https://img.shields.io/badge/Flutter-3.x-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev/)
[![Docker Compose](https://img.shields.io/badge/Docker-Compose-2496ED?style=flat-square&logo=docker&logoColor=white)](./docker/docker-compose.yml)
[![App License: MIT](https://img.shields.io/badge/App%20License-MIT-green?style=flat-square)](./LICENSE)
[![Addon License: LGPL--3.0](https://img.shields.io/badge/Addon%20License-LGPL--3.0-blue?style=flat-square)](https://www.gnu.org/licenses/lgpl-3.0.html)

**Odoo Connect** es una solución open source de mensajería corporativa *self-hosted* y *white-label* para **Odoo 18**, compuesta por una aplicación móvil en **Flutter** (Android e iOS) y un addon oficial para Odoo 18 (`odoo_connect`).

Su objetivo es reemplazar herramientas informales como WhatsApp en la comunicación interna empresarial y superar las limitaciones de notificaciones en segundo plano de la PWA de Odoo Discuss, manteniendo todos los mensajes dentro de tu propio servidor Odoo y utilizando tu propia cuenta de Firebase para notificaciones push.

---

## Características principales

- **100% Self-Hosted y White-Label:** cada empresa compila su propia app con su nombre, ícono, colores, `applicationId` y proyecto Firebase.
- **Multi-servidor y 2FA:** inicio de sesión con usuario/contraseña o **Odoo API Keys**, con soporte para múltiples perfiles cifrados en el dispositivo.
- **Mensajería en tiempo real:** integración con `discuss.channel` mediante JSON-RPC y **WebSocket (`/websocket`)** de Odoo 18.
- **Chat corporativo completo:** renderizado limpio de HTML (`@menciones`, mensajes de chatter), adjuntos (imágenes/documentos), **notas de voz** y cola offline.
- **Notificaciones Push nativas (FCM HTTP v1):** entrega confiable en *foreground*, *background* y app cerrada, con registro multi-dispositivo (`odoo_connect.device`).
- **VoIP opcional (v2):** controlado mediante el flag de compilación `ENABLE_VOIP` (desactivado por defecto en v1).

---

## Arquitectura

```mermaid
flowchart LR
    App["App Flutter (Android / iOS)"]
    WS["Odoo 18 WebSocket (/websocket)"]
    RPC["Odoo 18 JSON-RPC (/web, /odoo_connect)"]
    Discuss["Odoo Discuss (discuss.channel / mail.message)"]
    Addon["Addon odoo_connect (odoo_connect.device)"]
    FCM["Firebase Cloud Messaging (HTTP v1 API)"]
    Device["Notificación Push en Dispositivo"]

    App <-->|"Mensajes en tiempo real"| WS
    App <-->|"Auth, historial, adjuntos y registro FCM"| RPC
    RPC --> Discuss
    WS --> Discuss
    Discuss -->|"Hook al crear mensaje"| Addon
    Addon -->|"OAuth2 Service Account"| FCM
    FCM -->|"Push en background / terminated"| Device
    Device -.->|"Al tocar abre el canal"| App
```

---

## Quickstart en 3 pasos

### Paso 1: Levantar Odoo 18 con Docker

Desde la raíz del proyecto (`odoo_connect/`):

```bash
cd docker
docker compose up -d --build
```

Esto inicia:
- **PostgreSQL 16** (`postgres:16-alpine`) con healthcheck y volumen persistente `odoo-db-data`.
- **Odoo 18.0** (construido desde [`docker/Dockerfile`](./docker/Dockerfile) con `google-auth` y `requests` preinstalados) en `http://localhost:8069` (y puerto gevent `8072`), montando `../odoo_addon` en `/mnt/extra-addons`.

### Paso 2: Instalar y configurar el addon `odoo_connect`

1. Abre `http://localhost:8069` y crea tu base de datos de Odoo 18 (o selecciona una existente).
2. Activa el **Modo desarrollador** en **Ajustes**.
3. Ve a **Aplicaciones → Actualizar lista de aplicaciones**, busca **Odoo Connect** (`odoo_connect`) e instálalo.
4. Para habilitar notificaciones push nativas, sigue la [Guía de configuración de Firebase](./docs/FIREBASE_SETUP.md) y pega la **Service Account JSON** en **Odoo 18 → Ajustes → Odoo Connect**.

### Paso 3: Ejecutar o compilar la app Flutter

1. Coloca tu `google-services.json` en `app/android/app/google-services.json` (Android) y/o `GoogleService-Info.plist` en `app/ios/Runner/GoogleService-Info.plist` (iOS).
2. Ejecuta en modo desarrollo o compila tu APK *white-label*:

```bash
cd app
flutter pub get
flutter run --dart-define=DEFAULT_ODOO_URL="http://10.0.2.2:8069"
```

Para generar una APK *release* personalizada para tu empresa (localmente o mediante GitHub Actions), consulta la [Guía de compilación White-Label](./docs/WHITELABEL_BUILD.md).

---

## Estructura del repositorio

```text
odoo_connect/
├── app/                          # Aplicación móvil Flutter (Clean Architecture + Riverpod)
├── odoo_addon/
│   └── odoo_connect/             # Addon oficial instalable en Odoo 18
├── docker/
│   ├── Dockerfile                # Imagen Odoo 18.0 con google-auth y requests
│   ├── docker-compose.yml        # Entorno Odoo 18 + PostgreSQL 16
│   └── odoo.conf                 # Configuración base de Odoo 18
├── docs/
│   ├── REQUIREMENTS.md           # Documento completo de requisitos funcionales y técnicos
│   ├── FIREBASE_SETUP.md         # Configuración paso a paso de Firebase / FCM HTTP v1 / APNs
│   └── WHITELABEL_BUILD.md       # Personalización de marca y compilación APK/AAB
├── .github/workflows/
│   ├── ci.yml                    # CI para addon Odoo (Python/XML) y app Flutter (analyze/test)
│   └── build-apk.yml             # Workflow manual para compilar APK white-label
├── .gitignore
├── LICENSE
└── README.md
```

---

## Documentación

- [Documento de Requisitos (`docs/REQUIREMENTS.md`)](./docs/REQUIREMENTS.md)
- [Configuración de Firebase y Push FCM HTTP v1 (`docs/FIREBASE_SETUP.md`)](./docs/FIREBASE_SETUP.md)
- [Guía de Personalización y Compilación White-Label (`docs/WHITELABEL_BUILD.md`)](./docs/WHITELABEL_BUILD.md)

---

## Licencias

- **Aplicación móvil Flutter (`app/`) y documentación:** licenciada bajo **MIT License** — ver [`LICENSE`](./LICENSE).
- **Addon de Odoo 18 (`odoo_addon/odoo_connect/`):** licenciado bajo **LGPL-3.0** (GNU Lesser General Public License v3.0), en conformidad con las convenciones del ecosistema Odoo.
