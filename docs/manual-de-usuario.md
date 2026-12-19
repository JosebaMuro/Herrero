# Efesto · Manual de usuario (v4.3)

Efesto es una oficina técnica de bolsillo para talleres de estructura metálica, herrería y
calderería. Funciona en Android, iPhone, Windows y Linux, sin conexión salvo para descargar modelos,
buscar distribuidores o situar direcciones en el mapa.

> Los resultados son un **predimensionado orientativo**. Un técnico competente debe revisarlos y
> firmarlos antes de fabricar o montar.

## 1. Calcular una estructura

1. En la pantalla principal, describe lo que necesitas: tipo, medidas, altura, cubierta o uso,
   material, acabado y población. Ejemplo: *«Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto,
   panel sándwich, galvanizada»*. Mientras escribes salen sugerencias del vocabulario del oficio.
   Con el **micrófono** del campo puedes dictarlo (Android: reconocimiento de voz del móvil;
   Windows: dictado de Windows).
2. Pulsa **Calcular estructura**. Arriba sale **«Lo que voy a dibujar»**, un resumen en una frase
   (*«Escalera en L, sube 3,50 m, 1 m de ancho, con barandilla a ambos lados»*): **toca cualquier dato** para
   corregirlo. Debajo está la ficha **«Lo que he entendido»** con cada dato y de dónde sale (lo has
   dicho tú, deducción de oficio, IA o valor habitual). Cada corrección se guarda en el equipo y la app
   la usa con peticiones parecidas: aprende tu forma de hablar (sin límite de correcciones).
   - Si la descripción junta varias piezas (*«altillo con escalera de acceso y barandilla en el
     frente»*, *«escalera en L con barandilla a ambos lados y rellano»*), la tarjeta **Piezas y cómo
     van** dice qué va sobre qué, a qué lado y en qué tramo. Si una pieza es otra estructura, el botón
     **Calcular también la escalera** la calcula aparte con su altura.
   - La tarjeta **Norma y medidas** comprueba la ficha antes de dibujar: altura de barandillas
     (0,90 / 1,10 m), huecos de 10 cm, ancho de escaleras y tramos de más de 3,20 m sin meseta,
     escalas de gato, pasarelas, altillos, plazas de coche, pendiente de la cubierta y medidas que no
     suman. Cada aviso trae arreglos de un toque o *Está bien así*; si algo no cumple, la app pregunta
     antes de calcular.
3. Pulsa **Calcular**. Se abre el proyecto con sus pestañas: Resumen, Despiece, Soldadura,
   Isométrica, Planos, Montaje, Render y **Presupuesto**.

También puedes empezar desde un plano: **Importar plano** (PDF de CAD, PDF escaneado, foto o croquis),
o con **Voz y croquis a mano**: dicta o escribe lo que es (*«marquesina para dos coches, panel
sándwich»*) y dibuja con el dedo, el lápiz o el ratón la planta o el alzado con las cotas escritas al
lado. **Leer croquis y cotas** pasa el dibujo a la visión IA (SmolVLM local o el endpoint) y añade a
tu texto las medidas que no habías dicho.

**Materiales.** En *Catálogo → Materiales* tienes el repositorio de materiales que entiende la app
(perfiles, chapas, cubiertas, suelos, cerramientos, vidrio y rellenos) con buscador, usos, medidas
y pesos. Puedes nombrarlos como los llames en tu zona: *calaminón* (chapa grecada), *calamina*
(chapa ondulada), *onduline*, *chapa estriada* (lagrimada), *policarbonato alveolar*, *llanta*…
La cubierta elegida da el peso propio al cálculo y el aspecto al render y a la foto IA. Las medidas
de perfil (*«llanta de 30x5 mm»*, *«tubo 80x80»*) ya no se confunden con las de la estructura.

**Perfiles (v4.3.0-n).** En *Catálogo → Perfiles* está el prontuario completo: IPE, IPN, HEA, HEB,
HEM, UPN, UPE, angulares de alas iguales y desiguales, T, tubo cuadrado, rectangular y redondo,
redondo, cuadradillo macizo, llanta y los conformados de chapa (correas C y Z, omegas), con peso,
área, inercias y módulo plástico, y buscador. Pide cualquiera por su nombre en la descripción
(*«pilares HEA 240, correas Z 200x70x20x2,5, zancas UPE 200, dinteles de angular 100x50x8»*) y la
app lo calcula con ese perfil. También entiende los nombres antiguos (IPB = HEB, IPBl = HEA,
IPBv = HEM, *doble te* = IPE) y más aceros: S235/S275/S355 con su tenacidad, S420 y S460, aceros
N y M, tubo estructural S275J0H/S355J2H, chapa galvanizada S280GD/S350GD, inox 304L, 316L,
ferrítico 430 y dúplex, y aluminios 6060, 6063, 6061, 6005A, 6082 y 5083.

