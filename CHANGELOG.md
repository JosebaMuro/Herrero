# Historial de versiones

## 4.4.0-e (2026-12-18)

Corrección de la 4.4.0: **la app pasa a llamarse Efesto** (antes Herrero).

- Nombre nuevo en todo lo que se ve: icono y menú de Android, iPhone, Windows y Linux, título de la
  ventana, «Acerca de», instalador de Windows, servicio de Windows Server, página y API del modo
  servidor, TUI de terminal, PDF, DXF y modelos 3D exportados, avisos y documentación.
- Los ficheros de la release se llaman ahora `Efesto-…` (`Efesto-android.apk`, `Efesto-windows-setup.exe`,
  `Efesto-linux-x64.tar.gz`, `Efesto-ios.ipa`…).
- **Se actualiza encima de la versión anterior sin perder nada**: se mantienen el identificador de la app
  en Android e iOS, el del instalador de Windows, las carpetas de datos (proyectos, precios, modelos,
  ajustes) y las órdenes `herrero` y `herrero-tui`. El `.deb` añade además `efesto` y `efesto-tui`.
  Las exportaciones van a *Documentos/Efesto*, salvo que ya exista *Documentos/Herrero* y no la nueva.
  En Windows Server, el instalador quita el servicio «Herrero» antiguo y crea el servicio «Efesto».

## 4.4.0-d (2026-12-17)

Corrección de la 4.4.0: **icono y aspecto inspirados en Hefesto**, dios griego del fuego y la forja.

- **Icono nuevo**: la fragua de Hefesto (yunque de bronce, martillo, fuego y greca griega) en Android
  (clásico, redondo y adaptable, con capa monocroma para los iconos temáticos), iOS, Windows y Linux.
  Sustituye al icono por defecto de Flutter. Se regenera con `node scripts/iconos_hefesto.js` desde
  `assets/branding/hefesto.svg`.
- **Tema sobrio de ahorro**: de serie, modo oscuro con fondo **negro puro** (en pantallas OLED y AMOLED
  esos píxeles van apagados y la pantalla gasta menos batería, para compensar el consumo de la IA),
  textos en gris cálido y el bronce solo de acento; botones rellenos en tono oscuro, sin manchas de color.
  **Ajustes → Aspecto**: *Ahorro* (de serie), *Claro* o *Sistema*.
- La página del modo servidor usa la misma paleta, y «Acerca de» enseña el icono.

## 4.4.0-c (2026-12-16)

Corrección de la 4.4.0: **avatares al día con Infinito Avatares 1.13.0.b** (antes 1.9.0.a).

- **Escenas y estados de ánimo propios** (Infinito Avatares 1.10.0.a): Herrero lee los `custom_states`
  de los paquetes (nombre, tipo, descripción, acción, movimiento, palabras clave, clip
  `animations/x-<id>` y pose `poses/<id>.png`), los importa, copia y exporta sin perder nada. Cuando tu
  petición nombra sus palabras clave («pérgola para el **cumpleaños**…»), al terminar el avatar enseña
  ese estado en lugar de «¡hecho!». Se animan con los 12 movimientos de Infinito (alegría, tristeza,
  enfado, sorpresa, calma, amor, miedo, orgullo, cansancio, fiesta, pensativo, escena) y sus adornos,
  también sin clip, sobre la pose de la IA si la trae.
- En **Estados y clips** se pueden **crear, cambiar y borrar** estados propios sin IA (el movimiento se
  elige solo por la descripción, como en Infinito) y ponerles un clip; la pose con IA se sigue haciendo
  en Infinito Avatares.
- **Parpadeo y labios** (Infinito Avatares 1.12.0.a): con los ojos y la boca del paquete (`face`), el
  avatar parpadea y mueve los labios en directo sobre la imagen fija, con la misma deformación que
  Infinito (párpado que baja con su piel, boca que se abre con hueco y dientes): habla al pensar y al
  crear, sonríe al terminar, abre los ojos al despertar. Se pueden **marcar a mano** con tres toques.
- El manifiesto conserva los campos que Herrero no usa (`rev`, los de versiones futuras) al guardar y
  exportar. Comprobado en los dos sentidos con Infinito Avatares 1.13.0.b.
- TUI: `--avatares` enseña los estados propios y si el avatar parpadea y habla.
- **La IA habla** (voz de Infinito Avatares 1.12.0.a): al terminar de entender tu petición dice en voz
  alta lo que va a dibujar, con la voz del endpoint de IA (FreeLLMAPI, `/v1/audio/speech`) o, si no la
  da, la del sistema en el PC (Windows; en Linux con espeak-ng). Con los ojos y la boca marcados, el
  avatar mueve los labios al ritmo del audio. Botón **Escuchar** en «Lo que voy a dibujar»; en
  Ajustes → Avatares animados: activar o quitar la voz, elegir voz (alloy, nova, onyx…) y **Probar la
  voz**. La app lleva ahora un reproductor de audio (audioplayers; en Linux usa GStreamer).

## 4.4.0-b (2026-12-14)

Corrección de la 4.4.0:

- **Avatares animados de Infinito Avatares**: la IA de Herrero tiene un avatar que cambia con lo que
  hace, con los estados de Infinito (formato Muse): **despertando** al abrir, **pensando** mientras lee
  tu petición, **creando algo** con la foto IA, al leer un plano, un croquis o una factura,
  **conectando** al arrancar FreeLLMAPI y **¡hecho!** al terminar. Se ve en la barra de inicio y en
  «Lo que he entendido» mientras razona.
- **Ajustes → Avatares animados**: importar paquetes de Infinito Avatares (el `.zip` que exporta, o los
  de la comunidad con `idle.mp4`, `working.gif`, `idle-and-connecting.mp4`, `…_dark.mp4`; un ZIP con
  varias carpetas da un avatar por carpeta), **crear uno desde una foto** (se recorta en cuadrado y se
  anima con los mismos movimientos que Infinito, sin IA ni internet), elegir el de la IA, ver cada
  estado, poner o quitar clips, renombrar, borrar y **exportar** en el formato de Infinito.
- En el PC, Herrero ve los **avatares de Infinito** del mismo equipo sin copiarlos, y puede seguir al
  que tenga elegido Infinito («El mismo que Infinito»).
- Los GIF y WebP animados se ven tal cual; los vídeos (MP4, WebM) se guardan para exportarlos y en la
  app se anima la imagen fija con el movimiento del estado.
- TUI: carita del avatar en la cabecera según el estado; `--avatares` (lista) e
  `--importar-avatar FICHERO…`.

## 4.4.0-a (2026-12-10)

Versión nueva:

- **Cómo he leído tu texto**: la comprensión sigue un flujo de 7 pasos (piezas y relaciones, tipología,
  datos, dudas, oficio, preguntas y comprobación contra tu texto) y lo enseña plegado en la ficha y en la
  TUI. Detecta **contradicciones** («6 m … mejor dicho 8 m»), **autocorrecciones** y **unidades dudosas**
  (cm, mm o sin unidad), avisa de las **cifras que no ha usado** y pregunta primero por lo que choca.
