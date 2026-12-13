---
title: "Manual del editor de estructuras 3D"
subtitle: "Herrero · versión 4.4.0"
lang: es
toc-title: "Índice"
---

# 1. Qué es el editor

El editor gráfico de Herrero sirve para **dibujar una estructura metálica con barras y nudos, en
metros reales**, y dejar que la app haga el resto: elige los perfiles que falten, calcula la
estructura y prepara el despiece, las soldaduras, los planos, el montaje, el render, la foto IA y el
presupuesto.

Trabaja de dos maneras:

- **Plano (2D)**: se dibuja un pórtico en alzado (una nave, una marquesina, una cercha, una
  entreplanta) y se repite *N pórticos cada S metros*. Con 1 pórtico, el dibujo es el propio plano
  de una barandilla, una valla, una cancela o un cartel.
- **Espacial (3D)**: en cuanto hay nudos a distinto fondo, el dibujo es **la estructura entera en el
  espacio** (pórticos, correas, vigas de atado, cruces…) y se calcula como un conjunto de barras
  espaciales, con viento en las dos direcciones.

![El editor en la vista 3D: herramientas a la izquierda, edición y vista arriba a la derecha, datos de la barra elegida en el panel lateral.](img/manual-editor-3d/editor-3d.png)

# 2. Cómo abrirlo

- **Desde el inicio**: botón **Dibujar la estructura (editor gráfico)**. Se abre con una hoja y
  puedes cargar una plantilla.
- **Desde la ficha de un proyecto**: botón del **compás** (arriba). Abre la estructura de esa ficha
  (aunque se describiera con texto o voz) con los perfiles ya calculados fijados. Cambia lo que
  quieras y pulsa **Aplicar**: la ficha se recalcula.

## Plantillas («Empezar desde…»)

El botón de plantillas de la barra superior carga un punto de partida:

| Plantilla | Qué crea |
|---|---|
| Pórtico a dos aguas (nave) | Un pórtico que se repite (2D) |
| **Nave completa en 3D** | Pórticos, correas, vigas de atado y cruces en el espacio |
| Marquesina a un agua | Pórtico de una sola pendiente |
| Entreplanta / plataforma | Pórtico de forjado (suelo de chapa lagrimada) |
| Cercha en celosía | Cordones y diagonales |
| Barandilla (alzado) | Montantes, pasamanos y barrotes |
| Hoja en blanco | Nada: empiezas desde cero |

# 3. La pantalla

| Zona | Qué hay |
|---|---|
| **Barra superior** | Deshacer, Rehacer, Encajar el dibujo, Empezar desde…, Ayuda y **Calcular** (o **Aplicar** si vienes de una ficha). |
| **Izquierda** | Herramientas: *Mover / elegir*, *Barra*, *Apoyo*, *Borrar* y *Girar la vista 3D*. |
| **Arriba a la derecha** | *Elegir varios*, **Copiar**, **Cortar**, **Pegar**, **Duplicar**; debajo, la **vista** (Alzado, Planta, Lateral, 3D), el **plano de trabajo** y sus flechas ◀ ▶. |
| **Abajo a la derecha** | **Rejilla** (1 cm a 1 m) y **Orto** (ajuste horizontal / vertical). |
| **Panel lateral** | Datos de la estructura, de la barra o del nudo elegido, o de la selección. En pantallas estrechas (móvil) va debajo del dibujo. |
| **Abajo a la izquierda** | Ejes de referencia: *ancho*, *altura* y *fondo*. |

Los ejes del editor son siempre **ancho** (horizontal del pórtico), **altura** y **fondo** (la
dirección en la que se repiten los pórticos).

## Colores de las barras

Cada función tiene su color: **pilares y montantes** en azul, **vigas y viguetas** en verde,
**dinteles y cordón superior** en rojo, **correas** en turquesa, **cordón inferior** en granate,
**diagonales, arriostramientos y atados** en naranja, **pasamanos y barrotes** en morado. Junto a
cada barra se lee su longitud.

# 4. Vistas y plano de trabajo

## Las cuatro vistas

Se cambian con el selector de vista o con las teclas **1 a 4**:

| Tecla | Vista | Se ve… | Plano de trabajo |
|---|---|---|---|
| 1 | **Alzado** | ancho × altura | fondo fijo |
| 2 | **Planta** | ancho × fondo | altura fija |
| 3 | **Lateral** | fondo × altura | ancho fijo |
| 4 | **3D** | perspectiva que se gira | el que elijas con el icono de capas |

## El plano de trabajo

Todo lo que dibujas, mueves o pegas cae sobre el **plano de trabajo**, que se lee arriba a la
derecha: por ejemplo *fondo 0,00 m* en alzado o *altura 5,00 m* en planta.