**Prontuario ampliado (v4.3.0-o).** El catálogo pasa a 37 series y casi 1.900 perfiles: IPE hasta el
750 con las variantes IPE A e IPE O, HEAA y HD, UPN 30 a 400, UAP, todos los angulares, tubos con
todos sus espesores (cuadrado hasta 400, rectangular hasta 500x300, redondo hasta Ø 610), tubo de
cerrajería (1 a 1,5 mm), tubería de pulgadas, redondos hasta Ø 120, llantas hasta 400x50, correas C,
Z y sigma, U y angular de chapa plegada, tubo de inoxidable y perfiles de aluminio, carriles,
celosías ligeras, tramex y, como equivalencias, las series británicas (UB, UC) y americanas (W, S).
Arriba hay filtros por grupo y el buscador encuentra por medidas (*«80x40»*, *«ub 305x165»*).
En la descripción valen también *«tubo de 1 1/2 pulgadas»*, *«IPR 10x22»*, *«PTR 100x100x4»*,
*«correas de montén»*, *«caño»*, *«platina»* o *«fierro»*. Si la estructura es grande y la serie
habitual no llega, la app sigue con los tamaños mayores (por ejemplo, IPE 750).

**Comprensión sin modelos.** Aunque no tengas descargado ningún modelo de IA, la app entiende para
qué es lo que pides aunque no nombres la estructura: *«algo para que no se mojen las motos»* es una
marquesina, *«para que no se caigan los niños del balcón»* una barandilla y *«guardar palés en tres
niveles»* una estantería. Con jina o e5 descargados, este «embedding del oficio» se suma al del
modelo para desempatar.

**Acabado y color del render.** En la pestaña Render eliges por separado el **acabado o material**
(galvanizado, lacado/pintado, galvanizado + lacado, imprimación, oxirón, corten, inox, aluminio
anodizado o lacado) y el **color RAL** (los más usados como muestras y *Más RAL…* con buscador por
código o nombre). *Natural* deja el color propio del material. Si eliges un color sobre galvanizado o
aluminio, pasa a galvanizado + lacado o aluminio lacado. Lo que digas en la descripción (*«lacado RAL
9005»*, *«galvanizada y lacada en verde»*) rellena los dos al abrir el proyecto. El acabado y el color
se usan en el visor 3D, en el PDF, en los modelos 3D exportados y en la foto IA, que adapta el suelo al
color (losa oscura con colores claros y grava en lugar de césped con los verdes).

**Foto realista fiel al render.** En la pestaña Render, *Foto IA* convierte el render en una foto: la
IA pone el entorno (suelo de hormigón, césped, cielo), la luz y el aspecto real de los materiales,
pero la estructura es **siempre la del render**: mismas piezas, medidas, proporciones y posición. Las
sombras son las que calcula el render. *Realismo del entorno* (Discreto, Equilibrado, Máximo) solo
decide cuánto se reinventa el fondo. Al terminar, la app comprueba que la estructura casa con el
render y lo dice debajo de la foto (*Estructura idéntica al render*); si una pasada la hubiera
alterado, se queda la versión sin esa pasada. En PC tarda unos 40 s (antes unos 15 s): son tres
pasadas en lugar de una.

**Barandilla sobre el peto del balcón.** Escribe la altura exterior (lo que sobresale por fuera) e
interior (lo que baja por dentro, donde se ancla), el vuelo hacia dentro, los listones y las llantas.
Ejemplo: *«Barandilla de balcón de 5 listones de 20x50 mm horizontales, llanta de 30x5 vertical en
extremos y centro, 170 mm de llanta hacia el interior, altura exterior de 390 mm e interior de
685 mm, con soporte para tiestos»*. Si no das la longitud se suponen 3 m: corrígela en la ficha.

**Terreno y superficie de instalación (v4.3.0-h).** Di cómo es el sitio y la app lo lleva a la
geometría, al despiece, a la cimentación y a los planos:

- *Terreno no llano*: «en terreno con pendiente del 8 %» (o en grados), «con un desnivel de 1,2 m»,
  «un escalón de 40 cm en el suelo», «en bancales, 3 niveles con 40 cm de desnivel cada uno»,
  «en ladera», «el terreno baja hacia el fondo» (a lo ancho; por defecto, a lo largo). Las
  estructuras con cubierta o suelo se mantienen a nivel: la altura pedida es la del punto más alto
  y los pilares del lado bajo crecen (se comprueba su pandeo con la longitud real). Vallas y
  barandillas siguen el terreno con paños inclinados o, si escribes «valla escalonada» o la pendiente
  es fuerte, en paños escalonados. A la cancela se le avisa del roce de la hoja.
- *Sobre qué va y cómo se ancla*: «sobre solera», «en la azotea» o «sobre forjado», «anclada al canto
  del forjado de 25 cm», «adosada a la pared de ladrillo hueco», «sobre murete de 50 cm», «al peto»,
  «en terreno natural con postes hincados», «tornillos de cimentación», «sobre roca», «en un patio
  de adoquín», «sobre una tarima de madera», «sobre la cubierta de la nave». Cambian las zapatas
  (desaparecen sobre solera o forjado), los anclajes del despiece (químico, con tamiz en fábrica
  hueca, lateral con placa PL…) y los avisos de distancias al borde.
- *Detalles puntuales*: «hay una bajante a 3 m», «una arqueta», «un árbol», «junta de dilatación»,
  «suelo irregular con pies regulables»… Si un pilar cae a menos de 30 cm del obstáculo, se avisa.

En la ficha aparece la fila **Terreno y apoyo** (se puede corregir) y en los alzados se dibuja el
perfil del terreno con sus cotas; en la planta de cimentación, la cota de cada zapata.

