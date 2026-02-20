# WA Transfer · Guía de instalación y uso

## Descripción
Aplicación Flutter para transferir todos los datos de **WhatsApp Business** entre dos dispositivos Android mediante WiFi Direct (Nearby Connections API de Google). Sin cables, sin nube.

---

## Requisitos
- Flutter 3.13+
- Android SDK 21+ (Android 5.0 mínimo, recomendado Android 10+)
- Dos dispositivos Android con WhatsApp Business instalado
- Ambos dispositivos en la misma zona (sin necesidad de misma red WiFi)

---

## Instalación

### 1. Clonar y preparar dependencias
```bash
flutter pub get
```

### 2. Configurar Android

En `android/app/build.gradle` asegúrate de tener:
```groovy
android {
    compileSdkVersion 34

    defaultConfig {
        minSdkVersion 21
        targetSdkVersion 34
    }
}
```

En `android/build.gradle` añade Google Services si no está:
```groovy
dependencies {
    classpath 'com.google.gms:google-services:4.4.0'
}
```

### 3. Compilar e instalar en ambos dispositivos
```bash
# Instalar en todos los dispositivos conectados
flutter install

# O generar APK para instalar manualmente
flutter build apk --release
```

---

## Uso

### Dispositivo EMISOR (el que tiene los datos)
1. Abre WA Transfer → pulsa **Enviar**
2. Concede todos los permisos solicitados
3. Verás los dispositivos en modo recepción aparecer en pantalla
4. Toca el dispositivo receptor deseado
5. Espera a que el receptor acepte la conexión
6. La transferencia comenzará automáticamente

### Dispositivo RECEPTOR (el que recibirá los datos)
1. Abre WA Transfer → pulsa **Recibir**
2. Concede todos los permisos solicitados
3. Aparecerá un mensaje cuando el emisor intente conectarse
4. Pulsa **Aceptar** para iniciar la recepción
5. Espera a que termine la transferencia

---

## Estructura de archivos transferidos

Los datos se transfieren en este orden de prioridad:

| Prioridad | Contenido |
|-----------|-----------|
| 🔴 Crítico | Bases de datos (`/Databases/*.db`, `*.crypt15`) |
| 🟡 Alto    | Claves de cifrado (`key`, `account.info`) |
| 🟢 Normal  | Media (fotos, vídeos, documentos, audios) |

---

## Rutas de datos en Android

WhatsApp Business almacena sus datos en:
```
/sdcard/Android/media/com.whatsapp.w4b/WhatsApp Business/
├── Databases/
│   ├── msgstore.db.crypt15      ← mensajes
│   └── wa.db.crypt15            ← contactos
├── Media/
│   ├── WhatsApp Business Images/
│   ├── WhatsApp Business Video/
│   ├── WhatsApp Business Audio/
│   ├── WhatsApp Business Documents/
│   └── WhatsApp Business Voice Notes/
└── key                          ← clave de cifrado (crítico)
```

---

## Notas de permisos

La app solicita los siguientes permisos en tiempo de ejecución:

| Permiso | Para qué |
|---------|----------|
| `ACCESS_FINE_LOCATION` | Requerido por WiFi Direct |
| `NEARBY_WIFI_DEVICES` | Android 13+ para WiFi P2P |
| `BLUETOOTH_*` | Descubrimiento de dispositivos |
| `MANAGE_EXTERNAL_STORAGE` | Leer/escribir datos WA |
| `READ_MEDIA_*` | Android 13+ acceso a media |

> ⚠️ En Android 11+, `MANAGE_EXTERNAL_STORAGE` puede requerir que el usuario
> lo active manualmente en **Ajustes → Aplicaciones → WA Transfer → Permisos**.

---

## Arquitectura

```
lib/
├── main.dart                   ← Entrada, Provider setup
├── models/
│   └── transfer_state.dart     ← Estado global (ChangeNotifier)
├── theme/
│   └── app_theme.dart          ← Design system completo
├── screens/
│   ├── home_screen.dart        ← Pantalla principal
│   ├── sender_screen.dart      ← Flujo de envío
│   └── receiver_screen.dart    ← Flujo de recepción
├── services/
│   ├── whatsapp_service.dart   ← Lectura/escritura datos WA
│   ├── discovery_service.dart  ← Nearby Connections API
│   ├── transfer_service.dart   ← Lógica de transferencia fiable
│   └── permission_service.dart ← Gestión de permisos
└── widgets/
    ├── device_card.dart        ← Tarjeta de dispositivo encontrado
    └── progress_transfer.dart  ← Barra de progreso animada
```

---

## Próximos pasos (v2)

- [ ] Transferencia iOS → Android
- [ ] Modo compresión para reducir tiempo de transferencia
- [ ] Historial de transferencias
- [ ] Transferencia selectiva (solo mensajes, solo media, etc.)
- [ ] Soporte para WhatsApp personal además de Business