- **Modelos grandes por el endpoint** (Fable, Opus, GPT‑4/5, Gemini, Llama 70B…): en Ajustes, «Cómo leer
  la petición» (automático, compacto o grande). Con modelo grande la IA recibe el flujo paso a paso,
  ejemplos resueltos y la lectura previa de la app; puede devolver dudas y el origen de cada dato, y
  solo se acepta lo que respalda tu texto. Se quita `temperature` en los modelos que la rechazan.
- **Leer libro**: dale un documento (txt, md, pdf, doc, docx, xls, xlsx, ods, odt, pptx, epub, rtf,
  html, fb2, json, zip…) y lo lee, lo limpia, se queda con lo que es del oficio y aprende **términos**,
  **reglas con cifras** (huella, carga, pendiente, alturas…) y **descripciones** de estructuras. Lo
  usa para entender tus peticiones (también una palabra nueva como tipología) y se lo pasa a la IA
  como contexto, sin inventar medidas. Menú del libro en la barra → «Conocimientos».
- **Autoaprendizaje**: cada ficha que confirmas se guarda como ejemplo (se puede apagar).
- **Copias de seguridad de lo aprendido**: automáticas (cada hora como mucho, se guardan las 10
  últimas), exportar a un fichero y restaurar (sumar o reemplazar). Si el fichero se estropea, carga la
  última copia. En la TUI: `--leer-libro`, `--copia-conocimientos` y `--restaurar-conocimientos`.
- **Dossier en PDF apaisado**: todas las hojas del PDF del proyecto y de los apartados salen en
  horizontal, igual que los planos. Si el PDF lleva planos, todo va en **A3 apaisado** (un solo
  tamaño y una sola orientación al encuadernar); los apartados sin planos (resumen, cálculo,
  presupuesto) van en **A4 apaisado**. Margen de **encuadernación de 20 mm a la izquierda** en todas
  las hojas, el mismo que deja el recuadro de los planos, y 10 mm en los demás bordes. El resumen pone
  la imagen y las cifras lado a lado, y montaje la isométrica junto a la vista final. Al imprimir, el
  diálogo propone ya el papel y la orientación correctos.
- Banco de comprensión: 228 descripciones y 865 datos, 100 %.

## 4.3.0-s (2026-12-10)

Corrección de la 4.3.0:

- **Herrero en la terminal para Windows** (Windows 10/11 y **Windows Server 2019, 2022 y 2025**,
  también Server Core): `herrero-tui.exe` con la consola en modo VT (flechas, colores y UTF-8 en
  Windows Terminal, PowerShell y cmd). Va dentro del portable y del instalador, y aparte en
  `Herrero-windows-servidor.zip` con **`instalar-herrero-windows.ps1`**.
- **Modo servidor** (`herrero-tui --servidor`): una página web y una API JSON para usar Herrero desde
  otros equipos de la red, con clave opcional. En Windows se instala como **servicio** («Herrero»,
  arranque automático y reinicio si falla) y en Linux con `herrero-servidor.service` (systemd).
- **La TUI hace casi todo lo de la app** (tabla en `docs/paridad-gui-tui.md`), en Linux y Windows:
  - Corregir la ficha (medidas, acero, acabado, cubierta, forma, ubicación, terreno, uso, tipología).
  - Pestañas nuevas: **Soldadura**, **Corte** (optimizador de barras) y **Presupuesto** (con la base de
    precios y las tarifas de la app; sin precio, «sin precio»).
  - **Proyectos** (Ctrl+P, «w» para guardar): los mismos que la app. **Catálogo** de perfiles (Ctrl+T).
  - **Exportar todo** («e» o `--exportar`): proyecto completo y apartados en PDF, planos CAD A3 y para
    plotter, DXF 2D, modelo 3D en DXF y SketchUp (.dae), render 3D en PNG, isométrica con marcas en
    SVG, despiece y presupuesto en CSV, plan de corte y memoria.
  - **Endpoint de IA** (FreeLLMAPI integrado, Infinito u otro compatible con OpenAI): el de Ajustes de
    la app o `--endpoint`; si falla, la IA local.
  - Órdenes nuevas: `--dato`, `--tipo`, `--guardar`, `--proyectos`, `--abrir`, `--catalogo`,
    `--endpoint`, `--servidor`.
- No caben en una terminal (siguen en la app): editor gráfico, foto IA, croquis y voz, importar planos
  por imagen, mapa de distribuidores y lector de facturas.

## 4.3.0-r (2026-12-10)

Corrección de la 4.3.0:

- **Naves de mucha luz**: cuando el IPE 750 no llega, el dintel pasa a las H de gran canto (HEA y HEB
  hasta el 1000) en vez de quedarse en un perfil que no cumple; los pilares H siguen por la serie HEM.
- **Carteles y vallas publicitarias**: «de 8x3 a 6 m» se entiende como un panel de 8 x 3 m a 6 m de
  altura (antes la altura se perdía).
- **Placas base con mucho momento** (carteles, mástiles, torres): si cuatro pernos M24 no bastan, la
  app pone 6, 8 o 12 pernos, métricas M27 a M36 y una placa más ancha, y lo lleva al despiece y a la
  tornillería. La placa también crece hasta que la presión sobre el hormigón es admisible.

## 4.3.0-q (2026-12-10)

Corrección de la 4.3.0:

- **Foto IA de alta resolución** (solo PC): el modelo **SANA-Sprint** 0.6B (transformador de difusión
  DiT, Apache-2.0, unos 2,9 GB) genera la foto a **768 o 1024 px** en lugar de 512 px, con más detalle
  en el acero, las juntas y el entorno. Se descarga desde *Modelos de IA local* (release de modelos
  `models-sana-v1`).
- La app lo **recomienda según el hardware**: SANA si el PC tiene 16 GB de RAM (o 12 GB con tarjeta
  gráfica dedicada) y 4 GB libres; si no, sigue recomendando SD-Turbo *Ligero* o *Equilibrado*. La
  resolución se elige en *Ajustes de la foto IA*; la estructura sigue siendo la del render.

## 4.3.0-p (2026-12-10)

Corrección de la 4.3.0:

- **Editor gráfico en 3D**: los nudos tienen ancho, altura y fondo. Vistas de **alzado, planta,
  lateral y 3D** (teclas 1-4); en la vista 3D se gira con la herramienta *Girar la vista 3D*, con el
  botón central del ratón o con un dedo en vacío, y se amplía y desplaza como antes. Se dibuja sobre
  un **plano de trabajo** (fondo, altura o ancho fijo, con ◀ ▶ para saltar de plano o escribiendo su
  valor); en alzado, planta y lateral lo que queda fuera del plano se ve atenuado y no se toca. En 3D
  se puede unir cualquier nudo con otro (correas, atados, cruces). **Pasar a 3D** convierte un
  pórtico repetido en la estructura completa con correas, vigas de atado y cruces editables, y hay
  plantilla de **nave completa en 3D**. Los dibujos planos de antes se abren y calculan igual.