### 1.1 Dibujar la estructura (editor gráfico, v4.3.0-m)

En el inicio, **Dibujar la estructura (editor gráfico)**. Se dibuja en alzado y en metros reales:

- **Qué se dibuja**: un pórtico (nave, marquesina, entreplanta, cercha…) que se repite en *N
  pórticos cada S metros*, o, con 1 pórtico, el propio plano de una barandilla, valla, cancela o
  cartel. Arriba a la derecha, **Empezar desde…** carga una plantilla.
- **Herramientas** (a la izquierda): *Mover / elegir*, *Barra*, *Apoyo* y *Borrar*.
  - *Barra*: arrastra de un punto a otro, o toca el inicio y después el final. Se ajusta a la
    rejilla (abajo a la derecha, de 1 cm a 1 m), a los nudos existentes y, con **Orto**, en
    horizontal o vertical. Si empiezas en mitad de otra barra, se parte y quedan unidas.
  - *Apoyo*: toca un nudo para pasar de empotrado a articulado y a libre. Los nudos que dibujas en el
    suelo nacen empotrados.
  - *Mover / elegir*: arrastra un nudo para moverlo; toca una barra o un nudo para ver sus datos.
- **Datos de una barra**: función (pilar, viga, dintel, cordón, diagonal, pasamanos, barrote…),
  perfil (*Automático* o uno del catálogo, con búsqueda: «SHS 100x4», «IPE 200»…), longitud exacta
  y si va articulada (solo axil, como las diagonales). **Datos de un nudo**: coordenadas exactas y
  apoyo.
- **Ratón**: rueda para ampliar, botón derecho para desplazar y central para girar la vista 3D;
  Ctrl+Z / Ctrl+Y, Supr y Esc. **Táctil**: un dedo dibuja o mueve (en 3D, en vacío gira la vista),
  dos dedos desplazan y amplían.
- **Calcular**: la app hace un análisis del pórtico, elige los perfiles que faltan y abre la ficha
  completa (despiece, soldadura, planos, montaje, render, foto IA y presupuesto). Si el dibujo se
  puede mover sin deformar las barras (falta un apoyo o una diagonal), lo avisa.
- **En 3D (v4.3.0-p)**: arriba a la derecha se elige la vista (**Alzado, Planta, Lateral o 3D**,
  teclas 1-4) y el **plano de trabajo** («fondo 0,00 m»: con ◀ ▶ se salta al plano anterior o
  siguiente y tocando el valor se escribe). Se dibuja y se mueve sobre ese plano; en alzado, planta
  y lateral lo que no está en el plano se ve atenuado. La vista 3D se gira con la herramienta
  **Girar la vista 3D**, con el botón central del ratón o con un dedo en vacío; en 3D cualquier nudo
  se une con otro de distinto fondo (correas, atados, cruces) y el icono de capas elige el plano
  (alzado, planta o lateral). Con un pórtico repetido, **Pasar a 3D** crea la estructura entera
  (pórticos, correas, vigas de atado y cruces) para editar cada barra; también hay plantilla *Nave
  completa en 3D*. El cálculo en 3D es de barras espaciales con viento en las dos direcciones.
- **Copiar, pegar y duplicar (v4.3.0-p)**: elige una barra, un nudo o varios (Mayús/Ctrl + clic,
  arrastrar un rectángulo con el ratón o el botón **Elegir varios** en táctil). En la barra de
  acciones de lo elegido: **Copiar** (Ctrl+C), **Cortar** (Ctrl+X) y **Duplicar** (Ctrl+D); **Pegar** (Ctrl+V) sigue arriba a la derecha.
  Al pegar, la copia sigue al ratón o al dedo sobre el plano de trabajo (su punto de referencia es
  el pie más bajo) y se coloca al tocar; si toca nudos o barras existentes, queda unida a ellos.
  *Duplicar* repite lo elegido con el desplazamiento del panel (ancho, altura y fondo) y el número
  de copias, p. ej. un pilar cada 5 m o un pórtico cada 5 m de fondo, y con *Unir con la anterior*
  pone correas (en faldones) y vigas de atado entre copias. Ctrl+A elige todo; con varias barras
  elegidas se cambia su función a la vez o se borran juntas (Supr), y todo se deshace con Ctrl+Z.
