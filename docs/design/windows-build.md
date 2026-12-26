# Build de Windows (x64 / ARM64)

Cómo se construye y empaqueta EZMusicProduction como app Windows nativa
(engine C++/JUCE + FluidSynth cargado por FFI desde Flutter), con las
decisiones que dejó abiertas el issue #1.

## Estado alcanzado en `main`

La mayor parte de los bloqueos del issue ya estaba resuelta en `main`; este
PR completa lo que faltaba (CI por push, ARM64, script local y este
documento) y alinea comentarios que quedaron obsoletos.

| Área | Estado en main | Cambio de este PR |
|---|---|---|
| CMake raíz (`LANGUAGES`) | `OBJC/OBJCXX` solo bajo `APPLE` | — |
| Diálogo nativo | `native_dialogs_stub.cpp` fuera de macOS (equivale a "cancelado") | — (ver decisiones) |
| BLAS (MusicVAE) | `CADENCE_NO_CBLAS` + matvec en software | Comentario/SPEC corregidos |
| Frameworks Apple / hosting AU | condicionados a `APPLE` (`JUCE_PLUGINHOST_AU=0` en Windows) | — |
| Runner Windows + cierre del engine | `ui/windows/` completo; `main.cpp` llama `cadence_engine_destroy_active` vía `GetProcAddress` | — |
| Binding FFI | `resolveEngineDylib` multiplataforma (exe dir → Frameworks → build de dev → sistema) | — |
| Export de símbolos C | `CADENCE_EXPORTS` /`__declspec(dllexport)` | — |
| l10n | mensajes neutros por plataforma (sin rutas personales) | — |
| CI | `release.yml` con job Windows x64 solo en tags | Matriz x64+ARM64, artefactos en cada push a `main` |
| Script local | solo `build_app.sh` | `build_app.ps1` |
| Documento | — | este archivo |

## Decisiones

### BLAS: matvec en software (opción B)

MusicVAE hace una única llamada BLAS (`cblas_sgemv`, fila-mayor, transpuesta).
En lugar de depender de OpenBLAS (vcpkg/nuget: fricción de CI y de
distribución), `magenta_vae.cpp` ya trae un fallback propio bajo
`CADENCE_NO_CBLAS` (`matvec`, bucles fila-mayor cache-friendly). En Windows
CI se compila sin CBLAS: la generación IA funciona, algo más lenta en las
capas LSTM. Los comentarios de `engine/CMakeLists.txt` y `SPEC.md` decían
«AI generation is disabled»: quedaban de antes del fallback y se corrigen
aquí.

### FluidSynth estático: una sola DLL

El job de Windows pasa a `-DBUILD_SHARED_LIBS=OFF` (patrón del universal de
macOS): FluidSynth se enlaza dentro de `cadence_engine.dll` y desaparece la
copia de runtime DLLs (`fluidsynth[-2].dll`). Con `CADENCE_SF3=OFF` (sin
libsndfile) el engine no arrastra dependencias externas; SF2 only, igual que
el bundle universal de macOS. Los flags de FluidSynth problemáticos en MSVC
(`enable-readline`, `enable-libsndfile`) ya están forzados a OFF en
`engine/CMakeLists.txt` y no arrastran dl/opengl en Windows.

### Diálogo nativo: stub, diferido

El stub devuelve "" y el contrato del header lo define como "cancelado"
(`Engine::pickOpenFile` lo trata como diálogo descartado). Un
`IFileOpenDialog` COM real queda para el flujo unificado de "open" (misma
decisión que GTK/zenity en Linux); el build no lo necesita para compilar ni
para reproducción/generación.

### ARM64

- Runners: `windows-11-arm` (hosted, gratis para repos públicos). El runner
  ES la arquitectura objetivo: MSVC no cruza x64→ARM64.