- **Cálculo en el espacio**: con nudos a distinto fondo, análisis matricial de barras espaciales
  (6 grados de libertad por nudo, Cholesky en banda) con viento en las dos direcciones, cargas de
  cubierta y forjado repartidas por ancho de carga en una dirección (correas o viguetas si las hay),
  flexión esviada en las comprobaciones y aviso de mecanismo.
- **Copiar, pegar y duplicar** en el editor (alzado, planta, lateral y 3D): elegir varios con
  Mayús/Ctrl + clic, rectángulo con el ratón o el botón *Elegir varios*; **Copiar** (Ctrl+C),
  **Cortar** (Ctrl+X), **Pegar** (Ctrl+V: la copia sigue al ratón o al dedo y se coloca al tocar,
  unida a los nudos y barras que toque) y **Duplicar** (Ctrl+D) con desplazamiento en ancho, altura
  y fondo, número de copias y opción de unir cada copia con la anterior (correas y vigas de atado).
  Ctrl+A elige todo; borrar, cambiar la función de varias barras a la vez y deshacer funcionan con
  la selección. Los atajos no actúan mientras se escribe en un campo.

## 4.3.0-o (2026-12-10)

Corrección de la 4.3.0:

- **Prontuario ampliado: de 19 a 37 series y de unos 500 a casi 1.900 perfiles**, todos con peso,
  área, inercias y módulo plástico calculados con la geometría nominal:
  - Vigas: IPE hasta el 750, IPE A (aligerada) e IPE O (reforzada), HEAA, HD de pilar y, como
    equivalencias, las británicas UB y UC y las americanas W (IPR) y S (IPS).
  - U: UPN 30 a 400, UPE, UAP francesa y U de chapa plegada.
  - Angulares de alas iguales (15 a 250) y desiguales completos, y angular de chapa plegada.
  - Tubo cuadrado (hasta 400x400x20), rectangular (hasta 500x300x20) y redondo (hasta Ø 610) con todos
    los espesores; tubo de cerrajería y mueble (1 a 1,5 mm) y tubería de pulgadas (3/8" a 6").
  - Redondos Ø 5 a 120, cuadradillos 5 a 100 y llantas de 10x2 a 400x50.
  - Correas C, Z, sigma y omegas; tubo de inoxidable y perfiles de aluminio con su peso propio;
    carriles de grúa (A45 a A120) y de vía; celosías ligeras de angulares y redondo; tramex (peso y
    luz máxima) y chapa lagrimada.
- **Se piden por su nombre**: «pilares UC 203x203x46», «vigas IPE A 200», «correas sigma 200»,
  «pasamanos de tubo de 1 1/2 pulgadas», «zancas UAP 200», «U plegada 100x50x3»… y por los nombres de
  América: IPR, PTR, montén, polín, caño, platina, planchuela, fierro, riel.
- **Catálogo → Perfiles**: filtros por grupo (vigas, U, angulares, tubos, macizos, chapa plegada,
  británicas y americanas, inox y aluminio, carriles y celosías) y búsqueda por designación o medidas
  («80x40», «ub 305x165») con las coincidencias a la vista.
- **Cálculo**: si ningún perfil de la serie de siempre cumple, la app sigue con los tamaños mayores
  del prontuario (una nave de 30 m de luz ya sale con IPE 750 en vez de quedarse en un IPE 600 que no
  cumple). Los angulares se calculan con su eje de menor inercia, que es el que manda en el pandeo.
  Sin espesor indicado no se elige tubo de cerrajería.
- **Correcciones**: «tubo redondo 48x3» se leía como redondo macizo; en una pasarela, «25 m de luz»
  se tomaba como ancho; el peldaño de tramex de las escaleras anchas o de uso público se quedaba corto
  (ahora hay pletina 40x4 y 50x5); el buscador de perfil del editor gráfico pone primero los que
  empiezan por lo escrito.
- Banco de comprensión: 211 descripciones y 783 datos, 100 %.

## 4.3.0-n (2026-12-10)

Corrección de la 4.3.0:

- **Prontuario de perfiles** (*Catálogo → Perfiles*): 19 series (IPE, IPN, HEA, HEB, HEM, UPN, UPE,
  angulares, T, tubos, redondo, cuadradillo, llanta, correas C y Z, omegas) con más de 500 perfiles
  que se pueden pedir por su nombre, y 33 aceros, inoxidables y aluminios.
- Diccionario de castellano ampliado y embedding del oficio: la app reconoce la estructura aunque no
  se nombre («algo para que no se mojen las motos»).

## 4.3.0-m (2026-12-08)

Corrección de la 4.3.0:

- **Editor gráfico de la estructura** («Dibujar la estructura» en el inicio y el botón del compás en
  la ficha): se dibuja el pórtico, o el alzado de una barandilla, valla o cancela, con barras y nudos
  en metros reales, con ratón (arrastrar, rueda para ampliar, botón derecho para desplazar) o con el
  dedo (un dedo dibuja o mueve, dos desplazan y amplían). Rejilla de 1 cm a 1 m, ajuste a nudos y en
  horizontal/vertical, cotas de cada barra y generales, apoyos empotrados o articulados, barras
  articuladas, deshacer/rehacer y plantillas (nave a dos aguas, marquesina, entreplanta, cercha,
  barandilla). Cada barra lleva su función (pilar, viga, dintel, cordón, diagonal, pasamanos…) y
  un perfil automático o fijado a mano; la longitud y la posición de los nudos se escriben con
  precisión. El dibujo se repite en N pórticos cada S metros, con correas, vigas de atado y cruces.
- **Cálculo de lo dibujado**: análisis matricial elástico del plano (nudos rígidos o articulados) con
  tres combinaciones ELU y una ELS; la app elige el perfil más ligero de cada grupo de barras que
  cumple pandeo, flexocompresión, cortante, esbeltez y flecha, y avisa si el dibujo es un mecanismo o
  si un perfil fijado no cumple. Con eso salen como siempre el despiece, el plan de corte, las
  soldaduras, las placas y anclajes, los planos, el montaje, el presupuesto, el render y la foto IA.
- **De la ficha al dibujo**: cualquier estructura calculada por descripción se abre en el editor (su
  primer pórtico o su alzado) para retocarla a mano. El dibujo se guarda con el proyecto.

## 4.3.0-l (2026-12-08)

Corrección de la 4.3.0:

- **Foto IA fotorrealista y siempre fiel al render**: la IA ya no redibuja la estructura. Genera el
  entorno a partir del render sin la estructura (suelo de hormigón con textura, césped, cielo), le
  devuelve las sombras exactas del render, pega encima la estructura del render píxel a píxel y una
  pasada suave unifica la luz. Una guarda deja de esa pasada solo la luz y el color; los bordes,
  piezas, medidas y posición son los del render.
