# Smart Home

App iOS nativa (SwiftUI + SwiftData) para controlar dispositivos de domótica del hogar, con una interfaz inspirada en SmartLife/Tuya: inicio con resumen, dispositivos, habitaciones, escenas, ajustes y controles específicos para luces LED, enchufes, termostatos, cortinas, ventiladores, cerraduras y sensores.

Se compila en GitHub Actions y genera un **`.ipa` sin firmar** listo para descargar como artefacto.

## Funcionalidades

- Luces: encendido/apagado, brillo y color RGB.
- Enchufes, interruptores, ventiladores y relés.
- Termostatos (temperatura objetivo), cortinas (posición) y cerraduras.
- Habitaciones, búsqueda/filtros y escenas con múltiples dispositivos.
- Descubrimiento automático por Bonjour/mDNS y sondeo de gateways HTTP.
- Persistencia local con SwiftData.
- Escaneo de dispositivos Bluetooth LE.

## Protocolos compatibles

| Protocolo | Estado | Notas |
|---|---|---|
| **HomeKit** | Nativo | Requiere entitlement y firma válida. No funciona en una app sin firmar. |
| **Matter** | Vía HomeKit | Los accesorios Matter comisionados en la app Casa se controlan como HomeKit. |
| **Tuya / SmartLife** | Cloud API | Requiere Client ID/Secret de iot.tuya.com y el Device ID de cada equipo. |
| **MQTT** | Cliente nativo | MQTT 3.1.1 QoS 0, TCP o TLS, con usuario/contraseña. |
| **Shelly** | Local | Autodetecta Gen1 (`/relay`, `/light`, `/color`) y Gen2 (`/rpc`). |
| **Tasmota** | Local | Comandos `Power`, `Dimmer` y `Color` por HTTP. |
| **ESPHome** | Local | Necesita el servidor web/REST API activado en el firmware. |
| **HTTP/REST** | Local | `PUT` JSON configurable por dispositivo. |
| **Bluetooth LE** | Genérico | Escribe 1 byte (1/0) en la primera característica escribible. |
| **Zigbee** | Vía hub | Se controla a través del hub (MQTT, HTTP o HomeKit). |

> La app no incluye un cliente Zigbee ni un hub; los dispositivos Zigbee se usan a través de su coordinador.

## Compilar el `.ipa` en GitHub

### Opción A: repositorio independiente (recomendado)

1. Crea un repositorio nuevo en GitHub, por ejemplo `SmartHome`.
2. Sube **el contenido de esta carpeta** (`project.yml`, `SmartHome/`, `.github/`, `README.md`).
3. Entra en **Actions → Build unsigned IPA → Run workflow**.
4. Al terminar, descarga el artefacto **`SmartHome-unsigned-ipa`**. Dentro está `SmartHome.ipa`.

El workflow:

- instala XcodeGen,
- genera `SmartHome.xcodeproj`,
- compila con `xcodebuild` en modo Release para `iphoneos`,
- empaqueta `Payload/SmartHome.app` como `SmartHome.ipa`,
- lo sube como artefacto.

### Opción B: monorepo

Si subes la carpeta padre que contiene `SmartHome/`, el workflow de `.github/workflows/build.yml` de la raíz compila solo esa app. También puedes lanzarlo manualmente desde Actions.

## Compilar en un Mac

```bash
brew install xcodegen
xcodegen generate
xcodebuild \
  -project SmartHome.xcodeproj \
  -scheme SmartHome \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build

mkdir -p Payload
cp -R build/Build/Products/Release-iphoneos/SmartHome.app Payload/
zip -qry SmartHome.ipa Payload
```

## Instalar el `.ipa`

Un `.ipa` **sin firmar no se puede instalar directamente** en un iPhone. Hay que firmarlo al instalarlo:

- **AltStore / SideStore**: instala AltServer en el PC/Mac y usa tu Apple ID.
- **Sideloadly**: firma el `.ipa` con un Apple ID y lo instala por USB.
- **ESign / Feather**: firma en el propio dispositivo con un certificado.
- **Xcode**: abre el proyecto, selecciona tu equipo de firma y ejecuta en el iPhone.

