 <p align="center">
  <img src="assets/images/petfood_app_icon.png" alt="Logo de PetFood Catálogo" width="170">
</p>

<h1 align="center">PetFood Catálogo</h1>

<p align="center">
  Aplicación Android para la gestión local de un catálogo de alimentos para mascotas.
</p>

<p align="center">
  <strong>Flutter · Dart · SQLite · Firebase Authentication · Riverpod</strong>
</p>

<p align="center">
  Versión 1.0.0 | Android | MVP funcional
</p>

---

## Acerca del proyecto

**PetFood Catálogo** es una aplicación móvil desarrollada con Flutter que permite registrar, consultar y administrar información sobre alimentos para mascotas.

La aplicación ofrece un catálogo local con fotografías, precios, presentaciones e información nutricional. Incorpora autenticación mediante Google, búsqueda avanzada y un sistema de respaldos para transferir información entre dispositivos.

El proyecto fue desarrollado con el objetivo de aplicar buenas prácticas de arquitectura, persistencia local, gestión de estado, validaciones y pruebas automatizadas.

## Funcionalidades

- **Autenticación:** acceso mediante Google Sign-In y Firebase Authentication.
- **Gestión de productos:** creación, consulta, edición y eliminación.
- **Información nutricional:** registro de nutrientes y fotografías de etiquetas.
- **Fotografías:** almacenamiento local o imágenes mediante URL HTTPS.
- **Búsqueda:** búsqueda por nombre y filtrado por categoría.
- **Ordenamiento:** relevancia, menor precio, mayor precio y nombre.
- **Exportación CSV:** datos principales del catálogo.
- **Respaldo ZIP:** productos, información nutricional y fotografías locales.
- **Importación:** detección de duplicados y validaciones de integridad.
- **Persistencia:** almacenamiento local mediante SQLite.
- **Perfil:** información de la cuenta, exportación, importación y sección legal.

## Tecnologías

| Área | Tecnología |
|---|---|
| Desarrollo móvil | Flutter / Dart |
| Base de datos | SQLite / Drift |
| Autenticación | Firebase Authentication |
| Inicio de sesión | Google Sign-In |
| Gestión de estado | Riverpod |
| Navegación | GoRouter |
| Gestión de imágenes | Image Picker |
| Respaldos | CSV / ZIP |
| Pruebas | Flutter Test |
| Compilación Android | Gradle / Android SDK |

## Arquitectura

El proyecto utiliza una estructura organizada por funcionalidades, separando el acceso a datos y las pantallas.

```text
lib/
├── core/
│   ├── database/
│   ├── router/
│   └── theme/
│
├── features/
│   ├── auth/
│   │   ├── data/
│   │   └── presentation/
│   ├── products/
│   │   ├── data/
│   │   └── presentation/
│   └── profile/
│       ├── data/
│       └── presentation/
│
├── app.dart
└── main.dart
```

## Instalación y configuración

### Requisitos

- Flutter SDK compatible con el proyecto.
- Android SDK.
- Dispositivo Android o emulador.
- Proyecto Firebase configurado para Android.

### Clonar el repositorio

```bash
git clone https://github.com/mnietodevcl/petfood_catalogo.git
cd petfood_catalogo
flutter pub get
```

### Configurar Firebase

Cada desarrollador debe utilizar su propia configuración Firebase.

Los siguientes archivos no se incluyen en la versión actual del repositorio:

- `android/app/google-services.json`
- `lib/firebase_options.dart`

Es necesario registrar la aplicación Android con el identificador `cl.mnieto.petfood_catalogo`, habilitar Google como proveedor de autenticación y configurar FlutterFire.

```bash
flutterfire configure
```

También deben registrarse las huellas SHA-1 y SHA-256 correspondientes al certificado Android utilizado.

**Seguridad:** los certificados privados, las contraseñas y los archivos de firma no deben incorporarse al repositorio.

### Ejecutar la aplicación

```bash
flutter run
```

## Pruebas automatizadas

El proyecto incluye pruebas de:

- Operaciones y migraciones de SQLite.
- Creación y edición de productos.
- Persistencia de información nutricional.
- Integridad de transacciones.
- Búsqueda, filtros y ordenamiento.
- Exportación e importación CSV/ZIP.
- Prevención de duplicados.
- Validaciones y recuperación ante errores.

Ejecutar:

```bash
flutter analyze
flutter test
```

**Última validación del MVP:** 24 pruebas automatizadas aprobadas y ningún problema en el análisis estático.

## Compilación Android

Para compilar una versión Release:

```bash
flutter build apk --release
```

La compilación de producción utiliza un certificado de firma propio, configurado localmente mediante `android/key.properties`.

La firma fue verificada utilizando `apksigner` y un certificado RSA de 3072 bits.

## Privacidad y almacenamiento

- Los productos se almacenan localmente mediante SQLite.
- Firebase se utiliza para autenticación, no para sincronizar el catálogo.
- Cerrar sesión no elimina los productos.
- Los datos del catálogo están asociados al dispositivo, no a una cuenta Google individual.
- Los archivos CSV y ZIP exportados no están cifrados.
- La aplicación no procesa pagos ni realiza ventas.

## Estado del proyecto

**PetFood Catálogo v1.0.0** corresponde al primer MVP funcional.

Se han validado los principales flujos de autenticación, gestión de productos, búsqueda, persistencia y respaldos en Android.

La importación de respaldos sobre un catálogo existente fue probada correctamente. La restauración completa en una instalación vacía requiere una validación independiente.

## Autor

Desarrollado por **Miguel Nieto**.

**GitHub:** [mnietodevcl](https://github.com/mnietodevcl)

---

<p align="center">
  Desarrollado con Flutter y Dart.
</p>