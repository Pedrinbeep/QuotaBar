<p align="center"><img src="docs/icon.png" width="128" alt="QuotaBar"></p>

<h1 align="center">QuotaBar</h1>

<p align="center">
  Lo que te queda de la cuota de <b>ChatGPT/Codex</b>, <b>Claude Code</b> y <b>Antigravity</b>, siempre a la vista en la barra de menús del Mac.<br>
  <i>See your remaining ChatGPT/Codex, Claude Code and Antigravity quota in the macOS menu bar.</i>
</p>

<p align="center"><img src="docs/menubar.png" width="330" alt="Barra de menús"></p>

<p align="center"><img src="docs/panel-en.png" width="330" alt="Panel (English)">&nbsp;&nbsp;<img src="docs/panel.png" width="330" alt="Panel (español)"></p>

<p align="center"><a href="#english">English</a> · <a href="#español">Español</a></p>

## English

**QuotaBar** is a free, open-source macOS menu bar app that shows how much of your **5-hour quota** is left
for **ChatGPT/Codex**, **Claude Code** and **Antigravity**, each with its own app icon.
The app follows your Mac's language (English or Spanish).

- Menu bar: each app's icon and the % left of its 5-hour window. Orange at ≤25 %, red at ≤10 %.
  When exhausted it shows the time until reset (`1h20`). If the weekly limit is exhausted, it shows that instead.
- Click for details: 5-hour session and weekly limit, % free/used, countdown and reset time, account plan.
- Notifications at ≤10 %, when exhausted and when quota is back. Settings: which AIs to show, which Antigravity pool, open at login.
- Universal (Apple Silicon + Intel), macOS 14+. No dependencies, no servers, no telemetry.

### Install
1. Download the `.dmg` from the [latest release](../../releases/latest), drag **QuotaBar** to **Applications** and open it.
2. The app isn't notarized by Apple (it's free), so macOS may block it the first time: go to
   **System Settings → Privacy & Security → Open Anyway**, or run
   `xattr -dr com.apple.quarantine /Applications/QuotaBar.app`.
3. If macOS asks whether QuotaBar can read the *Claude Code-credentials* Keychain item, click **Always Allow**.

### Requirements
QuotaBar never asks for passwords; it reuses the sessions you already have:
- **ChatGPT/Codex:** signed in to [Codex](https://github.com/openai/codex) (`codex login`, app or IDE extension).
- **Claude Code:** signed in once to [Claude Code](https://claude.com/claude-code) (`claude` → `/login`). After that you don't need to open it: when the session expires, QuotaBar runs Claude Code's own `/usage` command in the background (no model call, 0 tokens) so that it renews itself.
- **Antigravity:** the Antigravity app open (when closed, the last known value is shown).

Everything is read on your Mac and only sent to each provider's own servers (and `127.0.0.1` for Antigravity).
QuotaBar never stores or shares tokens; Claude Code renews its own session. These endpoints are not documented public APIs and may change.

### Build from source
```bash
./build.sh                 # build, install to /Applications and open
scripts/package.sh 2.0.0   # build/QuotaBar-2.0.0.zip and .dmg
```
Push a tag (`git tag v2.0.0 && git push origin v2.0.0`) and GitHub Actions publishes a release with the `.dmg`.

---

## Español

La app usa el idioma de tu Mac (español o inglés).

### Qué hace
- En la barra: el icono de cada app y el **% que queda de su ventana de 5 h**.
  Naranja con ≤25 %, rojo con ≤10 %. Si se agota, muestra cuánto falta para el reinicio (`1h20`).
  Si se agota el límite semanal, muestra ese.
- Al hacer clic: sesión de 5 h y límite semanal de cada una, % libre y usado, cuenta atrás y hora del reinicio, plan de la cuenta.
- Notificaciones al bajar del 10 %, al agotarse y cuando vuelve a haber cuota.
- Ajustes: qué IAs mostrar, qué grupo de Antigravity (Gemini / Claude / el más bajo), abrir al iniciar sesión. ⌘R refresca, ⌘Q sale.
- Universal (Apple Silicon e Intel), macOS 14 o posterior. Sin dependencias, sin servidores propios, sin telemetría.

### Instalación
1. Descarga el `.dmg` de la última versión en [Releases](../../releases/latest).
2. Arrastra **QuotaBar** a **Aplicaciones** y ábrela.
3. La app es gratuita y no está notarizada por Apple, así que la primera vez macOS puede bloquearla.
   Ve a **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**, o en Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/QuotaBar.app
   ```

> En Macs con muesca, si tienes muchos iconos en la barra, macOS oculta los que no caben.
> QuotaBar se coloca junto al reloj la primera vez; puedes moverla con ⌘ + arrastrar.

### Requisitos para cada IA
QuotaBar no pide contraseñas: reutiliza la sesión que ya tienes iniciada en cada herramienta.

| IA | Necesitas | De dónde sale el dato |
|---|---|---|
| ChatGPT / Codex | Haber iniciado sesión en [Codex](https://github.com/openai/codex) (`codex login`, o la app/extensión) | `~/.codex/auth.json` → `chatgpt.com/backend-api/wham/usage`. Alternativa: `~/.codex/sessions` |
| Claude Code | Haber iniciado sesión una vez en [Claude Code](https://claude.com/claude-code) (`claude` → `/login`). Después no hace falta abrirlo | Token del Llavero (`Claude Code-credentials`) → `api.anthropic.com/api/oauth/usage`. Alternativa: historial de la app Claude |
| Antigravity | Tener Antigravity abierto | Su servidor local (`~/.gemini/antigravity/daemon/*.json`). Cerrado: último dato conocido |

La primera vez, macOS puede preguntar si QuotaBar puede leer el elemento del Llavero de Claude Code: pulsa **Permitir siempre**.

#### Privacidad
Todo se lee en tu Mac y solo se habla con los servicios oficiales de cada proveedor (y con `127.0.0.1` para Antigravity).
QuotaBar no guarda los tokens ni los envía a otro sitio. Cuando caduca la sesión de Claude, ejecuta en segundo plano el comando `/usage` del propio Claude Code (sin llamar a ningún modelo, 0 tokens) y es Claude Code quien la renueva. El código es corto y está en [`Sources/QuotaBar`](Sources/QuotaBar).

Estos endpoints no son APIs públicas documentadas: si un proveedor los cambia, esa fila mostrará un aviso hasta que se actualice la app.

### Compilar desde el código
Necesitas Xcode o las Command Line Tools (Swift 5.9+).
```bash
git clone <url-del-repo> && cd QuotaBar
./build.sh                 # compila, instala en /Applications y abre
scripts/package.sh 2.0.0   # solo crea build/QuotaBar-2.0.0.zip y .dmg
```
Depuración: `/Applications/QuotaBar.app/Contents/MacOS/QuotaBar --dump` imprime lo que lee de cada fuente.
El icono se genera con `swift scripts/make-icon.swift`.

### Publicar una versión
Cada push compila en GitHub Actions. Para publicar una release con `.dmg` y `.zip`:
```bash
git tag v2.0.0 && git push origin v2.0.0
```

## License / Licencia
[MIT](LICENSE). QuotaBar is not affiliated with OpenAI, Anthropic or Google. / QuotaBar no está afiliada a OpenAI, Anthropic ni Google; los iconos de cada IA se toman de las apps que tengas instaladas.
