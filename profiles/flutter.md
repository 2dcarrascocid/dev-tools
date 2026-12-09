# Perfil: flutter

Perfil de stack para apps móviles Android + iOS con Flutter (un solo código Dart).
Lo aplican `mobile-dev`, `security-reviewer` y `qa-tester` cuando el proyecto lo declara en
`adf.yaml` (`perfiles: [flutter]`) o, si no declara `perfiles` y tiene un `pubspec.yaml`, por defecto
(avisándolo en `notes`). Los roles conservan el criterio genérico; este archivo solo agrega el «cómo» de Flutter.

## Capa y alcance (mobile-dev)
- Tu capa: `lib/`, `test/`, `integration_test/`, `pubspec.yaml` y la configuración nativa de
  `android/` e `ios/`.
- Modelos: clases Dart tipadas según el contrato reportado por backend, sin asumir la forma de la respuesta.
- Los widgets se componen por parámetros del constructor, cada uno en su propio archivo.
- Listados paginados: modelo tipado `{data, next}`.

## Implementación (mobile-dev)
- Tokens solo en Keychain/Keystore con `flutter_secure_storage`; nunca en `SharedPreferences` ni en logs.
- Login OAuth/SSO/Google por navegador del sistema o SDK nativo (`flutter_appauth`, `google_sign_in`);
  nunca con WebView.
- Ambientes con `--dart-define`, `--dart-define-from-file` o flavors. El binario es extraíble: solo
  URLs e IDs públicos.
- Permisos con su justificación en `Info.plist` y `AndroidManifest.xml`.
- Consulta de diseño: `python3 ~/.claude/skills/ui-ux-pro-max/scripts/search.py "<componente>" --stack flutter`.
- Un gestor de estado que el proyecto no tenga definido en `PROJECT.md` es CONSULTAR.

## Restricciones (mobile-dev)
- No agregar paquetes de pub.dev sin justificarlos en `new_packages`.
- No subir `minSdk`, el deployment target de iOS ni la versión de Flutter sin avisarlo.
- No commitear keystores, `key.properties`, `google-services.json` ni `GoogleService-Info.plist` con datos reales.
- No activar cleartext (`usesCleartextTraffic` / `NSAllowsArbitraryLoads`) fuera de desarrollo local.
- iOS solo compila, firma y corre en simulador en macOS con Xcode.

## Verificación (mobile-dev y qa-tester)
- `flutter analyze` sin errores nuevos y `flutter test` en verde.
- `integration_test` en emulador o simulador; resultado por plataforma, lo no probado en `not_run`
  con motivo (ej. «iOS: sin Mac ni CI macOS»).
- Toolchain por máquina: Flutter + Android SDK; Xcode y CocoaPods solo en Mac (`flutter doctor -v`).

## Revisión de seguridad (security-reviewer, `layer: mobile`)
- Sin secretos en código Dart, `--dart-define`, assets ni configuración nativa (`android/`, `ios/`).
- Nada sensible en `SharedPreferences`, SQLite sin cifrar ni `print`/`debugPrint`.
- Paquetes nuevos de pub.dev revisados (mantenimiento, permisos que piden, vulnerabilidades conocidas).
- Firma (keystores, certificados, `key.properties`) fuera del repo.
- `--obfuscate --split-debug-info` en release, si el proyecto lo define.