- **Comprobación al terminar**: la foto dice si la estructura casa con el render; si una pasada la
  alterara, se queda la versión sin ella, y si el fondo moviera el suelo bajo la estructura, se
  rehace más suave.
- *Fidelidad al render* pasa a ser **Realismo del entorno** (Discreto, Equilibrado, Máximo): la
  estructura ya no cambia en ningún nivel.
- **Endpoint de IA**: la foto se pide como edición del fondo (`/images/edits` con la máscara de la
  estructura) y pasa por la misma guarda; si el servicio no edita imágenes o cambia el encuadre, se
  usa el modelo local.

## 4.3.0-k (2026-12-07)

Corrección de la 4.3.0:

- **Distribuidores en todas las bases B2B abiertas del país**: además de OpenStreetMap (ODbL), la
  búsqueda consulta a la vez Wikidata (CC0, toda Europa), SIRENE en Francia (Licence Ouverte 2.0) y
  el Enhetsregisteret de Brønnøysund con Kartverket en Noruega (NLOD 2.0). Todas gratuitas y sin
  clave. El país sale de la ubicación (GPS o población escrita) y, sin ella, del idioma del sistema.
  Los resultados se juntan sin repetir, cada uno dice su fuente y la atribución se muestra abajo.
- **Evolución del precio del material**: índice mensual de precios industriales de Eurostat
  (CC BY 4.0) del acero y de los productos metálicos del país, con la variación a 3 y 12 meses.

## 4.3.0-j (2026-12-07)

Corrección de la 4.3.0:

- **Endpoint de IA**: si el servidor manda la respuesta en *streaming* (`data:`) aunque la cabecera
  diga otra cosa, ahora se lee bien; y si no devuelve JSON, el aviso muestra lo que contestó.
- **Banco de comprensión con endpoint** en el CI: solo se pasa si están los secretos
  `HERRERO_ENDPOINT`, `HERRERO_ENDPOINT_KEY` y `HERRERO_ENDPOINT_MODEL` (GitHub Models con el token
  del workflow contesta «OK» en texto plano y no sirve). Con jina-es sigue en 609/609.

## 4.3.0-i (2026-12-06)

Mejoras de la comprensión de las descripciones y acabado/color del render (corrección de la 4.3.0):

- **Resumen editable antes de dibujar**: «Lo que voy a dibujar» en una frase (*Escalera en L, sube 3,50 m, 1 m de ancho, con barandilla a ambos lados*).
  Cada dato se corrige tocándolo y la corrección se guarda
  al momento como ejemplo.
- **Descripciones compuestas**: la app separa las piezas (escalera, barandilla, meseta, altillo,
  pasarela, cancela, rodapié, aros…) y cómo van: sobre qué (peto, forjado, murete…), a qué lado
  (ambos lados, frente, lado libre, perímetro…) y en qué tramo. Se pasan al razonamiento de la IA y
  las que son otra estructura se pueden calcular aparte («Calcular también la escalera»).
- **Banco de comprensión** de 42 a **155 descripciones reales y variadas** (609 datos: medidas,
  piezas, relaciones y comprobaciones): 100 % por reglas. Nuevo job del CI que lo mide también con
  **jina-es** (100 %; la tipología solo por embeddings acierta 106 de 155) y con un **endpoint**
  (el de los secretos `HERRERO_ENDPOINT`, si están), con la tabla en el resumen del workflow.
- **Correcciones sin límite** (antes 30): se buscan por parecido con cada petición nueva, van al LLM
  las más cercanas y, si una es casi igual y el texto no dice la tipología claro, se toma la que
  elegiste entonces.
- **Norma y geometría antes de aceptar la ficha** (CTE DB-SUA 1, DB-SE-AE, RD 486/1997): alturas de
  barandilla, huecos, ancho y tramos de escalera, escalas de gato, pasarelas, altillos, plazas de
  coche, pendiente de cubierta y medidas que no suman, con arreglos de un toque y pregunta antes de
  calcular si algo no cumple.
- **Voz y croquis**: micrófono para dictar (Android y Windows) y pantalla de croquis a mano; la
  visión IA lee las cotas del dibujo y se añaden a lo dictado.
- **Acabado y color por separado en el render**: en la pestaña Render se elige el acabado o material
  (galvanizado, lacado, galvanizado + lacado, imprimación, oxirón, corten, inox, aluminio anodizado o
  lacado) y, aparte, el color RAL (muestras y carta con buscador). Lo dicho en la descripción
  (*«lacado RAL 9005»*) rellena los dos y la ficha lo muestra con su RAL. El color llega al visor 3D,
  al PDF, al DXF/SketchUp y a la foto IA, que pone losa oscura con colores claros y grava en vez de
  césped con los verdes. Los proyectos guardados con los acabados antiguos se abren igual.
- Lectura: «para subir 3,5 m», «de 20 x 10 a 5 m», «veinte por diez», «la parte alta a 3 y la baja a
  2,5», «barandilla de 1,10 m de alto sobre un peto de 30 cm», «poste de 8 m» y «escalera de 3,6 m en
  L con meseta de 1 x 1».

## 4.3.0-h (2026-12-04)

- Incluye la **interfaz táctil y los gestos** de 4.3.0-g (abajo).
- **Terreno inclinado y detalles de la superficie de instalación**: la app lee la pendiente del terreno
  (en % o grados), el desnivel, un escalón o bancales y el terreno irregular; sobre qué va y cómo se
  ancla (solera, azotea o forjado, canto del forjado, pared o muro por su cara o encima, murete, peto,
  terreno natural con dados, postes hincados o tornillos de cimentación, roca, adoquín, madera,
  cubierta existente) y los obstáculos puntuales (bajante, arqueta, árbol, junta de dilatación…).
- Las estructuras con cubierta o suelo se quedan a nivel y crecen los pilares del lado bajo (con su
  comprobación de pandeo); vallas y barandillas siguen el terreno inclinadas o en paños escalonados;
  anclajes y zapatas según el soporte; aviso si un pilar cae junto a un obstáculo. Los alzados dibujan
  el perfil del terreno y la planta de cimentación la cota de cada zapata. Ficha «Terreno y apoyo».
- **Foto IA: fondo que no engaña al generador** (corrección). El render que sirve de base a la foto
  ya no lleva el fondo del visor (suelo gris con juntas, niebla gris hacia el horizonte), que tenía el
  mismo color que el acero: SD-Turbo convertía el suelo en un muro, el cielo en mar o las juntas en
  otra barandilla. Ahora se pinta un fondo pensado para la IA: cielo del ambiente elegido (azul,
  atardecer, nublado), césped o grava en obra, losa sin juntas en contraste con el acabado (oscura si
  es blanco, aluminio o inox; clara en el resto), sin niebla ni viñeteado y con sombras más suaves.
  El prompt describe ese mismo fondo («standing on a light concrete slab, green lawn behind»).