- **◀ ▶** saltan al plano anterior o siguiente donde ya hay nudos (de pórtico en pórtico, de
  forjado en forjado).
- **Tocando el valor** se escribe uno exacto (por ejemplo, *fondo 12,5*).
- En alzado, planta y lateral, lo que **no está en el plano** se ve atenuado: así trabajas un
  pórtico sin que te estorben los demás.
- En la vista **3D**, el icono de **capas** elige sobre qué plano se dibuja: *Alzado (fondo fijo)*,
  *Planta (altura fija)* o *Lateral (ancho fijo)*. La rejilla del plano se ve en perspectiva.

## Girar, desplazar y ampliar

| Acción | Ratón | Táctil |
|---|---|---|
| Ampliar / reducir | Rueda | Pellizcar con dos dedos |
| Desplazar | Botón derecho y arrastrar | Dos dedos (en 2D, también un dedo en vacío con *Mover / elegir*) |
| Girar la vista 3D | Botón central y arrastrar, o herramienta **Girar** | Un dedo en vacío en la vista 3D, o herramienta **Girar** |
| Encajar todo | Botón **Encajar el dibujo** | Igual |

# 5. Dibujar nudos y barras

## Herramienta Barra

- **Arrastra** de un punto a otro, o **toca el inicio y después el final** (aparece un aviso
  *Toca el final de la barra* con las coordenadas del inicio).
- El punto se **ajusta** a la rejilla, a los nudos existentes y, con **Orto**, a horizontal o
  vertical. Mientras dibujas ves la barra fantasma y su punto final.
- Los nudos se crean solos en los extremos. Si empiezas o terminas **en mitad de otra barra**, esa
  barra se parte y quedan unidas.
- En la vista 3D se puede **unir cualquier nudo con otro de distinto fondo**: así se dibujan correas,
  vigas de atado y cruces entre pórticos.

**Consejo**: elige la rejilla según la pieza: 0,25–0,5 m para naves, 5 cm para barandillas,
1 cm para ajustes finos. Lo exacto se escribe después en el panel.

## Herramienta Mover / elegir

- **Arrastra un nudo** para moverlo (dentro del plano de trabajo); las barras que llegan a él le
  siguen.
- **Toca una barra o un nudo** para ver y cambiar sus datos en el panel.
- Con ratón, **arrastrar en vacío** dibuja un rectángulo de selección.

## Herramienta Borrar

Toca un nudo (se borra con sus barras) o una barra. Todo se deshace con **Ctrl+Z** o el botón
Deshacer.

## Herramienta Pasar a 3D

Si tienes un pórtico repetido (*Pórticos* mayor que 1 en el panel de la estructura), el botón
**Pasar a 3D (editar cada pórtico, correa y cruz)** crea la estructura completa en el espacio:
todos los pórticos, y, si están marcadas, las **correas y vigas de atado** y las **cruces de San
Andrés en vanos extremos**. Desde ahí cada barra se edita por separado.

![Un pórtico a dos aguas en alzado, repetido 5 veces cada 5 m, con el pilar elegido.](img/manual-editor-3d/alzado.png){width=90%}

# 6. Datos de barras: función, perfil y longitud

Al tocar una barra, el panel muestra **Barra N** con:

- **Función**: Pilar, Viga, Correa, Dintel, Vigueta, Cordón superior, Cordón inferior, Diagonal de
  celosía, Montante de celosía, Arriostramiento, Viga de atado, Montante de barandilla, Pasamanos /
  larguero, Travesaño, Barrote, Zanca, Bastidor, Soporte / garra… La función decide las cargas que recibe, qué familia de perfiles se prueba y cómo
  sale en el despiece y los planos. Las vigas, dinteles, viguetas, cordones superiores y zancas
  reciben la carga de cubierta o de suelo.
- **Perfil**: *Automático* (lo elige la app) o uno del catálogo, con búsqueda: escribe
  «IPE 200», «SHS 100x4», «HEB 160», «L 50x5»… El prontuario tiene 37 series y casi 1.900
  perfiles. Un perfil fijado se respeta en el cálculo (y se avisa si no cumple).
- **Longitud** exacta en metros (mueve el nudo final) e **inclinación** o ángulo.
- **Articulada en los extremos (solo axil)**: para diagonales, cruces y tirantes. Al cambiar la
  función se pone el valor habitual.

## Material (acero) y acabado

El **tipo de acero** (S235, S275, S355…), el acabado y el color no se fijan por barra: se eligen en
la ficha, en **Ajustar parámetros** y en la pestaña **Render**. El panel de la estructura sí fija el
**Tipo** (nave, marquesina, entreplanta, barandilla…, que decide cargas, textos y foto IA) y la
**Cubierta / suelo** (por ejemplo *chapa grecada*, *panel sándwich*, *chapa lagrimada*).

