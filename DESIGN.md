---
name: "Vista — macOS Menu Bar Design System"
description: "Optical clarity, operational calm, and high-density legibility for Vista, a native macOS NSPopover (376 pt) utility for monitoring AI quotas, token usage, and recent sessions."
---

## Overview

**Vista** (*tener una vista clara, panorámica y de un vistazo*) es un instrumento de observación óptica para macOS nativo (`NSPopover` de 376 pt de ancho desde la barra de menú). Su propósito es ofrecer perspectiva inmediata sobre cuotas de IA, consumo local de tokens y actividad reciente en menos de un segundo, sin el ruido visual de un dashboard genérico ni el cliché de una terminal oscura.

### Principios de Diseño ("Vista")
1. **Claridad Óptica sobre Ornamento:** Cada píxel debe mejorar la legibilidad. Superficies translúcidas calibradas (`NSVisualEffectView` / `.ultraThinMaterial`) combinadas con contenedores tonales nítidos y bordes hairline de `1px` (`0.5pt`–`1pt` en Retina).
2. **Calma Operativa y Jerarquía de Urgencia:** El ojo recorre el popover en <2 segundos de arriba hacia abajo: **Estado global y cuota urgente** (arriba) → **Consumo local de tokens** (centro) → **Historial y sesiones recientes** (abajo) → **Metadatos discretos** (footer).
3. **Estabilidad Espacial (Zero Layout Shift):** Cambiar entre proveedores (`All`, `Antigravity`, `OpenCode`, `Claude Code`) o alternar estados de carga, vacío o error nunca desplaza el header, el selector segmentado ni la altura estable de las tarjetas de gráficos.
4. **Nativo de macOS en Light y Dark Mode:** La paleta no invierte simplemente blanco y negro; calibra luminancia, contraste WCAG AA (≥4.5:1) y saturación semántica para luz diurna (papel óptico frío) y entornos nocturnos (pizarra profunda).
5. **Precisión Numérica (`tabular-nums`):** Todas las cifras de cuota, porcentajes, cuentas regresivas y conteos de tokens usan ancho tabular fijo para evitar vibración visual al refrescar.

## Colors

La paleta parte de un **Zafiro Óptico** (`#1D5B8E`) que aporta foco instrumental sin competir con los indicadores semánticos de cuota. Los neutros tienen un matiz frío sutil para integrarse con la translucidez nativa de macOS (`vibrancy`).

- **Acento de marca (`primary` / `primary-container`):** Reservado para el ámbito activo, barras de consumo neutral, gráfico de 7 días y acciones primarias.
- **Semántica de Cuota (invariante en intención, calibrada por modo):**
  - `healthy` (Normal ≥45%): Verde esmeralda sereno.
  - `caution` (Precaución <45%): Ámbar cálido legible.
  - `critical` (Crítico <20%): Carmesí coral de alerta inmediata (siempre acompañado de icono o etiqueta).
  - `alpha` (Experimental / Local): Índigo suave para badges `ALPHA` y proveedores sin cuota.
- **Mapeo SwiftUI:** Usar `Color(nsColor: ...)` o Asset Catalog con variantes *Any Appearance* (`light`) y *Dark Appearance* (`dark`), aplicando `.opacity(0.82)` sobre el fondo base del popover cuando se monte encima de `.popover` / `NSVisualEffectView(.popover)`.