- **Máscara de la estructura en «Más realista»**: entre los dos pasos de difusión la estructura se
  devuelve hacia el render (60 %) y el fondo se genera libre: ya no aparecen puertas, segundas
  barandillas ni celosías que no existen. «Fiel» y «Equilibrada» (un solo paso) no cambian de tiempo.
- Al cambiar de ambiente se repinta el render base. El endpoint de texto a imagen recibe además el
  encuadre (vista de tres cuartos, estructura entera).

## 4.3.0-g (2026-12-04)

- **Interfaz táctil**: botones y zonas de toque más grandes, deslizadores y barras gruesos y menús en
  hojas inferiores. **Ajustes → Interfaz táctil**: automática (móvil, pantallas táctiles de Windows y
  Linux, la de la Raspberry Pi, o al tocar la pantalla con el dedo), táctil o ratón.
- **Gestos**: deslizar entre pestañas de la ficha (desde el borde en las vistas de dibujo); pellizcar
  y arrastrar en isométrica, planos y render; **doble toque** para ampliar o encajar; **girar con dos
  dedos** la isométrica; deslizar sobre el plano para cambiar de hoja; **pulsación larga** con menú de
  acciones en piezas del despiece, proyectos, vistas, ejemplos y recientes; **deslizar** un proyecto
  para borrarlo (con deshacer) o duplicarlo; tirar hacia abajo para recargar. Ayuda de gestos en la
  ficha, en *Más* y en Ajustes.

## 4.3.0-f (2026-11-29)

- **FreeLLMAPI en todos los pasos de la IA** (corrección): el endpoint de Ajustes (integrado o
  externo) ya no sirve solo para la ficha. También hace la **comprensión** de la petición
  (embeddings), la **foto realista** (generación de imagen), la **lectura de planos** escaneados y
  fotos (textos y cotas), los **croquis** y las **facturas y tarifas** (modelos con visión). Se puede
  usar sin ningún modelo local descargado.
- **Ajustes → Pasos que usan el endpoint**: una casilla por paso (de serie, todos). Si el endpoint
  falla en un paso, sigue su modelo local si está instalado. **Probar conexión** dice si hay embeddings.

## 4.3.0-e (2026-11-29)