- **Edición cómoda en PC y en táctil (v4.4.0-f)**:
  - **Barras encadenadas**: con *Barra*, al tocar el final empieza la siguiente desde ahí (como una
    polilínea). Se termina tocando otra vez el último punto, con **Intro**, **Esc** o **Terminar**;
    el botón bajo las herramientas cambia a barras sueltas.
  - **Medida escrita**: tras el primer punto aparece el campo *Medida* (en PC basta con empezar a
    teclear): `3,5` = longitud hacia el puntero o siguiendo la última barra; `3,5<90` = longitud y
    ángulo desde la horizontal del plano; `2;1,5` = desplazamiento horizontal;vertical.
  - **Imán**: además de nudos (□) y rejilla, se ajusta al **punto medio** de una barra (△) y a un
    **punto de la barra** a pasos de la rejilla (✕); la barra se parte y quedan unidas.
  - **Mover**: arrastra un nudo, una barra o todo lo elegido; al soltar se une a los nudos o barras
    donde cae. Las **flechas** mueven lo elegido un paso de rejilla (Mayús, diez pasos).
  - **Menú contextual**: **clic derecho** (sin arrastrar) o **mantener pulsado** con el dedo sobre
    una barra, un nudo o el vacío: propiedades, partir en 2 o en 3, articular o hacer rígida, elegir
    todas las barras de esa función, cambiar el apoyo, dibujar una barra desde ese nudo, pegar aquí…
  - **Barra de acciones** de lo elegido (abajo): copiar, cortar, duplicar, partir, propiedades y
    borrar.
  - **Lupa táctil**: al dibujar, mover o pegar con el dedo, un círculo ampliado encima del dedo
    enseña a qué nudo o barra se ajusta el punto.
  - **Móvil**: las propiedades van plegadas en una franja abajo (se abren al tocarla, con el botón
    *Propiedades* de la barra de acciones o con doble toque en una barra); doble toque en vacío
    encaja el dibujo. En el ordenador, el puntero resalta lo que hay debajo y abajo se ven la ayuda
    de la herramienta y las coordenadas.
  - **Teclado**: M elegir, B barra, A apoyo, E borrar, O girar, F encajar, R cambia la rejilla,
    P parte la barra, RePág/AvPág cambian de plano, + y − amplían.
- **Desde una ficha** (también de una estructura descrita con texto o voz): el botón del **compás**
  abre su primer pórtico (o su alzado) en el editor con los perfiles calculados fijados; cambia lo
  que quieras y pulsa **Aplicar**. El dibujo se guarda con el proyecto; las cargas, el acero y la
  tipología se siguen cambiando en *Ajustar parámetros*.

## 2. Guardar y gestionar proyectos

- En el proyecto, pulsa el **disquete** (arriba). Escribe nombre, cliente, obra, estado y notas.
  Desde entonces los cambios (ajustar parámetros, acabado, foto IA, presupuesto) se guardan solos;
  el icono de la nube indica que está guardado.
- Toca el **título** del proyecto para cambiar sus datos o su estado.
- **Proyectos guardados** (icono de carpeta o botón de la pantalla principal): busca por nombre,
  cliente o tipo y filtra por estado. En el menú de cada proyecto: *Datos y estado*, *Duplicar*
  (para una variante o un trabajo parecido), *Historial* y *Borrar*.
- Los últimos proyectos aparecen también en la pantalla principal.
- Al abrir un proyecto se recalcula con la versión actual de la app, así que siempre está al día.

Estados: Borrador → Presupuestado → Aceptado → En fabricación → En montaje → Terminado (o Descartado).
Al imprimir el presupuesto de un borrador, pasa a *Presupuestado* automáticamente.

## 3. Precios: facturas, tarifas y proveedores

Icono **€** de la pantalla principal (o desde la pestaña Presupuesto).

### 3.1 Importar una factura o tarifa
1. Pestaña **Precios** → **Importar factura o tarifa** (PDF o imagen) o **Foto de factura**.
2. Efesto lee el texto en el propio equipo (los PDF escaneados y las fotos usan el OCR local; la
   primera vez se descarga, unos 16 MB). La factura no sale de tu dispositivo.
3. Revisa: proveedor, CIF, dirección, fecha y nº de factura. Pulsa el globo junto a la dirección
   para situar al proveedor en el mapa (necesario para filtrar por radio).
4. Cada línea muestra el material reconocido (por ejemplo *IPE 200*, *SHS 80x3*, *CHAPA 10*,
   *TORNILLO M16*), cantidad, precio neto con descuento e importe. Solo se leen las líneas en las que
   cantidad × precio cuadra con el importe. Toca ✎ para corregir una línea y marca las que quieras
   guardar.
5. **Guardar**. Si el proveedor ya existía (mismo CIF o nombre) se reutiliza.

Las tarifas con líneas del tipo «IPE 200 …… 1,10 €/kg» o «Tubo 60x60x2 … 4,20 €/m» se leen igual.
También puedes añadir un **precio a mano** o borrar uno deslizándolo.

### 3.2 Ubicación y radio
Pestaña **Ubicación**:
- **Usar mi ubicación actual** (GPS o red) o escribe tu población.
- **Radio de alcance** de 5 a 300 km: el presupuesto solo usa proveedores dentro del radio.
- *Usar también proveedores sin ubicación*: facturas cuya dirección no se pudo situar.
- *Antigüedad máxima* de los precios (3, 6, 12 o 24 meses).
- *Si hay varios proveedores*: mediana, el más barato o el más reciente.

### 3.3 Distribuidores cercanos
Pestaña **Distribuidores** → **Buscar distribuidores**: lista almacenes de hierros, aceros,
perfiles, ferralla, galvanizadores y suministros industriales dentro del radio, buscándolos a la vez
en todas las **bases de datos B2B abiertas y gratuitas** (sin clave ni pago) que cubren el país
de tu ubicación (o, sin ubicación, el del idioma del sistema):