# 7. Apoyos y cargas

## Apoyos

Con la herramienta **Apoyo**, cada toque sobre un nudo pasa por **empotrado → articulado → libre**.
También se elige en el panel del nudo (*Libre / Articulado / Empotrado*), donde además se escriben
sus coordenadas exactas (*Horizontal, Altura, Fondo*) y se ve cuántas barras llegan. Los nudos que
dibujas en el suelo nacen empotrados.

## Cargas

No se dibujan a mano: las pone la app según el **tipo** de estructura, la **cubierta o suelo** y los
parámetros de la ficha:

- **Peso propio** de los perfiles y **carga muerta** de la cubierta o suelo, repartida en las barras
  que la reciben (correas o viguetas si las hay; si no, las de menor luz), con su ancho de carga.
- **Nieve / mantenimiento** en cubiertas y **sobrecarga de uso** en suelos.
- **Viento** qb sobre los pilares de fachada, **en las dos direcciones** (presión y succión).
- **Empuje en pasamanos** en barandillas (CTE DB-SE-AE 3.2) y, si se indica, una **carga puntual**.

Para cambiar nieve, viento, carga puntual o acero: en la ficha, **Ajustar parámetros** y
**Recalcular**. Las medidas de una estructura dibujada solo se cambian en el editor.

# 8. Elegir varios, copiar, pegar y duplicar

## Elegir varios

- **Mayús o Ctrl + clic** añade o quita barras y nudos.
- Con ratón, **arrastra un rectángulo** en vacío.
- En táctil, activa **Elegir varios** (arriba a la derecha) y toca o arrastra.
- **Ctrl+A** elige todo.

El panel muestra **Selección: n barras, m nudos**, los metros de perfil, y deja cambiar la
**Función de todas** a la vez o **borrarlas** (Supr).

## Copiar, cortar y pegar

1. Elige lo que quieras copiar y pulsa **Copiar** (Ctrl+C) o **Cortar** (Ctrl+X).
2. Pulsa **Pegar** (Ctrl+V). Aparece el aviso *Toca o arrastra dónde va la copia*.
3. La copia **sigue al ratón o al dedo** sobre el plano de trabajo; su punto de referencia es el
   **pie más bajo**. Toca para colocarla. Esc o la ✕ del aviso cancelan.
4. Si cae sobre nudos o barras existentes, **queda unida** a ellos.

El portapapeles se mantiene mientras la app está abierta: puedes copiar en un proyecto y pegar en
otro.

## Duplicar

Con algo elegido (una barra, un nudo o una selección), el panel tiene la sección **Duplicar**:

- **Ancho, Altura, Fondo**: el desplazamiento de cada copia, en metros (se propone uno automático).
- **Copias**: cuántas (hasta 100).
- **Unir con la anterior (correas / atado)**: une cada copia con la anterior con correas (en los
  faldones) y vigas de atado.

Pulsa **Duplicar** (o Ctrl+D). Ejemplos: un pilar cada 5 m de ancho (Ancho 5, Copias 3); un pórtico
cada 5 m de fondo con correas (Fondo 5, Copias 4, Unir marcado).

# 9. Calcular y leer los resultados

## Antes de calcular

El panel de la estructura resume barras, nudos, metros de perfil y dimensiones, y avisa de lo que
falta:

- *Dibuja al menos una barra.*
- *Marca al menos un apoyo.*
- *Hay n barra(s) sin unión con ningún apoyo.*
- Separación entre pórticos demasiado pequeña.

## Calcular

Pulsa **Calcular** (o **Aplicar** si vienes de una ficha). La app:

1. Hace un **análisis matricial elástico de primer orden**: en 2D el del pórtico; en 3D de
   **barras espaciales** con 6 grados de libertad por nudo (flexión en los dos ejes, torsión, axil).
2. Combina las cargas en **ELU** (1,35G + 1,5Q + 0,9W; 1,35G + 0,75Q + 1,5W; 0,8G + 1,5W, con
   viento en cada dirección) y **ELS** (G + Q).
3. **Dimensiona** cada grupo de barras de la misma función con el Eurocódigo 3 (pandeo, flexión
   esviada, cortante y flecha), respetando los perfiles que fijaste.
4. Prepara placas base, anclajes, zapatas orientativas, uniones soldadas, ejiones de correas y
   orejetas de arriostramiento.

Si la estructura **se mueve sin deformar las barras** (es un mecanismo), avisa: añade apoyos,
empotra los pies o pon diagonales o cruces.

## Leer los resultados en la ficha

