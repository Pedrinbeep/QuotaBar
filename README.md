<p align="center"><img src="docs/icon.png" width="128" alt="QuotaBar"></p>

<h1 align="center">QuotaBar</h1>

<p align="center">
  Lo que te queda de la cuota de <b>ChatGPT/Codex</b>, <b>Claude Code</b> y <b>Antigravity</b>, siempre a la vista en la barra de menús del Mac.<br>
  <i>See your remaining ChatGPT/Codex, Claude Code and Antigravity quota in the macOS menu bar.</i>
</p>

<p align="center"><img src="docs/menubar.png" width="330" alt="Barra de menús"></p>

<p align="center"><img src="docs/panel.png" width="360" alt="Panel"></p>

## Qué hace
- En la barra: el icono de cada app y el **% que queda de su ventana de 5 h**.
  Naranja con ≤25 %, rojo con ≤10 %. Si se agota, muestra cuánto falta para el reinicio (`1h20`).
  Si se agota el límite semanal, muestra ese.
- Al hacer clic: sesión de 5 h y límite semanal de cada una, % libre y usado, cuenta atrás y hora del reinicio, plan de la cuenta.
- Notificaciones al bajar del 10 %, al agotarse y cuando vuelve a haber cuota.
- Ajustes: qué IAs mostrar, qué grupo de Antigravity (Gemini / Claude / el más bajo), abrir al iniciar sesión. ⌘R refresca, ⌘Q sale.
- Universal (Apple Silicon e Intel), macOS 14 o posterior. Sin dependencias, sin servidores propios, sin telemetría.

## Instalación
1. Descarga el `.dmg` de la última versión en [Releases](../../releases/latest).
2. Arrastra **QuotaBar** a **Aplicaciones** y ábrela.
3. La app es gratuita y no está notarizada por Apple, así que la primera vez macOS puede bloquearla.
   Ve a **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**, o en Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/QuotaBar.app
   ```

> En Macs con muesca, si tienes muchos iconos en la barra, macOS oculta los que no caben.
> QuotaBar se coloca junto al reloj la primera vez; puedes moverla con ⌘ + arrastrar.

## Requisitos para cada IA
QuotaBar no pide contraseñas: reutiliza la sesión que ya tienes iniciada en cada herramienta.

| IA | Necesitas | De dónde sale el dato |
|---|---|---|
| ChatGPT / Codex | Haber iniciado sesión en [Codex](https://github.com/openai/codex) (`codex login`, o la app/extensión) | `~/.codex/auth.json` → `chatgpt.com/backend-api/wham/usage`. Alternativa: `~/.codex/sessions` |
| Claude Code | Haber iniciado sesión en [Claude Code](https://claude.com/claude-code) (`claude` → `/login`) | Token del Llavero (`Claude Code-credentials`) → `api.anthropic.com/api/oauth/usage`. Alternativa: historial de la app Claude |
| Antigravity | Tener Antigravity abierto | Su servidor local (`~/.gemini/antigravity/daemon/*.json`). Cerrado: último dato conocido |

La primera vez, macOS puede preguntar si QuotaBar puede leer el elemento del Llavero de Claude Code: pulsa **Permitir siempre**.

### Privacidad
Todo se lee en tu Mac y solo se habla con los servicios oficiales de cada proveedor (y con `127.0.0.1` para Antigravity).
Los tokens nunca se guardan, se envían a otro sitio ni se renuevan. El código es corto y está en [`Sources/QuotaBar`](Sources/QuotaBar).

Estos endpoints no son APIs públicas documentadas: si un proveedor los cambia, esa fila mostrará un aviso hasta que se actualice la app.

## Compilar desde el código
Necesitas Xcode o las Command Line Tools (Swift 5.9+).
```bash
git clone <url-del-repo> && cd QuotaBar
./build.sh                 # compila, instala en /Applications y abre
scripts/package.sh 2.0.0   # solo crea build/QuotaBar-2.0.0.zip y .dmg
```
Depuración: `/Applications/QuotaBar.app/Contents/MacOS/QuotaBar --dump` imprime lo que lee de cada fuente.
El icono se genera con `swift scripts/make-icon.swift`.

## Publicar una versión
Cada push compila en GitHub Actions. Para publicar una release con `.dmg` y `.zip`:
```bash
git tag v2.0.0 && git push origin v2.0.0
```

## Licencia
[MIT](LICENSE). QuotaBar no está afiliada a OpenAI, Anthropic ni Google; los iconos de cada IA se toman de las apps que tengas instaladas.
