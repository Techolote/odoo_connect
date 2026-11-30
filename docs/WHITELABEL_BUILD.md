# Guía de Compilación White-Label — Odoo Connect

Odoo Connect está diseñado para que cada empresa pueda personalizar su identidad visual, preconfigurar la conexión a su servidor Odoo 18 y compilar su propia aplicación móvil (APK/AAB para Android o IPA para iOS) sin depender de servicios externos de terceros.

---

## 1. Parámetros de personalización disponibles

### Variables en tiempo de compilación (`--dart-define`)

Puedes inyectar la configuración corporativa al compilar sin modificar código fuente mediante flags `--dart-define`:

| Variable | Tipo | Valor por defecto | Descripción |
| :--- | :--- | :--- | :--- |
| `APP_NAME` | `String` | `Odoo Connect` | Nombre visible de la app en pantalla de inicio y login |
| `DEFAULT_ODOO_URL` | `String` | `""` (vacío) | URL corporativa prellenada en el login (ej. `https://odoo.miempresa.com`) |
| `DEFAULT_ODOO_DB` | `String` | `""` (vacío) | Base de datos de Odoo prellenada en el login (opcional) |
| `PRIMARY_COLOR` | `String` | `""` (tema base) | Color primario en formato hexadecimal (ej. `#0F4C81`) |
| `ENABLE_VOIP` | `bool` | `false` | Habilita las funciones experimentales de llamadas VoIP (v2 opcional) |

> [!TIP]
> Si `DEFAULT_ODOO_URL` y `DEFAULT_ODOO_DB` se dejan vacíos, los usuarios podrán escribir libremente cualquier servidor Odoo o gestionar múltiples perfiles corporativos.

---

## 2. Personalización de identidad nativa (Nombre, `applicationId`, Ícono y Colores)

Para publicar o distribuir una app independiente por empresa (por ejemplo en Google Play, App Store o distribución interna MDM), personaliza los siguientes elementos antes de compilar:

### 2.1 Cambiar el `applicationId` (Android) y `Bundle ID` (iOS)

1. **Android:** abre `app/android/app/build.gradle` (o `build.gradle.kts`) y actualiza `applicationId` en `defaultConfig`:
   ```groovy
   defaultConfig {
       applicationId "com.miempresa.odooconnect"
       ...
   }
   ```
   Asegúrate de que este valor coincida exactamente con el paquete registrado en `google-services.json` (ver [Guía de Firebase](./FIREBASE_SETUP.md)).
2. **iOS:** abre `app/ios/Runner.xcodeproj` en Xcode → pestaña **Signing & Capabilities** → actualiza **Bundle Identifier** (por ejemplo, `com.miempresa.odooconnect`) para que coincida con `GoogleService-Info.plist`.

### 2.2 Cambiar el nombre visible en el launcher del sistema operativo

- **Android:** edita `android:label` en `app/android/app/src/main/AndroidManifest.xml`:
  ```xml
  <application
      android:label="MiEmpresa Chat"
      ...>
  ```
- **iOS:** edita `CFBundleDisplayName` y `CFBundleName` en `app/ios/Runner/Info.plist`:
  ```xml
  <key>CFBundleDisplayName</key>
  <string>MiEmpresa Chat</string>
  ```

### 2.3 Cambiar el ícono de la aplicación

Reemplaza los recursos de ícono en las carpetas nativas o utiliza `flutter_launcher_icons`:

- **Android:** reemplaza `ic_launcher.png` dentro de `app/android/app/src/main/res/mipmap-*/` (o configura `AppIcon` / adaptive icon en `mipmap-anydpi-v26`).
- **iOS:** reemplaza las imágenes dentro de `app/ios/Runner/Assets.xcassets/AppIcon.appiconset/`.
- **Alternativa automatizada (ya configurada):** `flutter_launcher_icons` está en `app/pubspec.yaml`. Reemplaza `app/assets/icon/app_icon.png` (1024x1024 px, sin transparencia), `app_icon_foreground.png` (dibujo con fondo transparente, para el ícono adaptativo de Android) y `app_icon_background.png`, y ejecuta:
  ```bash
  cd app
  dart run flutter_launcher_icons
  ```