```yaml
colors:
  healthy: "#15803D"
  healthy-surface: "#DCFCE7"
  caution: "#B45309"
  caution-surface: "#FEF3C7"
  critical: "#BA1A1A"
  critical-surface: "#FFDAD6"
  alpha: "#4F46E5"
  alpha-surface: "#E0E7FF"
  light:
    primary: "#004370"
    on-primary: "#FFFFFF"
    primary-container: "#1D5B8E"
    on-primary-container: "#ABD2FF"
    secondary: "#4D6076"
    on-secondary: "#FFFFFF"
    secondary-container: "#CEE1FB"
    on-secondary-container: "#52647A"
    tertiary: "#5E3700"
    on-tertiary: "#FFFFFF"
    tertiary-container: "#7E4C00"
    on-tertiary-container: "#FFC27F"
    error: "#BA1A1A"
    on-error: "#FFFFFF"
    error-container: "#FFDAD6"
    on-error-container: "#93000A"
    background: "#F8F9FE"
    on-background: "#191C1F"
    surface: "#F8F9FE"
    surface-dim: "#D9DADE"
    surface-bright: "#FFFFFF"
    surface-container-lowest: "#FFFFFF"
    surface-container-low: "#F3F3F8"
    surface-container: "#EDEEF2"
    surface-container-high: "#E7E8ED"
    surface-container-highest: "#E1E2E7"
    on-surface: "#191C1F"
    surface-variant: "#DDE3ED"
    on-surface-variant: "#41474F"
    outline: "#727780"
    outline-variant: "#C1C7D0"
    inverse-surface: "#2E3134"
    inverse-on-surface: "#F0F0F5"
    inverse-primary: "#9BCAFF"
  dark:
    primary: "#9BCAFF"
    on-primary: "#003256"
    primary-container: "#1D5B8E"
    on-primary-container: "#ABD2FF"
    secondary: "#B5C8E1"
    on-secondary: "#1F3245"
    secondary-container: "#36485D"
    on-secondary-container: "#A4B7CF"
    tertiary: "#FEB969"
    on-tertiary: "#482900"
    tertiary-container: "#7E4C00"
    on-tertiary-container: "#FFC27F"
    error: "#FFB4AB"
    on-error: "#690005"
    error-container: "#93000A"
    on-error-container: "#FFDAD6"
    background: "#111417"
    on-background: "#E1E2E7"
    surface: "#111417"
    surface-dim: "#0C0E12"
    surface-bright: "#37393D"
    surface-container-lowest: "#0C0E12"
    surface-container-low: "#191C1F"
    surface-container: "#1D2023"
    surface-container-high: "#282A2E"
    surface-container-highest: "#323539"
    on-surface: "#E1E2E7"
    surface-variant: "#41474F"
    on-surface-variant: "#C1C7D0"
    outline: "#8B919A"
    outline-variant: "#41474F"
    inverse-surface: "#E1E2E7"
    inverse-on-surface: "#2E3134"
    inverse-primary: "#266295"
```

## Typography

La jerarquía tipográfica prioriza la lectura instantánea en un ancho compacto de **376 pt**. En implementación nativa de SwiftUI, se mapea a **SF Pro** (`headline` y `body`) y **SF Mono** (`mono`) con `.monospacedDigit()` (`tabular-nums`) obligatorio en todas las métricas. Para previsualización web y tokens multiplataforma, se utilizan **Mona Sans**, **Commissioner** y **Reddit Mono** con `fontFeature: "tnum"`.

- **`hero-metric` (28px):** Cifra principal de tokens o cuota destacada (`tabular-nums`).
- **`title-scope` (15px):** Nombre del ámbito activo en el header del popover.
- **`section-header` (11px uppercase):** Títulos de sección y etiquetas de ventana (`5H`, `WK`), con tracking amplio (`0.6px`).
- **`body-compact` (12px):** Filas de modelos, sesiones recientes y ajustes.
- **`label-micro` (10px):** Badges (`ALPHA`, `LOW QUOTA`), metadatos del footer y ejes de gráficos.