Con una cuenta gratuita de Apple la app caduca a los 7 días; con una cuenta de desarrollador de pago dura un año.

## Configurar dispositivos

### Tuya / SmartLife (nube)

1. Entra en [iot.tuya.com](https://iot.tuya.com) y crea un proyecto **Cloud**.
2. Vincula tu cuenta de SmartLife/Tuya (Scan QR o autorización).
3. Copia el **Client ID** y **Client Secret**.
4. En la app: **Ajustes → Tuya / SmartLife Cloud**, elige la región correcta y pulsa **Probar credenciales**.
5. Añade un dispositivo con protocolo **Tuya / SmartLife** y pon su **Device ID** en el campo *Topic / ID*.

La app consulta las especificaciones del dispositivo para elegir los códigos correctos (`switch_led`, `switch_1`, `bright_value_v2`, `temp_set`, etc.).

### MQTT

En **Ajustes → MQTT** configura broker, puerto, usuario, contraseña y TLS. En cada dispositivo:

- Protocolo: **MQTT**.
- Topic: por ejemplo `casa/sala/luz/set` o `cmnd/tasmota_sala/POWER`.
- Host/puerto del dispositivo: opcionales si ya hay un broker global.

Payload publicado (QoS 0):

```json
{
  "id": "UUID",
  "name": "Luz sala",
  "state": "ON",
  "power": true,
  "brightness": 80,
  "color": { "r": 255, "g": 120, "b": 0 },
  "temperature": 22.0,
  "position": 0,
  "locked": false
}
```

### Shelly, Tasmota y ESPHome

- **Shelly**: indica la IP; el puerto por defecto es 80. Se prueban Gen2 y Gen1.
- **Tasmota**: indica la IP. Se envían `Power On/Off`, `Dimmer` y `Color`.
- **ESPHome**: indica la IP y, si quieres, el ID de la entidad en *Topic / ID*. El firmware debe tener activado `web_server`.

### HTTP/REST

Se envía un `PUT` a `http://host:puerto/ruta` con:

```json
{
  "id": "UUID",
  "name": "Luz",
  "type": "Luz RGB",
  "protocol": "HTTP / REST",
  "isOn": true,
  "brightness": 80,
  "color": { "r": 255, "g": 120, "b": 0 },
  "temperature": 22.0,
  "position": 0,
  "locked": false
}
```

### HomeKit / Matter

Los accesorios se importan desde **Ajustes → HomeKit / Matter**. Para que funcionen, la app debe firmarse con un perfil que incluya el entitlement HomeKit (`com.apple.developer.homekit`), cosa que no ocurre en la compilación sin firmar.

## Estructura

```
SmartHome/
├── project.yml                 # Proyecto XcodeGen
├── .github/workflows/build.yml # CI que genera el IPA
├── README.md
└── SmartHome/
    ├── SmartHomeApp.swift
    ├── Info.plist
    ├── Models/Device.swift
    ├── Views/                  # Inicio, dispositivos, habitaciones, escenas, ajustes
    ├── Services/               # Protocolos, MQTT, Tuya, descubrimiento, BLE, HomeKit
    └── Assets.xcassets
```

## Limitaciones conocidas

- La compilación del repositorio es **sin firma**: sirve para generar el `.ipa`, pero hay que firmarlo con AltStore/Sideloadly/Xcode para instalarlo.
- HomeKit y Matter necesitan firma con entitlement; en la build sin firmar esas llamadas fallan de forma controlada.
- Tuya local (sin nube, con `localKey`) no está implementado; se usa la API Cloud oficial.
- El control BLE es genérico; cada fabricante usa su propio protocolo de características.
- Las cámaras se muestran como tipo de dispositivo, pero no hay streaming de vídeo.

## Licencia

Uso personal. Las marcas SmartLife, Tuya, HomeKit, Matter, Shelly, Tasmota y ESPHome pertenecen a sus respectivos propietarios.