- **FreeLLMAPI integrado** ([tashfeenahmed/freellmapi](https://github.com/tashfeenahmed/freellmapi),
  MIT): los paquetes de Windows, Linux x64/ARM64 y Android traen FreeLLMAPI con su Node.js, y Herrero
  lo arranca solo en 127.0.0.1 para razonar la ficha con los planes gratis de muchos proveedores. Sin
  cuenta ni contraseña: la clave unificada se saca sola; botón para abrir su panel y añadir claves.
- **Ajustes → Endpoint de IA**: integrado o externo (FreeLLMAPI de otro equipo, pasarela de Infinito /
  9000 tokens, cualquier servidor OpenAI): URL, clave, modelo (`auto`), detección de Infinito,
  **Probar conexión** y vuelta al modelo local si falla. La IA local sigue igual.

## 4.3.0-d (2026-11-26)

- **Catálogo de materiales** (`engine/material_catalog.dart`): 36 materiales con sinónimos y
  regionalismos (calaminón, calamina, onduline, chapa estriada, policarbonato alveolar, llanta,
  IPN…), usos, medidas, pesos, aspecto de render y frase para la foto IA. Pestaña *Materiales* con
  buscador. Cubiertas nuevas: chapa ondulada, placa asfáltica ondulada, policarbonato compacto.
- **Comprensión**: las secciones de perfil («llanta de 30x5 mm», «tubo 80x80», «170 mm de llanta»)
  ya no se leen como medidas de la estructura; la IA recibe «Materiales citados» y las secciones
  marcadas; «4 m de hueco», «a 2,8 m» (altillos), rejas «ancho x alto», «listones horizontales».
  Banco de 42 descripciones: 92,8 % → 100 % de datos bien.
- **Barandilla sobre el peto** del balcón: montantes de llanta en U invertida, listones horizontales
  y soporte de tiestos, con el peto dibujado en el render.

## 4.3.0 (2026-11-24)

- **Gestor de proyectos**: guardar el proyecto (nombre, cliente, obra, notas), abrirlo, duplicarlo,
  borrarlo, buscarlo y cambiar su estado (borrador, presupuestado, aceptado, en fabricación, en
  montaje, terminado, descartado). Cada proyecto lleva su historial. Se guarda solo la ficha y el
  texto pedido (unos kB) y el diseño se recalcula al abrir; la foto IA se guarda aparte.
- **Presupuesto** (pestaña nueva): materiales según las barras del plan de corte, chapa con un 15 %
  de recortes, tornillería y cerramientos; horas de fabricación, soldadura y montaje con tus
  precios por hora y rendimientos ajustables; galvanizado o pintura; transporte, margen e IVA. Cada
  línea dice de dónde sale su precio (factura, tarifa, web o fijado a mano, con proveedor, fecha y
  distancia) y las que no tienen precio se marcan y no suman. PDF para el cliente o con detalle.
- **Base de precios**: importar facturas y tarifas en PDF o foto (OCR local), con proveedor, CIF,
  dirección, fecha, nº de factura y líneas con material reconocido (IPE, HEB, tubo, chapa,
  tornillería, hilo, galvanizado…) y precio unitario neto con descuento. Solo se aceptan líneas en
  las que cantidad × precio cuadra con el importe; todo se revisa antes de guardar.
- **Ubicación y radio**: GPS (Android, Windows, Linux con GeoClue, iPhone) o población escrita; el
  presupuesto solo usa proveedores dentro del radio y precios de los últimos meses elegidos, con
  mediana, el más barato o el más reciente.
- **Distribuidores cercanos** desde OpenStreetMap, con teléfono, web y correo cuando los hay;
  «Pedir precio» abre un correo o SMS con el pedido de material del proyecto, y se pueden leer los
  precios de la página de tarifas de un distribuidor si la publica.
- **Apartados aislados**: resumen, cálculo, materiales, fabricación, soldadura, montaje, planos y
  presupuesto, cada uno con su cabecera, su destinatario y su numeración; en un PDF o uno por
  apartado.
- **Memoria**: con menos de 6 GB de RAM (o si se elige en Modelos), los modelos de IA se cargan por
  turnos según el paso del flujo (ficha, planos, foto, facturas): al cambiar de paso se cancelan los
  que no tocan y se sueltan las cachés. Caché de imágenes limitada en el móvil y vaciado al avisar
  el sistema de poca memoria. Los PDF por apartado solo generan las imágenes que usan.
- **Linux** (x86-64, Ubuntu 22.04 LTS o posterior): app de escritorio y **TUI de terminal**
  (`herrero-tui`) en `Herrero-linux-x64.tar.gz`, con ONNX Runtime 1.20.
- **TUI de terminal**: petición en lenguaje natural, ficha «Lo que he entendido» con el origen de
  cada dato, resultado por pestañas (resumen, despiece, comprobaciones con barras de η, uniones,
  montaje, normativa) y exportación a CSV, DXF y memoria en Markdown. Pantalla «IA y GPU»
  (Ctrl+G): motor, paquete CUDA, descarga de modelos y prueba de velocidad CPU frente a GPU.
  También sin pantalla: `herrero-tui --calcular "…"`, `--gpu`, `--instalar-cuda`.
- **NVIDIA CUDA en Linux** (p. ej. RTX 4050 Laptop de 6 GB): paquete descargable con ONNX
  Runtime 1.20.1 GPU y las librerías de NVIDIA (cudart, cuBLAS, cuFFT, cuRAND, NVRTC, cuDNN 9),
  que se precargan al arrancar porque LD_LIBRARY_PATH no puede cambiarse con el proceso en marcha.
  Funciona sin escritorio (modo texto).
- **La gráfica NVIDIA se despierta al arrancar** (Linux): si faltan `nvidia_uvm` o
  `/dev/nvidia-uvm` (sin escritorio nadie los crea) se crean con `nvidia-modprobe`, y `cuInit`
  saca la gráfica del reposo antes de la primera petición. Si no se puede, se avisa con los
  comandos exactos para arreglarlo y la IA sigue en CPU.
- CUDA afinado para gráficas de poca memoria: reserva que crece solo lo pedido, cuDNN por
  heurística y sin espacio de trabajo máximo (`HERRERO_CUDA_MEM_MB` limita cada sesión).
- DirectML (Windows) elige la gráfica de **alto rendimiento** en portátiles con dos gráficas
  (antes podía usar la integrada).
- `scripts/instalar-ubuntu.sh`: instala Herrero en Ubuntu LTS con el controlador NVIDIA headless,
  arranque sin X11 e inicio de sesión automático en tty1 que abre la TUI. Con `--preparar` deja en
  una carpeta o USB todo lo necesario (`.deb` del controlador y del firmware, paquete CUDA,
  modelos) para instalar **sin conexión** con `--desde`.
- **Cambiar de modo y reiniciar**: en la TUI, Ctrl+R (o «r» en «IA, GPU y sistema») reinicia con el
  escritorio (X11); en la app de escritorio de Linux, el botón de terminal reinicia en modo TUI.
  El instalador deja `herrero-modo` y una regla de sudo para hacerlo sin contraseña (si falta, la
  app la pide con pkexec y la TUI muestra el comando).
- La release incluye manual de usuario, documentación técnica y código fuente.

## 4.2.0 (2026-11-20)

- **Gestor de modelos de IA** renovado: tarjeta «Instalados» con lo que ocupa cada modelo y el
  total, cuál está en uso, con qué motor se ejecuta, si se importó a mano y las descargas a medias
  (con su tamaño, para reanudarlas o borrarlas). Usar o eliminar cada modelo desde ahí.
- Con varios modelos de visión de croquis instalados (SmolVLM 256M y 500M) se elige cuál usar,
  igual que en la foto IA.
- **Motor de inferencia según el hardware, por tarea**: la app detecta el equipo (gráficas en
  Windows; versión de Android y chip del móvil) y elige para cada tarea CPU, NNAPI, DirectML, CUDA
  u OpenVINO, explicando por qué. Se puede fijar a mano para una tarea concreta (p. ej. solo CPU
  para el razonamiento) sin tocar el resto. Avisa si una NVIDIA o Intel iría más rápido con su
  paquete.
- **Importar un modelo descargado** (icono de carpeta arriba, o «Importar» en cada modelo): elige
  los ficheros bajados por tu cuenta y la app reconoce a qué modelo pertenecen (por nombre o por
  las entradas del modelo), comprueba el formato (rechaza GGUF, safetensors, PyTorch o TFLite con
  una explicación), la versión IR y el opset que admite ONNX Runtime 1.20, que no use pesos en un
  fichero aparte, que el motor de la app lo abre y si es idéntico al oficial (SHA-256). Si es una
  versión distinta pero compatible, pregunta antes de instalarla.

## 4.1.0 (2026-11-19)

- **Optimizador de corte de perfiles** en el pedido de materiales (pestaña «Despiece»): por cada
  perfil dice cuántas barras comerciales pedir («3 × 12 m + 1 × 6 m»), el plan de corte de cada
  barra dibujado a escala, con las barras iguales agrupadas, y los retales que sobran.
- Busca para cada barra la combinación de piezas que más la aprovecha (no solo «la primera que
  quepa») y la compara con el mínimo teórico; si se alcanza, lo indica.
- Ajustes guardados: ancho de corte de la sierra (3 mm por defecto), despunte de cada extremo,
  retal mínimo aprovechable (500 mm), longitud de barra (según perfil, solo 6 m o solo 12 m) y
  mezclar longitudes para no comprar una barra larga para media pieza.
- Las piezas más largas que la barra salen en tramos con aviso de empalme.
- El PDF del proyecto y el CSV del despiece incluyen el pedido y el plan de corte.

## 4.0.1 (2026-11-18)

- **Barandillas como se piden**: «doble pasamanos» (también «dos pasamanos», «pasamanos a dos
  alturas») añade un segundo pasamanos a 0,70 m sobre soportes por la cara interior (CTE DB-SUA 1
  §4.2.4), con sus soldaduras, en barandillas, escaleras y pasarelas.
- **Barandillas de inox o aluminio de tubo redondo**: montantes, pasamanos y larguero de tubo CHS y
  barrotes de redondo macizo, en lugar de tubo cuadrado. También al pedir «tubo redondo» o «tubular».
- **Render**: los tubos y redondos se dibujan redondos (antes eran cajas) y el inox y el aluminio
  reflejan el cielo, así que se ven metálicos aunque estén a la sombra.
- **Foto IA**: encuadre más cerrado y «Equilibrada» parte de un paso menos ruidoso (t = 374 en
  lugar de 499), con el mismo tiempo. Antes las piezas finas se deformaban (una barandilla podía
  salir como un puente). El texto para la IA pone primero la forma y quita lo que no aplica.

## 4.0.0

- **Formación reglada** de calderería, soldadura y estructuras metálicas: nueva pestaña «Formación»
  en «Qué entiende Herrero», con buscador y enlaces a las fuentes oficiales (TodoFP, INCUAL, SEPE,
  BOE, Procomún, RUCT, ESCO, CESOL/IIW, Fundación del Metal):
  - FP: Grado Básico en Fabricación y Montaje, Técnico en Soldadura y Calderería (módulos 0006,
    0007, 0091–0095), Técnico Superior en Construcciones Metálicas, ciclos afines y cursos de
    especialización.
  - Certificados profesionales vigentes de soldadura (FMEC0119_2 MIG/MAG, FMEC0219_2 TIG,
    FMEC0319_2 electrodo, RD 569/2023) con la equivalencia de los derogados FMEC0110 y FMEC0210,
    y los de tubería, producción y diseño de calderería y estructuras (FMEC0108/0109/0208/0209/0309).
  - Cualificaciones del INCUAL (FME035_2, FME350_2, FME351_2, FME354_3, FME355_3, FME357_3,
    FME684_2–686_2), grados A–E de la Ley 3/2022 y acreditación de la experiencia.
  - Homologación del soldador (UNE-EN ISO 9606, 14732, 14731, 9712, ASME IX / AWS D1.1),
    diplomas IIW/EWF y formación de prevención del convenio del metal (TPC/TPM).
  - Los enlaces se abren en el navegador; mantenerlos pulsados los copia. Resúmenes propios,
    sin copiar textos oficiales.
- **Paquete NVIDIA CUDA (Windows)**: fallaba con «Error HTTP 404» porque Microsoft retiró de
  GitHub el zip de ONNX Runtime 1.20.1 para GPU. Ahora se descarga del paquete oficial de Microsoft
  en NuGet (mismas librerías, ≈250 MB). La CI descarga, instala y carga de verdad los paquetes CUDA
  y OpenVINO en Windows.
- **Foto IA**: debajo de la foto se muestra cuánto tarda cada paso (texto, render, cargar el
  generador, generar, revelar) y con qué motor (CPU, NNAPI, DirectML…). En Android, NNAPI no puede
  ejecutar el generador int8 de SD-Turbo: esa parte va en CPU elijas lo que elijas, por eso CPU y
  NPU tardan lo mismo. Con estos tiempos se decidirá si merece la pena un modelo para la NPU.

## 3.5.0

- **Aceleración por GPU y NPU** para toda la IA local (foto realista, croquis, razonamiento, OCR y
  comprensión). Nuevo apartado «Aceleración de la IA» en Modelos IA con Automático, motores manuales
  y «Solo CPU». Si el motor elegido no admite un modelo o falla, ese paso sigue en CPU solo.
- **Windows**:
  - ONNX Runtime 1.20.1 con **DirectML** de serie (DirectX 12): acelera con gráficas NVIDIA, AMD e
    Intel, también las integradas. El instalador añade DirectML.dll (unos 18 MB).
  - **NVIDIA CUDA** como descarga opcional: ONNX Runtime GPU de Microsoft y, si el equipo no tiene
    CUDA 12 / cuDNN 9, las librerías oficiales de NVIDIA. Se guarda en %LOCALAPPDATA%\Herrero\gpu.
  - **Intel OpenVINO** como descarga opcional (paquete oficial de Intel con el runtime de OpenVINO),
    para Iris Xe, Arc y la NPU de Core Ultra. Guarda en caché los modelos compilados.
  - En Automático se usa CUDA u OpenVINO si su paquete está instalado y está esa gráfica; si no,
    DirectML. Cambiar de paquete pide reiniciar la app (un proceso solo puede cargar un ONNX Runtime).
  - Se mantiene la carga del ONNX Runtime por ruta completa (nunca el de System32).
  - **AMD ROCm** y **Vulkan** no existen como motores de ONNX Runtime en Windows: las Radeon van por
    DirectML.
- **Android**: además de NNAPI, motor **XNNPACK** (CPU ARM optimizada). Automático conserva el
  reparto fiable (NNAPI solo en los modelos que lo admiten).
- En PC, Automático pasa a usar la GPU (antes siempre CPU). Los modelos pequeños (comprensión y
  OCR) siguen en CPU en Automático porque arrancan antes y rinden igual.
- Compilación: las descargas de ONNX Runtime se reintentan si Maven Central o NuGet limitan la
  velocidad, y la CI de Windows comprueba que la app trae DirectML y vuelve a CPU sin GPU.

## 3.4.1

- **Windows**: el razonamiento con IA local (Qwen3) fallaba con «Unrecognized attribute: softcap for
  operator GroupQueryAttention». Windows trae su propio ONNX Runtime antiguo en System32 y a veces
  la app acababa usando ese en lugar del 1.20 que va con Herrero. Ahora se carga siempre el de la
  carpeta de la app.

## 3.4.0

- **Normativa de soldadura, herrería y calderería**: nueva pestaña «Normativa» en «Qué entiende
  Herrero» con unas 50 normas resumidas y buscables: CTE DB-SE-A y DB-SUA, Eurocódigo 3, EN 1090,
  procesos ISO 4063, símbolos ISO 2553, posiciones, preparación de bordes, cualificación de soldadores
  y procedimientos, niveles de calidad ISO 5817, ensayos (visual, penetrantes, partículas,
  ultrasonidos, radiografía), aceros y consumibles, galvanizado y pintura (ISO 1461, 12944, 9223),
  puertas EN 13241/12453, accesos ISO 14122 y calderería (equipos a presión, EN 13445, EN 14015,
  silos, bridas, fondos). Son resúmenes propios con la referencia de cada norma.
- **La descripción manda también en la soldadura**: entiende «soldado con TIG / hilo / electrodo /
  hilo tubular», «calidad B», «EXC3», «radiografiado», «ultrasonidos», «penetración completa»,
  «cordones continuos o discontinuos», «soldado en obra», «junto al mar», «piscina», «calderín a 8 bar»…
  - El proceso pedido pasa a la tabla de soldaduras con el consumible y el gas adecuados al material.
  - La clase de ejecución y el nivel de calidad salen en la memoria, el PDF y el cajetín de los planos.
  - Avisos de oficio: aluminio solo MIG/TIG, cordones discontinuos en exterior, ambiente costero
    (galvanizado o dúplex, inox 316), soldadura en obra, equipos a presión fuera de alcance, puertas
    motorizadas, partículas magnéticas en inox, etc.
  - Recomendaciones de taller en la memoria: venteos para galvanizar, decapado del inox…
- Cada proyecto muestra su **normativa aplicable** y el PDF añade la sección «Normativa de referencia».
- **Vocabulario**: unos 60 términos nuevos en «Procesos de soldadura», «Calidad, inspección y
  ensayos», «Herrería y forja» y «Calderería» (virola, tolva, brida, tubuladura, fondo Klöpper,
  mordedura, poro, saneado de raíz, voluta, garra…), y el diccionario corrige sus faltas.

## 3.3.1

- **Windows**: la foto realista, el lector de planos y la comprensión con IA local fallaban con
  «Load model from … failed. File doesn't exist» (la ruta salía en caracteres chinos). ONNX Runtime
  en Windows espera la ruta del modelo en UTF-16 y se le pasaba en UTF-8; ahora se pasa bien.

## 3.3.0

- **Diccionario de castellano**: entiende la petición aunque venga con faltas («escalra», «varandilla»,
  «canzela», «bentana», «yerro»), diminutivos («escalerita», «puertecita»), plurales, verbos y
  regionalismos. Avisa de lo que ha corregido y nunca toca palabras corrientes («plazas», «cuadrilla»,
  «cuatro»).
- **Vocabulario del oficio ampliado**: escaleras (zanca, peldaño, huella, tabica, mamperlán, meseta,
  descansillo), barandillas (pasamanos, balaustres, montantes, rodapié, guardacuerpos), rejas, vallas,
  cancelas, pérgolas, porches, altillos y desvanes, con sinónimos y formas coloquiales.
- Lo que se pide manda sobre el complemento: «escalera con barandilla» es una escalera y «plataforma
  para depósito» una torre.
- **Nuevas formas que la app calcula y dibuja**:
  - Escalera **en L** y **en U** con meseta de giro, de **zanca central** (tubo con ménsulas) y **de
    caracol** (mástil, peldaños en abanico, barandilla helicoidal y comprobaciones del CTE para uso
    restringido).
  - **Escala de gato** con jaula a partir de 3 m (EN ISO 14122-4).
  - Barandillas de **vidrio**, **cables**, **chapa perforada**, **lamas** o barras, con **rodapié** en
    zonas industriales, y aviso cuando el relleno es escalable.
  - **Pasamanos a pared** con soportes y anclajes, y segundo pasamanos para accesibilidad.
  - **Reja de ventana** con bastidor, barrotes a ≤ 10 cm y garras.
  - Perfiles nuevos: tubo redondo (CHS) y pletinas.
- En la ficha «Lo que he entendido» se elige la **forma** de la escalera, el **relleno** de la
  barandilla o el tipo de valla o reja.
- **Autocompletar** al escribir la petición: completa palabras y expresiones con tildes («escalera de
  car…» → «escalera de caracol»), corrige la palabra mal escrita y propone lo que suele seguir según
  la estructura.
- Glosario ampliado con todos estos términos y sus sinónimos.
- El título de la pantalla principal ya no se corta en móviles estrechos.

## 3.2.0

- **iPhone y iPad** (iOS 15 o posterior): nuevo `Herrero-ios.ipa` sin firmar en cada versión. Se
  instala gratis con Sideloadly o AltStore y un Apple ID normal (la firma dura 7 días). Incluye lo
  mismo que Android: cálculo, planos, exportación, importar plano con la cámara e IA local con ONNX
  Runtime 1.20.
- Los modelos IA quedan fuera de la copia de seguridad de iCloud.
- La carpeta Herrero con los ficheros exportados aparece en la app Archivos del iPhone.
- Pasos de instalación en el README, apartado «Instalar en iPhone gratis».

## 3.1.0

- **Comprensión de la petición**: antes de calcular, la app enseña la ficha «Lo que he entendido»
  (tipología, medidas, cubierta o suelo, sobrecarga, acero, acabado, ubicación y uso) con el origen de
  cada dato: de tu texto, deducido por oficio, leído por la IA, valor habitual o cambiado por ti. Toca
  un dato para corregirlo antes de calcular.
- **Razonamiento de oficio**: entiende para qué es la estructura aunque no traiga medidas. «Para 3
  coches» da 7,5 x 5 m y 2,5 m libres; «guardar el tractor», 4,2 m de altura; «cuadra para 10
  caballos», boxes en fila con pasillo; «pasar con carretillas», 2 m de paso y 5 kN/m². Cada número
  explica de dónde sale.
- **Tipología por finalidad**: «algo para subir al altillo» es una escalera, «que no se caigan los
  niños» una barandilla, «colgar un polipasto» un pórtico, «separar mi terreno del vecino» una valla.
- **IA local de comprensión**, descargable desde Modelos IA:
  - *Comprensión* (multilingual-e5-small, 118 MB): reconoce la tipología por el significado de la frase.
  - *Razonamiento* (Qwen3 0.6B, unos 620 MB): lee la petición y rellena la ficha en segundo plano.
    Solo se acepta lo que respalda tu texto; lo que la IA se inventa se descarta y se avisa.
  - Sin los modelos la app funciona igual, con las reglas del oficio.
- Números con letra («unos ocho metros», «cuatro alturas») y «7 metros libres» como altura.

## 3.0.1

- **Android: arreglada la descarga de modelos IA** (OCR, foto IA y visión IA). El APK no pedía el permiso
  de internet y todas las descargas fallaban en el móvil. La compilación comprueba ahora ese permiso.
- Si la conexión se corta o se cuelga (datos móviles), la descarga se reintenta sola y sigue donde se
  quedó. Mensajes de error claros (sin conexión, conexión segura, espacio libre).

## 3.0.0

- **Planos tipo CAD** en A3: cajetín ISO 7200, líneas normalizadas (gruesa, fina, trazos, trazo y punto),
  acotación ISO, alzados, planta, detalles de uniones con símbolos de soldadura ISO 2553 y despiece.
  Se ven en la pestaña Planos y se exportan a PDF vectorial (color o plotter en blanco y negro) y DXF R12.
- **Exportar el modelo 3D** a DXF (capas por función: pilares, vigas, correas, placas, cimentación,
  cubierta…) y a **SketchUp 2017** mediante COLLADA `.dae` (Archivo > Importar).
- **Render 3D refinado**: z-buffer por píxel y mapa de sombras. Solo policarbonato, vidrio y malla son
  translúcidos; se acabaron las transparencias y superposiciones falsas. Un único render de alta
  calidad a la vez para no saturar el móvil.
- **Visión IA local para croquis y planos sin texto**: SmolVLM 256M (móviles) o 500M (PC), descargable
  desde Modelos IA. Describe la tipología, las cotas escritas, los pilares y la cubierta, y lo traduce al
  vocabulario del oficio para completar el prompt.
- **ONNX Runtime 1.20** en Android y Windows (necesario para el VLM). La foto IA y el OCR siguen
  funcionando con el nuevo motor.
- **APK `arm64`** más ligero para móviles de 64 bits, además del APK universal.
- Revisión de código: análisis estático sin avisos, limpieza de código muerto y 101 pruebas.

## 2.0.0

- Catálogo de tipologías con descripción y vocabulario técnico del oficio.
- Catálogo de materiales (S235, S275, S355, corten, inoxidable, aluminio; acabados) y material por partes.
- Cubiertas y cerramientos con su peso propio (panel sándwich, chapa, policarbonato, teja, tramex…).
- Importar plano: PDF vectorial, PDF escaneado o foto, con OCR local y pantalla de revisión del prompt.
- Gestor de modelos IA y foto realista local (SD-Turbo int8 sobre el render 3D).

## 1.0.0

- Primera versión: predimensionado CTE DB-SE-A / EC3 a partir de lenguaje natural, despiece,
  chapas, tornillería y soldaduras, memoria de cálculo, vista isométrica y secuencia de montaje.