| Fuente | Países | Licencia | Qué aporta |
|---|---|---|---|
| OpenStreetMap (Overpass) | todos | ODbL 1.0 | almacenes, teléfono, web, correo |
| Wikidata | Europa | CC0 | fabricantes y almacenes siderúrgicos con web |
| SIRENE (annuaire-entreprises.data.gouv.fr) | Francia | Licence Ouverte 2.0 | establecimientos activos con código NAF de metales, tubo, siderurgia y galvanizado |
| Enhetsregisteret (Brønnøysund) + Kartverket | Noruega | NLOD 2.0 | empresas activas por código NACE, teléfono y correo |
| Eurostat (precios industriales) | UE, EEE y candidatos | CC BY 4.0 | índice mensual del precio del acero y de los productos metálicos |

Si un mismo almacén sale en varias, se junta en uno y se completa (p. ej. el teléfono de
OpenStreetMap y la web de Wikidata); cada tarjeta dice de qué fuente sale. España no tiene un
registro mercantil abierto con actividad y dirección, así que allí se usan OpenStreetMap, Wikidata
y el índice de Eurostat. Debajo de la lista, **Evolución del precio del material** muestra el
índice de Eurostat del país y su variación a 3 y 12 meses, para saber cuánto ha cambiado una
factura o tarifa antigua.

Estas bases **no dan precios** de almacén; desde cada distribuidor puedes:
- **Pedir precio**: abre un correo (o SMS) con el pedido de material del proyecto.
- **Llamar** o abrir su **web**.
- **Leer precios de su web**: si publica una página de tarifas con «€/kg», «€/m»…, se leen y se
  revisan como una tarifa. Muchos almacenes no publican precios: en ese caso, pídeselos.
- **Guardar** como proveedor tuyo.

### 3.4 Tarifas del taller
Pestaña **Taller**: precio de la hora de taller y de montaje, gastos generales y beneficio, IVA, y
rendimientos (h/kg de fabricación, h/m de soldadura, h/kg de montaje, manos y rendimiento de la
pintura). Los rendimientos traen un valor de partida orientativo: ajústalos con tus tiempos reales.

## 4. Presupuesto del proyecto

Pestaña **Presupuesto** del proyecto:
- Partes: Materiales (barras del plan de corte con su merma, chapa +15 % de recortes, tornillería,
  cubierta y cerramientos), Fabricación, Soldadura (horas y consumible), Acabados (galvanizado por
  kg o pintura por m² o por litros) y Montaje.
- Debajo de cada línea se ve **de dónde sale el precio**: factura o tarifa, proveedor, fecha,
  distancia y si es de la misma medida o de otra medida de la misma familia (€/kg).
- Las líneas **sin precio** salen en rojo y no suman: toca la línea para fijar su precio en este
  proyecto (queda con una chincheta), o importa una factura.
- Toca *Transporte* o *Gastos generales* para poner el transporte, la grúa o un margen propio del
  proyecto.
- **Presupuesto en PDF** (versión para el cliente) y **Copiar petición de precio** (para pegar en un
  correo o WhatsApp).

## 5. Imprimir por apartados

Menú de exportar (icono de compartir) → **Apartados por separado (PDF)**. Elige los apartados:

| Apartado | Para | Contenido |
|---|---|---|
| Resumen | Dirección / cliente | Imagen, pesos, ratios y avisos |
| Memoria de cálculo | Oficina técnica | Materiales, hipótesis, comprobaciones, normativa |
| Materiales y pedido | Compras y almacén | Barras a pedir, chapa, tornillería, consumibles (sin precios) |
| Fabricación en taller | Taller | Despiece, chapas, plan de corte, isométrica y planos de detalle |
| Soldadura | Soldadores y calidad | Proceso, EXC, nivel de calidad, ensayos, uniones, normativa |
| Montaje en obra | Montadores | Secuencia, tornillería y anclajes, piezas, isométrica, planos de conjunto |
| Planos | Todos | Todas las láminas CAD |
| Presupuesto | Cliente | Con o sin precios unitarios y su origen |

Cada apartado empieza en página nueva, lleva en la cabecera el proyecto, el cliente, la obra y el
destinatario, y numera sus propias páginas («Soldadura · pág. 2 de 3»). Con **Un PDF por apartado**
se genera un archivo para cada uno, listo para enviar solo su parte a cada persona.

## 6. IA local y memoria

- Los modelos (comprensión, razonamiento, OCR, visión de croquis y foto IA) se descargan desde
  **Modelos de IA local** y funcionan sin conexión.
- **Foto IA de alta resolución** (solo PC): el modelo **SANA-Sprint** (transformador de difusión
  DiT de NVIDIA, unos 2,9 GB) genera la foto a **768 o 1024 px** en lugar de 512 px, con más detalle
  en el acero, las juntas y el entorno. La app lo recomienda sola si el equipo lo aguanta (16 GB de
  RAM, o 12 GB con tarjeta gráfica dedicada, y 4 GB libres); si no, sigue recomendando SD-Turbo
  *Ligero* o *Equilibrado*. La resolución se elige en *Ajustes de la foto IA*; la estructura sigue
  siendo la del render, igual que con SD-Turbo.
- **Comprensión en castellano** (opcional): en Modelos de IA local puedes elegir, en lugar de los
  modelos multilingües de serie, **jina-embeddings-v2-base-es** (comprensión, 162 MB) y, en PC,
  **Qwen3-4B-Thinking** (razonamiento, unos 3,5 GB y 8 GB de RAM o más). Este último razona en
  castellano antes de rellenar la ficha (tarda unos 2–3 minutos) y en la ficha puedes desplegar
  **Cómo lo ha razonado la IA**.
