# Configuración de Firebase (FCM HTTP v1) — Odoo Connect

Odoo Connect utiliza **Firebase Cloud Messaging (FCM) HTTP v1 API** para entregar notificaciones push nativas en **Android** e **iOS** cuando la aplicación está en primer plano, segundo plano o cerrada.

Cada empresa u organización debe crear **su propio proyecto de Firebase** para mantener el control total de sus credenciales y cumplir con el modelo *self-hosted / white-label*.

> [!IMPORTANT]
> **Nunca** subas `google-services.json`, `GoogleService-Info.plist`, llaves `.p8` ni el archivo JSON de la cuenta de servicio (`service-account*.json`) al repositorio Git. Todos estos archivos están bloqueados en `.gitignore`.

---

## Prerrequisitos

1. Una cuenta de Google con acceso a [Firebase Console](https://console.firebase.google.com/).
2. El `applicationId` (Android) y/o `Bundle ID` (iOS) definido para tu compilación *white-label* (por ejemplo, `com.miempresa.chat`).
3. Para iOS: una cuenta activa en **Apple Developer Program** para generar la llave APNs (`.p8`).
4. Acceso de administrador a tu instancia de **Odoo 18** con el addon `odoo_connect` instalado.

---

## Paso 1: Crear el proyecto en Firebase

1. Ingresa a [Firebase Console](https://console.firebase.google.com/) y haz clic en **Agregar proyecto** (*Create a project*).
2. Asigna un nombre descriptivo (ejemplo: `MiEmpresa Odoo Connect`).
3. *(Opcional)* Desactiva Google Analytics si no lo necesitas para mensajería interna y haz clic en **Crear proyecto**.

---

## Paso 2: Configurar Android (`google-services.json`)

1. En el panel general del proyecto Firebase, haz clic en el ícono de **Android** para registrar una nueva aplicación.
2. En **Nombre del paquete de Android** (*Android package name*), ingresa exactamente el `applicationId` de tu app (ejemplo: `com.miempresa.odooconnect`).
   > El `applicationId` debe coincidir con el configurado en tu proyecto Android antes de compilar la APK. Consulta la [Guía de White-Label](./WHITELABEL_BUILD.md).
3. *(Opcional)* Ingresa un sobrenombre de la app y la huella SHA-1 (no obligatoria para FCM básico).
4. Haz clic en **Registrar app** y descarga el archivo **`google-services.json`**.

### Dónde colocar `google-services.json`

- **Compilación local:** copia el archivo en:
  ```text
  app/android/app/google-services.json
  ```
- **Compilación con GitHub Actions:** codifica el archivo en Base64 y guárdalo como secreto del repositorio con el nombre `GOOGLE_SERVICES_JSON_B64`:
  ```bash
  base64 -w 0 app/android/app/google-services.json
  ```
  *(En macOS usa `base64 -i app/android/app/google-services.json | tr -d '\n'`.)*

---

## Paso 3: Configurar iOS (`GoogleService-Info.plist` + APNs `.p8`)

### 3.1 Generar la llave APNs (`.p8`) en Apple Developer

1. Ingresa a [Apple Developer Portal](https://developer.apple.com/account/) → **Certificates, Identifiers & Profiles** → **Keys**.
2. Haz clic en **+** para crear una nueva llave:
   - **Key Name:** por ejemplo, `Odoo Connect APNs`.
   - Marca la casilla **Apple Push Notifications service (APNs)**.
3. Haz clic en **Continue** → **Register** y descarga el archivo **`.p8`** (solo se puede descargar una vez).
4. Anota el **Key ID** (10 caracteres) y tu **Team ID** (disponible en *Membership details*).

### 3.2 Registrar la app iOS en Firebase y subir el `.p8`

1. En Firebase Console, haz clic en **Agregar app** → **iOS**.
2. Ingresa tu **ID del paquete de Apple** (*Bundle ID*, ejemplo: `com.miempresa.odooconnect`).
3. Descarga **`GoogleService-Info.plist`** y colócalo en:
   ```text
   app/ios/Runner/GoogleService-Info.plist
   ```
   *(Asegúrate de añadirlo también desde Xcode al target `Runner` si compilas localmente en macOS).*
4. Ve a **Configuración del proyecto** (ícono de engranaje) → pestaña **Cloud Messaging** → sección **Configuración de la app de Apple**.
5. En **Clave de autenticación de APNs**, haz clic en **Subir**, selecciona tu archivo `.p8` e ingresa el **Key ID** y el **Team ID**.

---

## Paso 4: Generar la Service Account JSON para Odoo 18 (FCM HTTP v1)

Odoo 18 utiliza la API moderna **FCM HTTP v1** mediante tokens OAuth2 generados con una cuenta de servicio de Google Cloud (el antiguo *Legacy Server Key* ya fue retirado por Google).

1. En Firebase Console, abre **Configuración del proyecto** → pestaña **Cuentas de servicio** (*Service accounts*).
2. Verifica que esté seleccionado **Firebase Admin SDK** y haz clic en **Generar nueva clave privada** (*Generate new private key*).
3. Confirma en **Generar clave** para descargar un archivo `.json` (ejemplo: `mi-proyecto-firebase-adminsdk-xxxxx.json`).
4. Asegúrate de que la API esté habilitada en Google Cloud:
   - Ve a **Configuración del proyecto** → **Cloud Messaging**.
   - Verifica que **Firebase Cloud Messaging API (V1)** aparezca como **Habilitada**. Si está deshabilitada, sigue el enlace a Google Cloud Console para activarla.

---

## Paso 5: Configurar credenciales en Odoo 18

1. Inicia sesión en tu instancia de Odoo 18 como **Administrador**.
2. Asegúrate de tener instaladas las dependencias Python requeridas por el addon (`google-auth` y `requests`):
   - Si utilizas el `docker/docker-compose.yml` de este repositorio, `docker/Dockerfile` ya preinstala `google-auth>=2.29.0` y `requests>=2.31.0` automáticamente al construir la imagen (`docker compose up -d --build`).
   - En instalaciones nativas (virtualenv) o servidores propios, ejecuta `pip install google-auth requests`.
3. En Odoo, ve a **Ajustes → Odoo Connect** (`Settings → Odoo Connect`).
4. Activa la opción de **Notificaciones Push (FCM)**.
5. Pega el contenido completo del archivo JSON de la cuenta de servicio (o cárgalo en el campo correspondiente según la vista de configuración).
6. Haz clic en **Guardar**.

### Validar la configuración

1. Inicia sesión desde la app móvil **Odoo Connect** con un usuario válido para que el dispositivo quede registrado en `odoo_connect.device`.
2. Regresa a **Odoo 18 → Ajustes → Odoo Connect** y pulsa el botón **Enviar notificación de prueba**.
3. Si la configuración es correcta, recibirás la notificación push de prueba en el dispositivo registrado.

---

## Solución de problemas frecuentes

| Síntoma | Causa probable | Solución |
| :--- | :--- | :--- |
| Error `403` o `PERMISSION_DENIED` al enviar desde Odoo | La API **Firebase Cloud Messaging API (V1)** no está habilitada o el JSON pertenece a otro proyecto | Habilita la API V1 en Google Cloud Console y verifica el `project_id` del JSON |
| Error `UNREGISTERED` en logs de Odoo | El token FCM expiró o la app fue desinstalada | El addon `odoo_connect` desactiva automáticamente el token inválido |
| No llegan push en Android 13+ | Permiso `POST_NOTIFICATIONS` denegado | Otorga permisos de notificaciones en los ajustes del sistema del teléfono |
| No llegan push en iOS | Falta llave `.p8` en Firebase o *Push Notifications* capability en Xcode | Revisa el Paso 3 y activa *Push Notifications* + *Background Modes (Remote notifications)* en Xcode |
