# 03 — Huecos y preguntas para Jane

Lo que los 37 guardados **no definen** en términos medibles. Nada de esto se
rellena por costumbre: si alguna idea se va a usar, Jane fija el valor o se
descarta la idea. Este documento no propone aplicaciones a ningún proyecto.

## Huecos por tema

### Absorción
- Umbral medible: ¿delta mínimo en el nivel, volumen mínimo, cuántas velas
  aguantando sin progreso, qué distancia invalida?
- ¿Absorción en el primer toque o solo tras test/retest? (@fibsandflow dice que
  el primer toque nunca es la operación; otros entran en el toque.)
- Indicadores tipo «Heavy Absorption» (@profitprotrading): fórmula no pública.

### Delta / CVD
- Ventana y ancla del CVD (sesión completa, desde la apertura, por vela).
- Qué cuenta como divergencia y de qué tamaño; qué es «CVD alineado».
- Fuente de volumen cuando el instrumento no es futuro directo (oro en
  @dariusfxtrading; ejemplos XAUUSD de @trt_bishu; BTC de @ninjachart.io).

### Footprint / imbalance
- Ratio diagonal mínimo, agrupación de ticks por nivel, cuántos imbalances
  apilados cuentan como señal.
- FVG + footprint (@hector.muerza): volumen «bajo» en el gap sin número.

### Volume / market profile
- Ventana del profile: día previo, sesión regular, compuesto de varios días,
  profile sobre swing (@swift.trades0) — cada reel usa una distinta.
- Porcentaje de value area (70% es lo citado; ¿siempre?).
- «Rechazo» del POC/VAH/VAL medible: cierre, mecha, temporalidad, distancia.
- Regla del 80% (@trt_bishu): origen y muestra no están en el material.
- Probabilidades de @jotagepeme: instrumento, periodo y metodología sin
  verificar; no usar las cifras sin reproducirlas.
- Perfiles de sesión de @nqmuros: definición y momento de clasificación de cada
  perfil; el «>90%» no tiene muestra.

### Big trades
- Umbral de tamaño por instrumento y sesión; trade individual vs agrupado por
  nivel; si el umbral cambia con la volatilidad/volumen del día.

### VWAP / GEX / options flow
- Fuente y cálculo de gamma y prima neta; conversión de niveles SPX a futuro.
- Qué bandas VWAP y qué desviación cuenta como extremo (el +3σ de @thenqdog es
  ejemplo, no regla cerrada).
- Sin datos de opciones en vivo, ¿qué parte de este bloque queda usable?

### DOM / heatmap
- Coste y licencia de datos MBO (@deltatrendtrading habla de coste sin cerrarlo).
- Órdenes que se retiran (spoofing): ningún guardado dice cómo tratarlas.

### Riesgo y gestión (ausente en casi todo)
- Stop: aparece como ejemplo narrado (19 ticks, sobre el máximo, swing de 5m),
  nunca como regla general.
- Objetivo: VWAP, POC, otro lado del valor, liquidez — según el reel, sin
  criterio de elección.
- Tamaño de posición, riesgo por operación, máximo de operaciones al día,
  ventana horaria y filtro de noticias: ningún guardado lo fija para Jane.

### Evidencia
- Ningún reel trae muestra, periodo ni metodología de sus cifras (P&L en
  pantalla, payouts, alphas citados, porcentajes). Todo eso es hipótesis a
  medir si Jane quiere usarlo, no expectativa.

## Preguntas para Jane (solo si quiere usar alguna idea)

1. ¿Qué cuentas/reels de la lista te interesan de verdad y cuáles son solo
   guardados de paso? (Eso recorta el material a lo que importa.)
2. ¿Alguna idea quieres convertirla en reglas fijas para probarla? ¿Cuál primero?
3. Para esa idea: ¿qué valores fijas tú en los huecos de arriba (umbrales,
   stop, objetivo, ventana horaria, riesgo)?
4. ¿Herramientas pagas que empujan los reels: alguna te interesa, o todo se
   replica con lo que ya tienes?
5. ¿Quieres transcripción verificada de algún reel concreto antes de usarlo?
   (El resumen actual viene de caption + texto almacenado de Instagram.)