```yaml
typography:
  hero-metric:
    fontFamily: "Mona Sans"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 32px
    letterSpacing: -0.5px
    fontFeature: "tnum"
  title-scope:
    fontFamily: "Mona Sans"
    fontSize: 15px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: -0.2px
  section-header:
    fontFamily: "Mona Sans"
    fontSize: 11px
    fontWeight: 600
    lineHeight: 14px
    letterSpacing: 0.6px
  body-md:
    fontFamily: "Commissioner"
    fontSize: 13px
    fontWeight: 500
    lineHeight: 18px
    letterSpacing: 0px
  body-compact:
    fontFamily: "Commissioner"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 16px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Commissioner"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0.1px
  label-sm:
    fontFamily: "Commissioner"
    fontSize: 11px
    fontWeight: 500
    lineHeight: 14px
    letterSpacing: 0.2px
  label-micro:
    fontFamily: "Reddit Mono"
    fontSize: 10px
    fontWeight: 600
    lineHeight: 12px
    letterSpacing: 0.4px
    fontFeature: "tnum"
  mono-metric:
    fontFamily: "Reddit Mono"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0px
    fontFeature: "tnum"
```

## Layout & Spacing

El lienzo principal es un **`NSPopover` de 376 pt de ancho** con altura fija máxima (~540–580 pt) y scroll interno exclusivo en el cuerpo, manteniendo **Header + Selector Segmentado** fijados arriba y **Footer** fijado abajo.

- **Grilla base de 4 pt:** Todos los paddings, gaps y alturas de fila son múltiplos de `4px` (`4pt` en SwiftUI).
- **Márgenes del Popover:** `12px` horizontales (`popover-gutter`), dejando `352px` de ancho útil para las tarjetas.
- **Ritmo interno:** `12px` de padding interno en tarjetas (`card-pad`), `8px` entre tarjetas (`card-gap`), y `6px`–`8px` entre elementos dentro de una tarjeta (`item-gap`).
- **Estabilidad al navegar:** El selector segmentado (`All`, `Antigravity`, `OpenCode`, `Claude Code`) ocupa una altura fija de `28px`. Las tarjetas de gráficos reservan una altura fija (`64px` para el mini histórico de cuota; `84px` para el gráfico de barras de 7 días) tanto en estado cargado como en *empty state* o *loading*.

### Reglas de Densidad y Jerarquía (<2 segundos)
1. **Nivel 1 — Urgencia (0.3s):** Header fijo con punto de estado global + porcentaje de cuota en el *Menu Bar Item* + barras de cuota `5H` y `WK` arriba del scroll.
2. **Nivel 2 — Consumo (0.8s):** Tarjeta de Consumo Local de Tokens con una sola cifra *hero* (`tabular-nums`) y desglose en 4 píldoras compactas (`Input`, `Output`, `Cache`, `Thinking`).
3. **Nivel 3 — Contexto y Tendencia (1.5s):** Desglose por proveedor / Top 3 modelos / Gráfico de 7 días / Sesiones recientes (máximo 3–4 filas visibles antes de scroll).
4. **Nivel 4 — Sistema (Bajo demanda):** Banners de error o actualización arriba del contenido; metadatos de escaneo y latencia discretos en el footer (`10px`, color `on-surface-variant`).

```yaml
spacing:
  micro: 4px
  item-gap: 8px
  card-pad: 12px
  popover-gutter: 12px
  section-gap: 12px
  header-height: 44px
  segmented-height: 28px
  footer-height: 32px
```

## Elevation & Depth

Vista emplea **capas tonales + bordes hairline** en lugar de sombras pesadas, respetando la física óptica de macOS:

- **Nivel 0 (Chrome del Popover):** Fondo `surface` con translucidez nativa (`NSVisualEffectView.Material.popover`).
- **Nivel 1 (Tarjetas contenedoras):** `surface-container-low` (Light) / `surface-container` (Dark) con borde de `1px` en `outline-variant` al 50% de opacidad. Sin sombra exterior en tarjetas internas para evitar suciedad visual en 376 pt.
- **Nivel 2 (Elementos anidados / Tracks):** `surface-container-high` para pistas de barras de progreso, fondos de selectores segmentados y tooltips.
- **Nivel 3 (Tooltips y Menús flotantes):** `surface-container-lowest` (Light) / `surface-container-highest` (Dark) con borde hairline y sombra ambiental sutil (`0 4px 12px rgba(0,0,0,0.12)`).