- La imagen `windows-11-arm` **no trae VS 2022**: solo VS 2026 (v18). El
  engine usa el generador `Visual Studio 18 2026` allí, y la UI un Flutter
  que reconozca ese generador (el mapeo VS 18 llegó a flutter_tools en la
  serie 3.50; se fija **3.50.4** para el leg ARM64). En x64 se mantienen
  VS 2022 + Flutter 3.29.3, el toolchain probado del repo.
- Engine: `-A ARM64` con el generador del runner. JUCE 8.0.9 y FluidSynth
  2.6.1 compilan en MSVC ARM64 (sin asm inline).
- Flutter: `flutter build windows --release` en host ARM64 — el target se
  deriva del host (arm64 → windows-arm64); con Flutter ≥ 3.50 la flag
  `--target-platform` ya no existe para Windows (exit 64).
- `desktop_multi_window` 0.3.1: implementación Windows compilada desde
  fuente (el job ya parchea su incompatibilidad con Flutter 3.29,
  `set_ui_thread_policy`); no hay binarios precompilados x86 que rompan
  ARM64. Riesgo residual: sin prueba manual de ventanas múltiples en ARM.
- Hosting VST3 en ARM64 solo ve plugins nativos ARM64 (ecosistema escaso):
  límite aceptado en el issue.

### x64 en `windows-2022` + Flutter 3.29.3 (no `windows-latest`)

`windows-latest` apunta a la imagen con VS 2026, donde el generador
"Visual Studio 17 2022" y el toolchain de Flutter 3.29 no están verificados.
Se fija `windows-2022` (VS 2022) y la misma Flutter del macOS/Linux local
(3.29.3) para reproducibilidad; migrar a VS 2026 en x64 es otro cambio
deliberado.

## CI

`release.yml`:

- Trigger: push a `main` + tags `v*` + dispatch. En push a `main` solo corre
  la matriz Windows (macOS/Linux quedan para tags) y sube artefactos
  `EZMusicProduction-windows-{x64,arm64}`; en tags además publica el release.
- La validación de PRs vive en `windows-ci.yml`: la misma matriz con
  `permissions: contents: read`, sin artefactos y sin pasos de release (un
  run de `pull_request` no necesita escritura).
- `concurrency` cancela la build previa de la misma rama (los tags nunca se
  cancelan).
- Cache de `build/_deps` (JUCE + FluidSynth) con clave por OS/arquitectura y
  hash de los CMakeLists: FetchContent pesa y el rebuild completo de JUCE
  domina el tiempo del job. Tras restaurar se eliminan los árboles
  `*-build` (su `CMakeCache.txt`/`.vcxproj` guardan rutas absolutas y el
  toolchain de otro run): los clones `*-src` y los stamps `*-subbuild` se
  conservan, que es lo caro de reconstruir.
- Empaquetado por búsqueda del exe: la ruta de salida de flutter depende del
  host (`build/windows/x64` en Intel/AMD, `build/windows/arm64` en ARM).

## Build local (Windows)

```powershell
powershell -ExecutionPolicy Bypass -File build_app.ps1              # x64
powershell -ExecutionPolicy Bypass -File build_app.ps1 -Arch arm64
powershell -ExecutionPolicy Bypass -File build_app.ps1 -Zip         # x64 + zip
```

Mismas convenciones que `build_app.sh`: versión `YY.MM.DD.N` con contador
diario (`ui/.build_version_*`), `ui/lib/generated/version.dart` generado,
engine antes de la UI, DLL copiada junto al exe.

## Fuera de alcance / límites conocidos

- Authenticode e instalador (MSIX/Inno): decidir después, con CI verde
  (fuera de alcance en el issue).
- La CI demuestra que configura/compila/empaqueta; no hay dispositivo de
  audio en los runners: la reproducción real (WASAPI) y la generación IA
  end-to-end se verifican en máquina Windows.
- Hosting AU no existe en Windows; VST2 no soportado (intencional).
- SF3 no soportado en Windows (mismo tradeoff que el universal de macOS).