### 2.4 Personalizar el color primario

Puedes personalizar la paleta corporativa pasando `--dart-define=PRIMARY_COLOR="#0F4C81"` al compilar o editando el esquema de colores en `app/lib/core/theme/` (Material 3 `ColorScheme.fromSeed`).

---

## 3. Compilar APK localmente

### Prerrequisitos

- Flutter SDK (canal `stable`, Dart 3.x) instalado y en tu `PATH`.
- Android SDK / JDK 17 configurados (`flutter doctor` sin errores en Android toolchain).
- Archivo `app/android/app/google-services.json` en su sitio (ver [FIREBASE_SETUP.md](./FIREBASE_SETUP.md)).

### Comandos de compilación

```bash
cd app
flutter pub get

flutter build apk --release \
  --dart-define=APP_NAME="MiEmpresa Chat" \
  --dart-define=DEFAULT_ODOO_URL="https://odoo.miempresa.com" \
  --dart-define=DEFAULT_ODOO_DB="miempresa_prod" \
  --dart-define=PRIMARY_COLOR="#0F4C81" \
  --dart-define=ENABLE_VOIP=false
```

La APK compilada se generará en:

```text
app/build/app/outputs/flutter-apk/app-release.apk
```

Para generar un **Android App Bundle (`.aab`)** para Google Play Store:

```bash
flutter build appbundle --release \
  --dart-define=APP_NAME="MiEmpresa Chat" \
  --dart-define=DEFAULT_ODOO_URL="https://odoo.miempresa.com" \
  --dart-define=DEFAULT_ODOO_DB="miempresa_prod" \
  --dart-define=ENABLE_VOIP=false
```

> [!WARNING]
> Para distribución en producción o Google Play, configura tu propio keystore de firma (`key.properties` y `*.jks`) en `app/android/` y **no** subas esos archivos al control de versiones.

---

## 4. Compilar APK automáticamente con GitHub Actions

El repositorio incluye el workflow [`.github/workflows/build-apk.yml`](../.github/workflows/build-apk.yml) listo para compilar tu APK *white-label* en la nube sin instalar Flutter localmente.

### Paso 1: Configurar el secreto de Firebase (opcional pero recomendado)

1. Codifica tu archivo `google-services.json` en Base64:
   ```bash
   base64 -w 0 google-services.json
   ```
2. En tu repositorio de GitHub (o fork), ve a **Settings → Secrets and variables → Actions**.
3. Crea un nuevo **Repository secret**:
   - **Name:** `GOOGLE_SERVICES_JSON_B64`
   - **Secret:** pega la cadena Base64 generada en el paso anterior.

### Paso 2: Ejecutar el workflow manualmente

1. Ve a la pestaña **Actions** de tu repositorio en GitHub.
2. Selecciona **Build White-Label APK** en el menú izquierdo.
3. Haz clic en **Run workflow** y completa los parámetros:
   - `app_name`: Nombre de tu aplicación (ej. `MiEmpresa Chat`).
   - `default_odoo_url`: URL pública de tu Odoo 18 (ej. `https://odoo.miempresa.com`).
   - `default_odoo_db`: Nombre de la base de datos (opcional).
   - `enable_voip`: `false` para v1 estándar, `true` para habilitar VoIP experimental.
4. Espera a que finalice el job `Build Android Release APK`.
5. Descarga el artefacto **`odoo-connect-release-apk`** desde la sección **Artifacts** de la ejecución.

---

## 5. Notas sobre el módulo VoIP opcional (`ENABLE_VOIP`)

- En la versión v1.0, `ENABLE_VOIP` está desactivado (`false`) por defecto para evitar que las empresas deban desplegar servidores STUN/TURN si solo requieren mensajería corporativa.
- Al compilar con `--dart-define=ENABLE_VOIP=true`, se habilita la interfaz de llamadas VoIP (v2 opcional), la cual requiere conectividad WebRTC / servidores STUN-TURN operativos en tu infraestructura.