- **Ficha de interpretación**: la app lee primero las cifras con su sentido («24 m de luz», «7 m al
  alero», «500 kg por metro cuadrado») y la IA solo interpreta lo dudoso. Si algo no cuadra (cumbrera
  por debajo del alero, luz mayor que el fondo…) sale el aviso **Revisa estos datos**, y si falta un
  dato clave (cubierta, carga, acabado) la tarjeta **Para afinar** lo pregunta con respuestas de un
  toque. Cuando corriges la ficha y calculas, la corrección se guarda en el equipo como ejemplo para
  que la IA acierte con peticiones parecidas.
- **Carga de modelos** (en Modelos de IA local): en *Automático*, si el equipo tiene menos de 6 GB de
  RAM los modelos se cargan **por turnos** según el paso en que estés (ficha, planos, foto,
  facturas). Al pasar de un paso a otro se cancela lo que el nuevo paso no usa (por ejemplo, el
  razonamiento en segundo plano al ir a la foto IA) y se liberan las cachés. *Siempre* lo fuerza;
  *Nunca* permite varios modelos a la vez.
- **FreeLLMAPI integrado** (opcional): Efesto trae dentro
  [FreeLLMAPI](https://github.com/tashfeenahmed/freellmapi), que junta los planes gratis de muchos
  proveedores de IA tras un único endpoint, con su propio Node.js (Windows, Linux x64/ARM64 y
  Android). En **Ajustes** (rueda dentada de la pantalla principal) activa **Usar el endpoint de IA**
  con **Integrado**: Efesto lo arranca en este equipo (solo escucha en
  `127.0.0.1`), saca la clave sola y lo para al cerrar. Sin claves ya usa los proveedores gratis que
  no las piden; para más modelos, pulsa **Abrir panel** y añade tus claves en *Keys* (el panel se
  abre sin contraseña desde el propio equipo). Las claves se guardan cifradas en la carpeta de datos
  de Efesto. En iPhone no se puede arrancar un servidor dentro de una app: usa **Externo**.
- **Endpoint externo**: en Ajustes → **Externo (URL)** puedes usar otro FreeLLMAPI (app de escritorio
  en `:31415`, Docker en `:3001`), la pasarela de **Infinito / 9000 tokens** (`:8686`) o cualquier
  servidor compatible con OpenAI: URL base, clave y modelo (`auto`). En PC, si Infinito está
  instalado, sus direcciones y claves salen ya como botones. Desde el móvil usa la IP del PC (en
  Docker, arráncalo con `HOST_BIND=0.0.0.0`).
- **En todos los pasos**: con el endpoint activado, en *Pasos que usan el endpoint* marca dónde se usa
  (de serie, en todos): comprensión de la petición (embeddings), razonar la ficha, foto realista,
  leer planos (textos y cotas), interpretar croquis y leer facturas y tarifas (modelos con visión).
  Así no hace falta descargar ningún modelo local. La foto por el endpoint edita solo el fondo del
  render; si el servicio no sabe editar imágenes o cambia el encuadre, se usa el modelo local.
- En los dos casos **Probar conexión** hace una ficha de prueba, mira si hay embeddings y carga la
  lista de modelos; si el endpoint falla en un paso y tienes su modelo local, sigue el local. La
  tipología y las medidas las siguen decidiendo las reglas: de la IA solo se aceptan los datos que
  aparecen en tu texto.

## 7. Dónde se guardan los datos

- Proyectos y precios: carpeta de datos de la app (Android: privada de la app; Windows:
  `%APPDATA%\…\herrero\datos`; Linux: `~/.local/share/es.herrero.herrero/datos`).
- PDF, DXF, CSV y modelos 3D exportados: *Documentos/Herrero* (en Android, la carpeta de la app en
  el almacenamiento externo; se comparten al generarlos).

## 8. Linux

Descomprime `Efesto-linux-x64.tar.gz` y ejecuta `herrero/herrero` (app de escritorio, necesita
GTK 3) o `herrero/herrero-tui` (**TUI de terminal**, también sin escritorio). La ubicación por GPS
usa GeoClue y la elección de archivos, zenity o kdialog. Ver `LEEME.txt` dentro del paquete.

**Raspberry Pi 4/5 (y otros ARM64)**, con Raspberry Pi OS de **64 bits**:
- `.deb`: `sudo apt install ./Efesto-linux-arm64.deb`. Queda en el menú (Oficina) y en la terminal
  como `herrero` y `herrero-tui`. Se quita con `sudo apt remove herrero`.
- `.AppImage`: `chmod +x Efesto-linux-arm64.AppImage` y ábrelo; `--tui` abre la TUI de terminal.
  Si no arranca por FUSE, añade `--appimage-extract-and-run` o instala el `.deb`.
- La IA va en CPU (no hay CUDA). Con 4 GB de RAM usa los modelos ligeros; la foto IA es lenta.

- **TUI**: escribe la petición, revisa y corrige la ficha «Lo que he entendido» (↑↓ y «e») y recorre
  el resultado por pestañas (resumen, despiece, soldadura, comprobaciones, uniones, montaje, corte,
  presupuesto, normativa). «w» guarda el proyecto y «e» lo exporta todo (PDF, planos, DXF, 3D,
  render, CSV). Ctrl+P proyectos, Ctrl+T catálogo, Ctrl+G «IA y GPU» (motor, paquete CUDA, modelos,
  prueba de velocidad y endpoint de IA). Ver el apartado 11.
- **NVIDIA CUDA**: el paquete CUDA descargable acelera la IA en gráficas NVIDIA (también con poca
  memoria, p. ej. 6 GB). Si la gráfica no responde, se avisa con los comandos para arreglarlo y la
  IA sigue en CPU.
- **Instalador de Ubuntu** (`instalar-herrero-ubuntu.sh`): instala la app, el controlador NVIDIA y
  el arranque en modo texto con la TUI; `--preparar CARPETA` lo descarga todo para instalar sin
  conexión con `--desde CARPETA`, y `--deshacer` vuelve al escritorio.
- **Cambiar de modo**: en la TUI, Ctrl+R reinicia con escritorio; en la app de Linux, el botón de
  terminal reinicia en modo TUI.

## 9. Pantalla táctil

### Aspecto y ahorro de batería (v4.4.0-d)

Efesto arranca en **modo de ahorro**: fondo negro puro y el bronce de Efesto solo como acento. En
pantallas OLED y AMOLED (casi todos los móviles actuales) los píxeles negros van apagados, así que la
pantalla gasta menos batería mientras la IA trabaja. **Ajustes → Aspecto**: *Ahorro* (de serie),
*Claro* o *Sistema* (sigue el modo claro u oscuro del equipo).

### Interfaz táctil

Efesto tiene una **interfaz táctil**: botones y zonas de toque más grandes (al menos 52 dp),
deslizadores y barras de desplazamiento gruesos, menús en hojas inferiores al alcance del pulgar y
gestos. **Ajustes → Interfaz táctil**: *Automática* (de serie), *Táctil* o *Ratón*. En automático
se activa en el móvil y la tableta, en portátiles y pantallas táctiles de Windows, en Linux con
pantalla táctil (también la oficial de la Raspberry Pi) y en cuanto tocas la pantalla con el dedo.

| Gesto | Qué hace |
|---|---|
| Deslizar a izquierda o derecha | Cambiar de pestaña en la ficha. En isométrica, planos y render, desliza desde el borde (la franja gris). |
| Pellizcar | Acercar y alejar la isométrica, los planos y el render. |
| Arrastrar | Moverse por un plano o una vista ampliada; en el render, girar la cámara. |
| Girar con dos dedos | Girar la isométrica. |
| Doble toque | Ampliar en ese punto; otro doble toque encaja la vista. En el render, cámara inicial. |
| Deslizar sobre un plano sin ampliar | Hoja siguiente o anterior (también con las flechas de abajo). |
| Pulsación larga | Menú de acciones: pieza del despiece (ver en la isométrica, copiar la línea), proyecto, vista de dibujo, ejemplo o búsqueda reciente (calcular, editar antes, copiar). |
| Deslizar un proyecto | A la izquierda, borrar (con *Deshacer* unos segundos); a la derecha, duplicar. En *Recientes*, quitar la búsqueda. |
| Tirar hacia abajo | Recargar la lista de proyectos. |

En la pantalla de inicio, con la interfaz táctil, la barra superior deja *Proyectos*, *Ajustes* y
**Más** (el resto de secciones y la ayuda de gestos). En la ficha, el botón de la mano abre la ayuda.

## 10. Privacidad

Las facturas, planos y fotos se leen en tu equipo. Solo salen a internet: la posición o el nombre
de la población para el mapa (OpenStreetMap / Nominatim), la búsqueda de distribuidores (las
coordenadas, el radio y los códigos de actividad a Overpass, Wikidata y, según el país, SIRENE o
Brønnøysund/Kartverket), el código del país a Eurostat y la página de tarifas que pidas leer. Si activas el **endpoint de IA** en Ajustes, lo que usen los pasos marcados (el texto de la
petición y, en planos, croquis y facturas, la imagen) se envía a ese endpoint (y de ahí a los
proveedores que tenga configurados). Desmarca los pasos que quieras mantener en el equipo.

## 11. Terminal y servidor (Linux y Windows)

`herrero-tui` es Efesto en la terminal, en Linux y en Windows (10/11 y Windows Server 2019, 2022 y
2025). Hace casi todo lo de la app: la tabla está en `docs/paridad-gui-tui.md`.

- **Interactiva**: `herrero-tui`. Teclas en la ayuda (F1).
- **Órdenes**: `herrero-tui --calcular "nave de 20 x 10 m en León" --dato height=6,5 --guardar "Nave León" --exportar C:\Herrero`;
  `--proyectos`, `--abrir ID`, `--catalogo "HEA 200"`, `--endpoint integrado`. Todas: `--ayuda`.
- **Servidor** para usarlo desde otros equipos (navegador o API):
  `herrero-tui --servidor --escuchar 0.0.0.0 --puerto 8080 --clave CLAVE` y abrir
  `http://NOMBRE-DEL-EQUIPO:8080/`.
- **Windows Server**: descomprime `Efesto-windows-servidor.zip` y, en PowerShell como administrador,
  `powershell -ExecutionPolicy Bypass -File .\instalar-herrero-windows.ps1 -Servicio -Escuchar 0.0.0.0 -Clave CLAVE -Cortafuegos -Modelos`.
  Queda el servicio «Efesto» (arranca solo y se reinicia si falla), `herrero-tui` en el PATH y los
  datos en `C:\ProgramData\Herrero`. `-Desinstalar` lo quita y conserva los datos.
- **Linux sin escritorio**: `herrero-servidor.service` (systemd), con las instrucciones dentro.

## 12. Avatares animados (Infinito Avatares, v4.4.0-b)

La IA de Efesto tiene un **avatar animado** que enseña lo que está haciendo, con los mismos estados que
**Infinito Avatares** (el editor de avatares de Infinito):

| Estado | Cuándo se ve en Efesto |
| --- | --- |
| Despertando | Al abrir la app, una vez |
| En reposo | Sin hacer nada |
| Conectando | Mientras arranca FreeLLMAPI |
| Pensando | Mientras lee y razona tu petición (IA local o endpoint) |
| Creando algo | Foto IA, importar un plano, croquis o factura |
| ¡Hecho! | Al terminar, una vez |

Se ve a la izquierda del título en la pantalla de inicio (púlsalo para abrir sus ajustes) y en «Lo que
he entendido» mientras la IA lee tu petición.

**Ajustes → Avatares animados**:

- **Importar paquete**: el `.zip` que exporta Infinito Avatares, o los archivos sueltos (la imagen y los
  clips). Reconoce los nombres de los paquetes de la comunidad (`idle.mp4`, `making-something.mp4`,
  `milestone.mp4`, `idle-and-connecting.mp4`, `…_dark.mp4`). Un ZIP con varias carpetas da un avatar
  por carpeta.
- **Crear desde una imagen**: elige una foto o un dibujo; se recorta en cuadrado y se anima con un
  movimiento para cada estado (respirar, mecerse con un bocadillo, chispas, confeti…), sin IA ni
  internet. Para poses distintas hechas con IA o clips propios, usa **Infinito Avatares** y
  luego importa su `.zip`.
- Toca un avatar para que lo use la IA. En su menú: **Estados y clips** (ver cada estado, poner un clip
  `.gif`, `.webp`, `.mp4` o `.webm`, o quitarlo), **Exportar** (`.zip` que Infinito importa),
  **Renombrar** y **Borrar**.
- En el PC, si tienes Infinito instalado, salen también **sus avatares** (sin copiarlos) y la opción
  **«El mismo que Infinito»**, que sigue al avatar de la IA que elijas allí. «Copiar a Efesto» hace una
  copia para cambiarla aquí.
- **Mostrar el avatar de la IA**: apágalo si no lo quieres ver.

Los GIF y WebP animados se ven tal cual. Los vídeos MP4/WebM se guardan y se exportan, pero la app
enseña la imagen fija con el movimiento del estado (no lleva reproductor de vídeo). Si un estado no
tiene clip usa el de respaldo, como Muse: conectando → en reposo, esperando → pensando, creando algo →
pensando.

En la terminal: la cabecera de `herrero-tui` lleva una carita según el estado; `herrero-tui --avatares`
lista los avatares (con sus estados propios) y `herrero-tui --importar-avatar avatar.zip` importa uno.

### Escenas, estados de ánimo y cara viva (v4.4.0-c, Infinito Avatares 1.13.0.b)

- **Estados propios**: los avatares de Infinito Avatares pueden traer escenas, situaciones, estados de
  ánimo y sentimientos propios (por ejemplo «De fiesta» o «Cansado»), cada uno con sus **palabras
  clave**. Si tu petición nombra alguna («barandilla para la **fiesta** del pueblo»), al terminar el
  avatar enseña ese estado en lugar de «¡hecho!». En **Estados y clips → Escenas y estados de ánimo
  propios** se ven (tócalos para verlos), y en los avatares de Efesto puedes **crear** uno (tipo,
  nombre, descripción, acción, movimiento o «Automático», palabras clave), cambiarlo, ponerle un clip o
  borrarlo. La pose dibujada por IA se hace en Infinito Avatares.
- **Ojos y boca**: si el paquete los trae (Infinito los detecta solo), el avatar **parpadea y mueve los
  labios**: habla mientras piensa, sonríe al terminar y abre los ojos al despertar. En **Estados y
  clips → Ojos y boca** puedes marcarlos a mano: toca el ojo izquierdo, el derecho y la boca.
- **La IA habla**: al terminar de entender tu petición dice en voz alta lo que va a dibujar y, si tiene
  los ojos y la boca marcados, mueve los labios al ritmo de la voz. La voz es la del endpoint de IA
  (Ajustes → IA: FreeLLMAPI integrado o el tuyo); si no la da, en Windows usa la del sistema y en
  Linux la de `espeak-ng` (instálalo con `sudo apt install espeak-ng`). En el móvil hace falta el
  endpoint. Botón **Escuchar** (altavoz) en «Lo que voy a dibujar» para oírlo otra vez o callarlo. En
  **Ajustes → Avatares animados**: «La IA habla» (activada de serie), la voz (alloy, nova, onyx… o la
  del proveedor) y **Probar la voz**.