## Shapes

La geometría sigue la regla de **radios concéntricos** de macOS (`outerRadius = innerRadius + padding`):

- Contenedor del Popover: `12px` (`lg`).
- Tarjetas principales: `10px` (`md`).
- Selector segmentado y Banners: `8px` (`DEFAULT`).
- Botones compactos, ítems internos y barras de gráfico: `6px` (`sm`).
- Badges (`ALPHA`, `LOW QUOTA`) y tracks de progreso: `9999px` (`full`).

```yaml
rounded:
  xs: 4px
  sm: 6px
  DEFAULT: 8px
  md: 10px
  lg: 12px
  full: 9999px
```

## Motion & Micro-interaction

El movimiento en una utilidad de barra de menú debe sentirse instantáneo y mecánico-óptico: sin rebotes elásticos ni animaciones decorativas en bucle.

- **Apertura del popover:** Sin animación propia más allá de la transición nativa de `NSPopover`.
- **Cambio de segmento / proveedor:** Transición cruzada rápida (`120ms`) de opacidad sin desplazar el layout.
- **Hover en barras de 7 días e histórico:** Respuesta inmediata (`80ms`) con resaltado de columna y aparición del tooltip numérico.
- **Respeto a accesibilidad:** Si `accessibilityReduceMotion` está activo en macOS, toda transición se reduce a `0ms` o crossfade instantáneo.

```yaml
motion:
  hover-snap:
    duration: 80ms
    delay: 0ms
    timingFunction: ease-out
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  progress-fill:
    duration: 240ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
```

## Voice & Content Strategy

- **Tono:** Técnico, conciso y sereno. Inglés técnico directo en la interfaz (por ejemplo: `5h Quota`, `Weekly Reset in 2d 4h`, `No local sessions yet`).
- **Capitalización:** *Title Case* en títulos de tarjetas y segmentos (`All`, `Claude Code`, `All Time`); *Sentence case* en descripciones de estado, banners y tooltips; *UPPERCASE* exclusivamente en micro-badges (`ALPHA`, `LOW QUOTA`).
- **Formato numérico:** Compacto y predecible: `1.42M` tokens, `84%` cuota, `142 ms` latencia, `2h 15m` cuenta regresiva. Nunca más de 3 dígitos significativos en cifras *hero*.
- **Estados vacíos y de error:** Siempre en una sola línea clara más una acción concreta si aplica (`Scan failed · Retry`, `Quota cached · Refresh`).

## Anti-Patrones a Evitar

1. **Estética "Terminal / Hacker / Crypto":** Prohibido usar fondos negro puro `#000000` con texto verde neón, bordes brillantes, glow effects o fuentes monoespaciadas para toda la interfaz.
2. **Saturación de micro-gráficos:** No colocar sparklines, anillos y barras simultáneas dentro de la misma tarjeta. Cada tarjeta tiene un único foco visual.
3. **Saltos de altura al cambiar de pestaña:** No colapsar ni ocultar contenedores estructurales cuando faltan datos; usar *empty states* de altura fija.
4. **Color como único indicador:** Una cuota crítica (<20%) nunca se comunica solo con rojo; siempre incluye el porcentaje numérico, etiqueta o badge `LOW QUOTA` e icono de alerta.
5. **Sombras pesadas entre tarjetas:** En 376 pt de ancho, las sombras múltiples generan ruido; usar separación tonal y bordes hairline de `1px`.
6. **Scroll horizontal o tablas anchas:** Toda fila de modelo o sesión debe caber en una sola línea de `352px` útiles con truncado elegante (`lineLimit(1)` + `.truncationMode(.tail)`).

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Banner** → `@components/banner.html` — `banner-info`, `banner-with-action`, `banner-dismissible`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Tabs** → `@components/tabs.html` — `tabs-horizontal`, `tabs-with-icon`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`