| Pestaña | Qué mirar |
|---|---|
| **Resumen** | *Perfiles recomendados* por función; *Comprobaciones (ELU / ELS)* con el aprovechamiento de cada una: **verde** hasta 85 %, **naranja** 85–100 %, **rojo** si pasa del 100 %; *Hipótesis y normativa* (cargas, combinaciones, reacción pésima en apoyos, zapatas) y avisos. |
| **Despiece** | Barras con marca, perfil, longitud y peso; placas, tornillos y anclajes. |
| **Soldadura** | Cuadro de uniones: nudo, tipo de cordón, garganta y longitud. |
| **Isométrica** | La estructura en 3D con marcas (P1, D1, C1, X1…) y cotas. |
| **Planos** | Alzados, planta de cimentación y detalles. |
| **Montaje** | Secuencia de replanteo, armado, soldadura, izado y cubierta. |
| **Render** | Acabado y color RAL; desde aquí, la foto IA. |
| **Presupuesto** | Material, mano de obra y total. |

![La ficha de una nave calculada desde el editor: pestaña Isométrica con marcas y cotas.](img/manual-editor-3d/isometrica.png){width=90%}

**Importante**: es un **predimensionado** elástico de primer orden. Revisa apoyos, uniones y
estabilidad global (pandeo lateral, efectos de segundo orden) antes de fabricar.

# 10. Guardar y exportar

- El dibujo **se guarda con el proyecto** (disquete de la ficha). Al volver a abrir el compás, sale
  tal como lo dejaste.
- Desde el menú **Exportar** de la ficha:
  - **Proyecto completo (PDF)** y **Apartados por separado (PDF)** (A4/A3, también apaisado).
  - **Despiece (CSV / Excel)**.
  - **Planos CAD A3 (PDF)** y **para plotter (PDF B/N)**.
  - **Planos 2D (DXF)** y **Modelo 3D (DXF)** para AutoCAD u otros CAD.
  - **SketchUp 2017 (.dae)**.

# 11. Atajos de teclado

| Atajo | Acción |
|---|---|
| Ctrl+Z / Ctrl+Mayús+Z | Deshacer |
| Ctrl+Y | Rehacer |
| Ctrl+C / Ctrl+X / Ctrl+V | Copiar / Cortar / Pegar |
| Ctrl+D | Duplicar (se puede mantener pulsado) |
| Ctrl+A | Elegir todo |
| Supr / Retroceso | Borrar lo elegido |
| Esc | Cancelar barra, pegado o selección |
| 1 / 2 / 3 / 4 | Alzado / Planta / Lateral / 3D |

Los atajos no actúan mientras se escribe en un campo. En Mac, Cmd hace de Ctrl.

# 12. Flujo de trabajo recomendado: nave en 3D

1. **Empezar desde… → Pórtico a dos aguas** (o *Nave completa en 3D* para ir directo).
2. En **Alzado**, ajusta luz, altura de pilares y cumbrera escribiendo las longitudes.
3. En el panel: **Pórticos** 5, **Separación** 5 m; marca *Correas y vigas de atado* y *Cruces*.
4. **Pasar a 3D**. Revisa en la vista **3D** (tecla 4) y gira para verla entera.
5. ¿Pilares de hastial o una entreplanta? Elige el plano con ◀ ▶, dibuja y usa **Duplicar**.
6. Fija los perfiles que ya tengas en almacén; deja el resto en *Automático*.
7. **Calcular**. Mira el Resumen: todo en verde o naranja. Si algo sale rojo, cambia el perfil o
   añade arriostramiento y vuelve con el compás.
8. Guarda y exporta el dossier, los DXF y el despiece.

# 13. Consejos y problemas frecuentes

- **«Es un mecanismo»**: falta un apoyo, los pies están todos articulados sin cruces, o hay barras
  articuladas formando un cuadro sin diagonal. Empotra los pies o añade cruces.
- **Barras sin unión**: una barra terminó cerca de un nudo pero no en él. Activa la rejilla, usa
  *Mover / elegir* y suelta el extremo sobre el nudo, o escribe las coordenadas.
- **No puedo dibujar donde quiero en 3D**: comprueba el plano de trabajo (icono de capas y valor de
  fondo / altura / ancho).
- **Lo que hay en otros pórticos no se ve**: en 2D se atenúa lo que no está en el plano; pasa a la
  vista 3D o salta de plano con ◀ ▶.
- **Un perfil fijado no cumple**: la app lo respeta y lo marca en rojo; cambia a *Automático* para
  que proponga uno.
- **Móvil o tableta**: el panel va debajo; usa *Elegir varios* para seleccionar y dos dedos para
  moverte. La herramienta *Girar* evita girar sin querer.
- **Ayuda en la app**: el botón **?** del editor resume todo esto.
