# Herrero · Documentación técnica (v4.3)

## 1. Visión general

App Flutter 3.50 (Dart 3) para Android, iOS, Windows y Linux. Todo el cálculo es local y
determinista (reglas + catálogos de perfiles); la IA local (ONNX Runtime 1.20) solo ayuda a
entender la petición, leer planos/facturas y generar la foto realista.

```
Texto / plano ──► parser + comprensión ──► StructureSpec (ficha)
                                              │
                                    designFromSpec()
                                              ▼
                     Design: barras, chapas, tornillos, soldaduras, comprobaciones,
                             montaje, normativa, despiece, plan de corte
                                              │
       ┌───────────────┬──────────────┬───────┴────────┬───────────────┐
   Pantallas      PDF por apartados   CAD (PDF/DXF)    Presupuesto     3D (DXF/DAE)
```

## 2. Estructura del código

| Carpeta | Contenido |
|---|---|
| `lib/engine/` | Motor: `parser.dart` (texto → ficha), `designer*.dart` (diseño por tipología), `profiles.dart` (catálogos y materiales), `cutting.dart` (optimizador de corte), `normativa.dart`, `bom.dart`, **`pricing.dart`**, **`invoice_parser.dart`**, **`budget.dart`**, **`spec_json.dart`** |
| `lib/cad/` | Láminas CAD (cajetín ISO 7200, cotas, soldadura ISO 2553), PDF vectorial, DXF R12, COLLADA |
| `lib/plans/` | Lector de PDF propio, OCR PP-OCRv4, análisis de planos |
| `lib/ai/` | Modelos locales: e5-small, Qwen3, jina-es, Qwen3-4B-Thinking, SmolVLM, SD-Turbo, SANA-Sprint (DiT); aceleración (DirectML, CUDA, OpenVINO, NNAPI; `ort_core.dart` y `download.dart` en Dart puro, compartidos con la TUI; `comprehension_core.dart`); **`model_gate.dart`** |
| `lib/services/` | Exportación, **`project_store.dart`**, **`price_store.dart`**, **`geo.dart`**, **`sections_pdf.dart`** |
| `lib/screens/` | Pantallas; nuevas: `projects_screen.dart`, `prices_screen.dart`, `invoice_screen.dart`, `budget_tab.dart` |
| `linux/` | Ejecutable GTK (nuevo en 4.3) |
| `bin/herrero_tui.dart`, `lib/tui/` | TUI de terminal y modo servidor (Dart puro, sin Flutter), compilada con `scripts/build_tui.sh` en Linux y Windows. `headless.dart`: presupuesto, corte, proyectos, catálogo, render PNG, PDF, DXF 3D y .dae sin ventana; `server.dart` + `server_page.dart`: web y API; `ai_bridge.dart`: endpoint de IA y modelos locales; `win_console.dart`: consola de Windows en modo VT; `png.dart`: codificador PNG |
| `lib/views/render_scene.dart`, `iso_svg.dart`; `lib/services/sections_pdf_core.dart`; `lib/ai/remote_core.dart` | Escena 3D, isométrica en SVG, PDF por apartados y endpoint de IA sin Flutter (la app los usa a través de `render_view.dart`, `sections_pdf.dart` y `remote_settings.dart`) |
| `installer/windows/` | `instalar-herrero-windows.ps1` (PATH, servicio con WinSW, cortafuegos, modelos) y LEEME; `installer/linux/herrero-servidor.service` (systemd) |
| `lib/ui/touch.dart` | Interfaz táctil (v4.3.0-g): `TouchUi`, tema táctil, `ZoomPanView`, `EdgeSwipe`, menús de pulsación larga |
| `lib/system/boot_mode.dart` | Cambio de arranque escritorio ↔ TUI (`herrero-modo`, pkexec) |
| `scripts/` | `instalar-ubuntu.sh` (instalador de Ubuntu en modo texto con NVIDIA), `build_tui.sh`, `ort_runtime.py` (cambia ORT 1.15 del paquete por 1.20 en cada plataforma), conversión de modelos |

## 3. Gestor de proyectos (`services/project_store.dart`)

- Carpeta `datos/proyectos/` dentro de `getApplicationSupportDirectory()`.
- Un subdirectorio por proyecto: `proyecto.json` (ficha `StructureSpec` serializada con
  `spec_json.dart`, texto pedido, cliente, obra, notas, estado, acabado, historial ≤ 200 apuntes,
  ajustes del presupuesto, total) y `foto.png` opcional.
- `index.json` con el resumen de todos (nombre, cliente, tipo, medidas, kg, total, estado, fechas):
  la lista no abre ningún proyecto. Si falta o está dañado, se reconstruye recorriendo las carpetas.
- Escrituras atómicas (`.tmp` + `rename`).
- El `Design` **no se guarda**: se recalcula con `designFromSpec` al abrir (pocos kB por proyecto y
  siempre con el motor vigente).

## 4. Precios (`engine/pricing.dart`)

### 4.1 Materiales normalizados
`parseMaterial(texto)` → `MaterialRef(familia, medida, aleación)` con clave estable:
`IPE 200`, `HEB 220`, `SHS 80x3`, `RHS 100x50x3`, `CHS 48,3x3`, `L 50x5`, `PLETINA 50x8`,
`REDONDO 16`, `CHAPA 10`, `TORNILLO M16`, `ANCLAJE M20`, `HILO`, `GALVANIZADO`, `SANDWICH`… con
prefijo `INOX`/`ALU` para inoxidable y aluminio. Reconoce las formas habituales de factura
(«VIGA IPE-200», «TUBO EST. 80X80X3», «80.40.2», «CHAPA LAM. 10MM 3000X1500», «DIN 931 M16X40 8.8»).
Cada familia pertenece a una categoría (laminado, tubo, chapa, tornillería, consumibles,
cerramientos, acabados).

### 4.2 Base de precios
`PriceBook` = proveedores (`Supplier`: nombre, CIF, dirección, coordenadas, teléfono, correo, web,
URL de tarifa, origen factura/mapa/manual) + precios (`PriceEntry`: proveedor, clave, unidad
€/kg·m·ud·m²·l, precio neto sin IVA, fecha, origen factura/tarifa/web/manual, documento). Se guarda
en `datos/precios.json`. Al añadir se deduplica (mismo proveedor, material, unidad y día) y se
conservan como mucho 6 precios por proveedor y material.

### 4.3 Búsqueda (`PriceBook.lookup`)
1. Filtra por antigüedad (`maxAgeMonths`) y por radio (haversine desde la ubicación; los
   proveedores sin coordenadas cuentan si `includeUnlocated`).
2. Busca por niveles: **exacto** (misma clave) → **familia** (otra medida, solo €/kg) →
   **categoría** (laminado/tubo/chapa, solo €/kg). El inoxidable y el aluminio nunca toman precios
   de acero al carbono.
3. Convierte €/m ↔ €/kg con el kg/m del perfil (corregido por densidad).
4. Toma el precio más reciente de cada proveedor y elige mediana, el más barato o el más reciente.
5. Devuelve `PriceQuote` con proveedor, distancia, nivel y nº de proveedores, para mostrar el origen.

## 5. Lectura de facturas (`engine/invoice_parser.dart`)

- Texto: PDF con texto → `PdfTextReader`; PDF escaneado o foto → rasterizado + OCR PP-OCRv4
  (`ModelGate.run(ModelTask.plans, …)`); los trozos se unen en líneas con `tokensToText`.
- Cabecera: CIF (`[A-W]\d{7}[0-9A-J]` o NIF), proveedor (primera línea con forma jurídica en el
  tercio superior que no sea del cliente), dirección (calle/polígono/CP), teléfono, correo, fecha
  (preferida la línea con «FECHA»), número de factura; detecta si es tarifa.
- Líneas: se prueban los 3 o 4 últimos números como cantidad, precio, (dto %), importe y solo se
  acepta si `cantidad × precio × (1 − dto) ≈ importe` (±1,5 %). Unidad por la palabra junto a la
  cantidad (KG, M, UD…). Tarifas: «descripción … precio €/unidad». Números en formato español o
  inglés (`parseNumber`).
- La pantalla de revisión permite corregirlo todo antes de guardar; la dirección se geocodifica
  con Nominatim para el filtro por radio.

## 6. Ubicación y distribuidores (`services/geo.dart`)

- Posición: `geolocator` (Android, iOS, Windows) + `geolocator_linux` (GeoClue por D-Bus), precisión
  baja y 20 s de límite; si falla, población escrita → Nominatim.
- Distribuidores: consulta Overpass (`distributorsQuery`) con `shop=trade` (metal, steel,
  building_supplies…), nombres de almacén de hierros/aceros/perfiles/ferralla/galvanizado en
  `shop`, `industrial`, `office=company`, `shop=wholesale`; `around` ≤ 150 km; tres servidores de
  respaldo. Resultado → `Supplier` con origen *mapa*. Atribución ODbL en la pantalla.
- Tarifa web: descarga la URL, quita el HTML (`htmlToText`) y la pasa por el lector de tarifas.
- Datos enviados: solo coordenadas o población, y las URL que el usuario pide leer. User-Agent
  genérico de la app.

## 7. Presupuesto (`engine/budget.dart`)

`buildBudget(design, book, query, rates, project:)` → `Budget` con `BudgetLine`s por apartado:

| Apartado | Cantidad | Precio |
|---|---|---|
| Materiales | kg comprados por perfil (`StockPlan.purchasedKg` × densidad), chapa por espesor +15 %, tornillos por ud, superficies de cubierta/cerramiento/tramex/vidrio +5 % (m²) | `PriceBook.lookup` |
| Fabricación | kg × h/kg | €/h taller |
| Soldadura | m de cordón × h/m; consumible kg | €/h; `HILO`/`ELECTRODO` |
| Acabados | galvanizado kg; pintura m² o litros (m² × manos ÷ rendimiento) | `GALVANIZADO`, `PINTURA` |
| Montaje | kg × h/kg | €/h montaje |

Precio fijado en el proyecto (`ProjectBudgetSettings.manualPrices[clave]`) > precio de la base >
sin precio. Totales: coste directo + extras (transporte, medios) + margen % = base; IVA aparte. Las
líneas sin precio no suman y se listan. `quoteRequestText` genera la petición de precio.
`WorkshopRates` (€/h, rendimientos, margen, IVA) y `GeoSettings` (ubicación, radio, antigüedad,
política) van en `SharedPreferences`.

## 8. Apartados imprimibles (`services/sections_pdf.dart`)

`ProjectSection`: resumen, cálculo, materiales, fabricación, soldadura, montaje, planos, presupuesto.
`buildSectionsPdf(design, secciones, …)` añade cada apartado como un `MultiPage` propio con
cabecera (apartado, proyecto, cliente, obra, «Para: destinatario») y pie con numeración del apartado
(se registra la primera y última página de cada uno durante la maquetación). Las láminas CAD se
reparten por título (`sheetsFor`). El render y la isométrica solo se generan si algún apartado
elegido los usa. `exportSections(separate: true)` genera un PDF por apartado, de uno en uno, para
no tener varios documentos en memoria. `buildPdf` (proyecto completo) usa todos los apartados.

## 9. Memoria y turnos de modelos (`ai/model_gate.dart`)

- Cada trabajo de IA abre su sesión ONNX en un isolate y la libera al terminar; el riesgo está en
  los trabajos que siguen en segundo plano (LLM de la ficha, visión, foto).
- `ModelGate`: `WorkflowStep` (inicio, comprensión, proyecto, planos, foto, facturas, presupuesto)
  con los modelos de cada paso (`stepTasks`). Modo `MemoryMode` automático (< 6 GB de RAM, leída de
  `/proc/meminfo` o del sistema), siempre o nunca, guardado en `ai.memoryMode`.
- En modo ahorro: `enter(paso)` cancela los trabajos de modelos que el paso no usa y llama a las
  funciones de `onDropCaches` (índice de embeddings, caché de imágenes); `hold(tarea, cancel)`
  registra trabajos largos y cancela los de otro modelo (uno cargado cada vez); `run(tarea, f)` pone
  en fila los trabajos cortos (OCR, embeddings).
- `main.dart`: caché de imágenes de 48 MB / 60 imágenes en móvil y 160 MB en escritorio, y vaciado de
  cachés en `didHaveMemoryPressure`.

### 9.1 Comprensión de la petición (`engine/comprehension_aids.dart`, `engine/understanding.dart`)

- Modelos: e5-small + Qwen3 0.6B (release `models-reason-v1`) o, como alternativa en castellano,
  jina-embeddings-v2-base-es + Qwen3-4B-Thinking q4 (release `models-reason-es-v1`, carpeta
  `reason-es`, `scripts/prepare_reason_es.py`). Elección en `ai.active.understand` /
  `ai.active.reason`. El 4B piensa 384 tokens empezando por `llmThinkStart` y luego se fuerza la ficha.
- Dos pasos: `readFacts` lee cifras con su sentido por reglas (luz → ancho, fondo → largo, alero,
  cumbrera, «a N m del suelo», kg/m², pendiente…); entran en la ficha como dato del texto y se pasan
  al LLM («Datos ya leídos por la app»), junto con el glosario de oficio (`glossaryFor`, que reutiliza
  `vocabulary.dart`).
- Ejemplos few-shot: `pickExamples` sobre `llmExamplePool` + correcciones guardadas
  (`ai/learned_examples.dart`, `learned_examples.json`, sin límite práctico desde v4.3.0-i, tope de
  seguridad 20 000). `LearnedExamples.nearest` preselecciona las 12 más parecidas con
  `textSimilarity` (palabras con raíz de 5 letras + trigramas, sin cifras) y después los embeddings
  (`ComprehensionEngine.examplesFor`) eligen entre ellas.
- `learnedMatch` (v4.3.0-i): si una corrección guardada se parece ≥ 0,72 a la petición y el texto no
  nombra la tipología con claridad (peso ≤ 1 o no sale del texto), se toma la tipología y la forma de
  esa corrección (`Understanding.learnedFrom`, fuente «deducido»).
- `coherenceWarnings` y `clarifyingQuestions` dan los avisos y preguntas de la ficha; cada cambio en la
  ficha o en el resumen se guarda al momento (petición, `fichaJson` con `variante`) como ejemplo.
- Precedencia de los datos: usuario > texto > deducción de oficio > IA > valor habitual.
- **Resumen editable** (`engine/summary.dart`, v4.3.0-i): `summarize(u)` da la frase de lo entendido en
  trozos `SummaryPart(text, field, source)`; la pantalla los muestra arriba («Lo que voy a dibujar») y
  al tocar uno abre el editor de ese campo (`_edit` en `understand_screen.dart`).
- **Piezas y relaciones** (`engine/composition.dart`): `decompose(prompt, main:)` saca las piezas
  (`DescPiece`: escalera, barandilla, meseta, altillo, pasarela, cancela, rodapié, aros…, con forma y
  medida) y las relaciones (`Relation`: `sobre` peto/forjado/murete…, `lado` ambos lados/frente/lado
  libre/perímetro…, `tramo` primer/dos tramos/meseta…, `acceso` al altillo/azotea…, `parte de`).
  Lo que va tras «sobre/al/entre…» es soporte o destino, no pieza. Va al LLM (`Composition.forLlm`
  en `llmUser`), a las notas y a la tarjeta «Piezas y cómo van»; `separate` + `piecePrompt` permiten
  «Calcular también la escalera» con su propia petición. La tipología sigue la deciden reglas +
  embeddings.
- **Norma y geometría** (`engine/validation.dart`): `validateSpec` devuelve `SpecCheck(rule, text,
  blocking, fixes)`: altura de barandilla (CTE DB-SUA 1 §3.2.1, 0,90/1,10 m; sobre peto avisa sin
  parar), huecos ≤ 10 cm (§3.2.3), escaleras (ancho §4.2.2, 3,20 m por tramo → meseta, pasamanos a
  ambos lados con ≥ 1,20 m), escalas de gato (RD 486/1997, aros > 4 m), pasarelas ≥ 0,60 m, altillos
  (altura libre, sobrecarga mínima DB-SE-AE), plazas de coche, pendiente mínima de cubierta, tramos o
  vanos que no suman el largo, hojas abatibles grandes y medidas imposibles. Cada `Fix` es
  (etiqueta, campo, valor) y se aplica como corrección del usuario; `Understanding.blocked` pide
  confirmación antes de calcular.
- **Voz y croquis** (`engine/voice_sketch.dart`, `services/dictation.dart`,
  `screens/sketch_screen.dart`): dictado con el reconocedor del sistema (Android, canal
  `herrero/voz` en `MainActivity.kt` con `RecognizerIntent`) o Win + H (Windows, `keybd_event` por
  FFI); `cleanDictation` pasa «cinco coma cinco» a 5,5. El croquis a mano se rasteriza a PNG y va a
  `PlanImportScreen(sketch:, sketchText:)`, que usa `sketchDimsQuestion` (SmolVLM o endpoint) y
  `combineVoiceSketch` añade al texto dictado las cotas que no dice.

### 9.2 Catálogo de materiales (`engine/material_catalog.dart`, v4.3.0-d)

- `materialCatalog`: lista versionada de materiales (`BuildMaterial`): perfiles (IPE, IPN, HEB/HEA,
  UPN, tubo, llanta, redondo, cuadradillo, T, C/Z), chapas (lisa, lagrimada, perforada, deployé),
  cubiertas (panel sándwich, imitación teja, chapa grecada/calaminón, chapa ondulada/calamina,
  policarbonato celular, compacto y grecado, fibrocemento, placa asfáltica, teja, fotovoltaica,
  lamas), suelos (tramex, colaborante, tablero), cerramientos (bloque, ladrillo, panel de fachada),
  vidrio laminado y rellenos (mallas, cables, barrotes).
- Cada material lleva sinónimos normalizados (`aka`), descripción, usos, medidas, peso (`kNm2` en
  superficies), aspecto de render (`MatLook`, mismos dibujos que `ZPattern`), frase en inglés para la
  foto IA (`photo`) y el texto que se escribe en la ficha (`fichaText`). En perfiles, `family`
  enlaza con las tablas de `profiles.dart` para dar la serie y los kg/m.
- Usos: `materialsIn` (materiales que nombra la petición), `materialFor` (material del texto de la
  ficha), `materialsForLlm` (bloque «Materiales citados» del mensaje al LLM), `_roofingWeight`
  (peso de las cubiertas sin regla propia), `_roofLook` y suelos/cerramientos del render,
  `photoPrompt`/`materialDetails` y la pestaña «Materiales» del catálogo.
- Para añadir un material basta con otra entrada; los sinónimos van en minúsculas y sin tildes.
- `maskSections` (parser) tapa las secciones de perfil («llanta de 30x5 mm», «tubo 80x80»,
  «170 mm de llanta») antes de leer medidas; `readFacts` las pasa al LLM como «sección (no es medida
  de la estructura)».
- Barandilla sobre peto (`readParapetRail`, `_designBarandillaPeto`): montantes de llanta en U
  invertida (altura exterior, vuelo y cara interior anclada al peto), listones horizontales y, si se
  piden tiestos, vuelo intermedio con dos redondos. Variante `sobre peto` (· tiestos).

### 9.2 bis Prontuario, diccionario y embedding del oficio (v4.3.0-n)

- `engine/steel_sections.dart`: `sectionSeries` (19 series: IPE, IPN, HEA, HEB, HEM, UPN, UPE, L,
  L desigual, T, SHS, RHS, CHS, redondo, cuadradillo, llanta, C, Z, omega) y `commercialProfiles`
  (más de 500 perfiles). Las series nuevas calculan A, Iy, Iz, Wpl,y y kg/m con la geometría del
  prontuario (rectángulos + acuerdos de laminación; conformados por la línea media); la prueba
  `steel_sections_test.dart` las contrasta con los valores tabulados (< 3 %). Se mapean a las
  familias de siempre (`ProfileFamily`) para el dibujo y las curvas de pandeo. `tableFor` no
  cambia: la app sigue eligiendo sola entre las series de cálculo; las demás se usan cuando el
  usuario las pide (`_profileIn` en parser.dart, `_prefCands` en designer.dart con `seriesById`).
  `allProfiles`/`profileByName` buscan en todo el prontuario.
- `profiles.dart`: 33 grados (`allGrades`) y `gradeFromText` con S235J0/J2, S275N, S355N/M, S420M,
  S460M, S355J0W, S235JRH/S275J0H/S355J2H, S280GD/S350GD, inox 304L/316L/430/dúplex y aluminios
  6063/6061/6005A/5083. Corregido: St 37 es S235 (antes S275).
- Diccionario: unas 250 palabras más en `tradeWords`, 30 términos de glosario y nombres antiguos
  (IPB/IPBl/IPBv, doble te). `commonSpanishGuard` regenerada (1283 palabras) uniendo la anterior con
  las de es_50k que cambiaría el corrector.
- `engine/domain_embedding.dart`: embedding del oficio sin modelos. 66 conceptos (qué se construye,
  para qué, qué protege, piezas, perfiles, materiales) reconocidos tras `canonicalize`, más raíces de
  palabra por hash (512 dimensiones). Lo nombrado primero (antes de con/sin/para/sobre/en…) pesa
  ×1,8. Prototipos por tipología a partir de `typeIntents`, palabras clave, descripción y ejemplo de
  `typologies` (+ `_extraProtos`); peso de concepto por en cuántas tipologías aparece. `domainRank`
  da el ranking cuando no hay modelo (`understand` lo usa si `ranking` viene vacío);
  `fuseRankings` suma 0,06 × parecido del oficio al de jina/e5 o el endpoint;
  `nearestExamples` suma 0,3 × `domainSimilarity`. Banco: 193 / 193 tipologías solo con este
  embedding (e5-small solo daba 106 / 155).

### 9.2 ter Prontuario ampliado (v4.3.0-o)

- `engine/steel_sections_more.dart` (`part of steel_sections.dart`): 18 series más (`ipea`, `ipeo`,
  `heaa`, `hd`, `uap`, `cerrajeria`, `gas`, `sigma`, `uplegada`, `lplegado`, `ub`, `uc`, `w`, `s`,
  `inox`, `alu`, `carril`, `celosia`) y rejillas de medidas que completan las 19 de antes: 37 series
  y 1.898 perfiles. Todo sale de la geometría nominal (`iSection`, `uSection`, `_angleProps`,
  `sigmaSection`, `uFolded`, `lFolded`, `railSection`, `latticeJoist`). En UB, UC, HD, W, S e IPE 750
  el peso calculado se comprueba contra el del nombre (< 2 %); los carriles usan un modelo de tres
  rectángulos (< 8 %).
- Angulares: `iy` es la inercia del eje paralelo al ala e `iz` la del eje principal menor (Iv), con
  producto de inercia; la serie de cálculo (`angleTable`) usa ya la misma función.
- `SectionSeries.group` y `sectionGroups` dan los filtros de *Catálogo → Perfiles*; `gratingTypes`
  (`GratingType.kgM2`, `maxSpan(q)`) y `checkerPlateKgM2` el tramex y la chapa lagrimada;
  `pipeSizes`/`pipeDiameter` la tubería de pulgadas.
- `_profileIn` (parser.dart) reconoce las designaciones nuevas y `_termRules` (vocabulary.dart) los
  regionalismos (IPR, PTR, montén, caño, platina, fierro, riel). El tubo redondo se lee antes que el
  redondo macizo. En una pasarela «luz» es el largo.
- `_choose` (designer.dart): si ningún candidato de la serie de cálculo cumple y el usuario no ha
  impuesto perfil, prueba `_biggerThan` (misma familia, más peso, canto no menor) del prontuario.
  `_prefCands` con comodín («tubo 40x40») descarta los tubos de menos de 1,5 mm.

### 9.3 Emplazamiento: terreno y superficie (`engine/site.dart`, v4.3.0-h)

- `readSite(t, type:)` lee de la petición (normalizada y canonicalizada) un `SiteConditions`:
  pendiente (% o grados), desnivel, escalón o bancales (`profile`: pendiente / escalon /
  escalonado, `steps`, `axis` x|y, `rising`), soporte (`base`: solera, forjado, muro, peto,
  terreno, roca, pavimento, madera, cubierta), fijación (`mount`: lateral / coronacion), medidas del
  soporte (alto y espesor de muro, espesor de forjado, distancia al borde), fijación de postes
  (hincado, tornillo, dado, zapata), paños de valla (inclinada / escalonada), terreno irregular y
  obstáculos con posición (`SiteObstacle`). Va en `StructureSpec.site`; `designFromSpec` lo relee
  del texto si llega vacío.
- `maskSite` tapa con «#» solo la cifra del sitio que lee cada patrón («desnivel de 1 m», «murete
  de 50 cm», «bajante a 3 m»…) antes de leer medidas y la pendiente de cubierta; en escaleras el
  desnivel es la altura y no se tapa. En vallas, barandillas y cancelas «pendiente del N %» es la
  del terreno. `vocabulary` ya no reescribe «desnivel» a «altura» salvo en «salvar un desnivel».
- `applySite(d)` (antes de `_applyMaterial`): `Terrain` da la cota z(x, y) (0 en el punto más alto,
  medido entre apoyos extremos `frameX`/`gridY`). Tipologías a nivel (nave, marquesina, altillo,
  pasarela, torre, estantería, pórtico, poste): los extremos a z = 0 bajan al terreno, las zapatas
  toman su cota y se añade la comprobación «Pilar más largo por el desnivel» (χ curva b). Vallas y
  barandillas: paños inclinados (todo baja con el terreno) o escalonados (cada pieza baja con su
  paño, partida en los postes; los postes llegan al paño más alto). Se añade `SurfaceKind.ground`.
  `_support` cambia anclajes (`BoltItem`), quita zapatas (`footingSize = 0`), placa lateral `PL` y
  montante prolongado por el canto; `_raiseOnWall` sube la valla al murete; `_obstacles` avisa si
  un apoyo cae a < 30 cm.
- Planos (`cad/sheets.dart`): `_terrainProfile` dibuja el perfil en los alzados, cota y desnivel
  acotado; la planta E-01 rotula la cota de cada zapata y notas 7–8. Ficha: campo `site` (LLM:
  `terreno`), facts del sitio en `readFacts` y avisos en `coherenceWarnings`.
- Al añadir palabras del sitio a `tradeWords` o al glosario se regeneró `commonSpanishGuard`
  (1042 → 1131; p. ej. «muerte» no pasa a «murete», «cuenta» no pasa a «cuesta»).

### Endpoint de IA remoto (`ai/remote_llm.dart`, `ai/remote_media.dart`, `ai/remote_settings.dart`, `ai/remote_steps.dart`)

- Alternativa opcional a los modelos locales **en todos los pasos** (`AiStep`): comprensión,
  ficha, foto, planos, croquis y facturas. `RemoteLlmSettings.off` guarda los pasos que no lo usan
  (vacío = todos; los ajustes de 4.3.0-e sin la lista quedan con todos) y `usableFor(step)` decide.
  Cada paso prueba el endpoint primero y, si falla y `fallbackLocal`, sigue con su modelo local:
  - Comprensión: `POST {base}/embeddings` (`remoteEmbed`, vectores normalizados). `RemoteRanker`
    calcula una vez por endpoint el índice de `intentPassages('')` y ordena con el mismo `rankTypes`;
    sin embeddings locales también elige los ejemplos de la ficha.
  - Foto: `POST {base}/images/generations` (`remoteImage`, `b64_json` o `url`) con `photoPrompt`.
    Es de texto a imagen: no sigue la geometría del render como el img2img local.
  - Planos y facturas: chat con visión (`remoteVision`, imagen como data URL PNG de lado ≤ 2000 px,
    `visionPng`) con `planTranscribe` / `invoiceTranscribe`. El plano transcrito pasa a `PlanToken`
    por renglones (`linesToTokens`) y entra en el mismo `analyzePlan`; la factura, en `parseInvoiceText`.
  - Croquis: `remoteVision` con `sketchQuestion` (respuesta en inglés, como el VLM local) ->
    `analyzePlan(vision: …)`.
- **Acabado y color del render** (v4.3.0-i): `Finish` (`lib/views/render_view.dart`) es ahora
  `Coating` (acabado/material) + `RalColor?` (`lib/engine/ral.dart`, carta RAL Classic de uso en
  cerrajería, `ralFromText` lee «RAL 9005» o nombres como «gris antracita»). Los acabados naturales
  (galvanizado, corten, inox, aluminio anodizado) no llevan color; `withColor` los pasa a su versión
  lacada y `withCoating` conserva el color si el nuevo acabado admite pintura. El albedo sale del RGB
  del RAL (máx. 0,88). `finishFromSpec` lee acabado y color de `StructureSpec.finish`, que el parser
  escribe con el RAL («lacado en negro (RAL 9005)»). Clave guardada en el proyecto: `lacado:9005`;
  `Finish.parse` acepta las antiguas (`pintadoGris`, `negro`, `blanco`…). Selector: `FinishPicker`
  (`lib/ui/finish_picker.dart`). En la foto IA, `finishEnglish` da acabado + nombre del color, la losa
  sigue la luminancia del color (`lightFinish`) y `lawnClash` cambia el césped por grava con verdes.
- **Render base de la foto IA** (`aiBackdrop` en `lib/ai/photo_prompt.dart`, `ZBackdrop` en
  `lib/views/zbuffer.dart`): con `ZView.backdrop` el rasterizador pinta cielo, terreno y losa con los
  colores del ambiente, sin niebla, juntas ni viñeteado, y devuelve en el alfa la máscara de la
  estructura (cobertura por píxel, contando vidrio y mallas). `photoSetting` pone en el prompt el
  mismo fondo. `SdRequest.initMask` + `keep` (0,6): tras cada paso UNet menos el último, la
  estructura (máscara a 1/8, máximo por celda para no perder barrotes) se mezcla con el render
  codificado más el mismo ruido al nivel siguiente (blended latent diffusion). Con un solo paso no
  actúa. SD-Turbo no usa guía libre (CFG), así que un prompt negativo no tendría efecto.
- **Foto IA de alta resolución con SANA-Sprint (DiT)** (`lib/ai/sana_pipeline.dart`,
  `lib/ai/gemma_tokenizer.dart`, release `models-sana-v1` hecha por `scripts/convert_sana_sprint.py`
  en `sana-model.yml`): SANA-Sprint 0.6B (Apache-2.0) a 768/1024 px en 1-2 pasos. Texto con
  Gemma-2-2B (int4 MatMulNBits, embeddings int8; el estado de `<bos>` va exacto en fp32 en el
  manifiesto), DiT con pesos int8 por canal (DequantizeLinear, cálculo fp32) y el precondicionamiento
  sCM dentro del ONNX (entra `x_t` y el ángulo TrigFlow `s`, sale `x0`), autoencoder DC-AE (latente de
  32 canales a 1/32). `_run` usa la interfaz `LatentGen` (SD-Turbo o SANA); los niveles de SD-Turbo
  `t` pasan a `s = atan(sigma_SD(t))`, así la foto fiel y la guarda son las mismas. El prompt va tras
  la instrucción de SANA (CHI) y Gemma solo ve los tokens reales (es causal y el relleno va a la
  derecha). Recomendación: `DeviceProfile.fitsSana` (PC, 16 GB o 12 GB con GPU dedicada, 4 GB
  libres); `recommendedSizeFor`. Los MoE abiertos de imagen (15-17B parámetros) no caben en local.
- **Foto IA fiel al render** (v4.3.0-l, `lib/ai/photo_fidelity.dart` y modo fiel de `_run` en
  `lib/ai/sd_pipeline.dart`, activo con `SdRequest.backgroundPrompt`): la IA ya no redibuja la
  estructura. (1) `removeStructure` rellena la estructura del render sin sombras
  (`ZBackdrop.withoutShadow`) con su entorno (push-pull), `seedTexture` le pone grano y manchas
  suaves y la IA genera el entorno con `backgroundPrompt` (sin nombrar la estructura) por los pasos
  `realismTimesteps[nivel]` ([499], [666, 332], [799, 499]). (2) `shadowBetween` (render con sombras
  frente a sin ellas) devuelve las sombras exactas al fondo. (3) `composite` pega la estructura del
  render con su alfa. (4) Un paso de armonizado (t = 249) y `guard`: cerca de la estructura queda la
  baja frecuencia de la IA calculada a cada lado de la silueta y la alta del render, con el cambio de
  luz limitado a ±40 niveles. (5) `checkFidelity`: en los píxeles de lleno estructura la foto debe
  casar con el render salvo un ajuste lineal de luz (≥ 90 %) y el suelo pegado a la estructura no debe
  moverse (contacto ≤ 45); si no, se queda la composición sin armonizar, y si el fondo movió el suelo
  se rehace con [374]. El endpoint usa `POST {base}/images/edits` (render + máscara) y
  `faithfulFromEdit`; si no edita o cambia el encuadre, se usa el modelo local. Pruebas:
  `test/photo_fidelity_test.dart` (con `HERRERO_SD=<models-sdturbo-v1>` usa el modelo real).
- Ficha: cliente OpenAI (`POST {base}/chat/completions`
  con `stream: true`, SSE y, si el servidor no hace streaming, JSON normal; `GET {base}/models`).
  Probado con la forma de FreeLLMAPI (`model: auto`, cabecera `X-Routed-Via`, `reasoning_content`).
- `remoteMessages` usa el mismo `llmSystem`/`llmUser`/ejemplos que el local, pero como chat no admite
  semilla: se pide el JSON entero empezando por `{"tipo": "<tipología>"`. `splitRemoteAnswer` quita
  `<think>` y vallas ```; la pantalla de la ficha distingue la respuesta entera (empieza por `{`) de
  la continuación del local (tras `llmSeed`). Las reglas de respaldo de `understand` no cambian.
- `Comprehension.read`: si `ai.remote` está activo usa el endpoint y, si falla y
  `fallbackLocal`, el Qwen3 local. No pasa por `ModelGate` (no gasta RAM).
- `detectInfinito` lee `config.json` de Infinito / 9000 tokens (`%APPDATA%\infinito`,
  `~/.config/infinito`, o `INFINITO_HOME`): pasarela `gateway_host:gateway_port/v1` con `gateway_key`
  y `freellmapi.url` con su `api_key`.
- **Integrado** (`ai/freellmapi_local.dart`): `scripts/bundle_freellmapi.sh <destino> <carpeta>` deja
  `freellmapi/{node,app,pack.json}` junto al ejecutable (Windows: carpeta del .exe; Linux: bundle,
  .deb y .AppImage). FreeLLMAPI fijado en `v0.16.51` (`FREELLMAPI_REF`), solo servidor + panel
  compilados y sus dependencias de producción (sin sharp). `EmbeddedFreeLlmApi` lo arranca con
  `FREEAPI_DESKTOP=1` en 127.0.0.1:31480 (o el siguiente libre hasta :31489), `ENCRYPTION_KEY` propia
  en `<soporte>/freellmapi/encryption.key`, base de datos y registro en esa carpeta. La clave unificada
  sale de `POST /api/auth/desktop-session` + `GET /api/settings/api-key` (solo desde loopback). Si ya
  hay uno de Herrero en el puerto (cierre brusco), lo reutiliza. Se para con `AppLifecycleListener`
  y SIGTERM.
- **Android** (`ai/freellmapi_android.dart`): Android 10+ solo ejecuta lo que el instalador extrae de
  `lib/<abi>/` con nombre `lib*.so`. El CI baja Node de Termux (`scripts/termux_fetch.py nodejs-lts
  ca-certificates`) y `scripts/android_node.py` lo deja como `libnode.so` con sus bibliotecas
  renombradas (`libssl.so.3` -> `libssl3.so`, cambiando DT_NEEDED/DT_SONAME en el sitio) en
  `jniLibs/arm64-v8a`, más `libfreellmapi_app.so` (tar.gz con `app/` y `cert.pem`), que la app
  descomprime en su carpeta. La base de datos va con `node:sqlite` (FreeLLMAPI lo elige en Android).
  `useLegacyPackaging`/`extractNativeLibs` para que las bibliotecas existan como ficheros. El job
  `android-freellmapi` lo arranca en un emulador x86_64 (`scripts/android_freellmapi_test.sh`).
- iOS no puede lanzar procesos: solo endpoint externo.
- Android lleva `usesCleartextTraffic` e iOS `NSAllowsLocalNetworking` para llegar a `http://` en la red local.
- Pruebas: `test/remote_media_test.dart` (ajustes por paso, embeddings, ranking, imagen en base64 y
  por URL, visión, planos y facturas transcritos, errores), `test/remote_llm_test.dart` (servidor falso: SSE, JSON, razonamiento, 401, sin servidor,
  cancelación, modelos, config de Infinito), `test/settings_screen_test.dart` y
  `test/freellmapi_embedded_test.dart` (con `HERRERO_FREELLMAPI=<bundle>`: arranque real, clave, /v1, reutilización y parada; lo pasa el CI en Windows y Linux).

### Tema e icono de Hefesto (`ui/hefesto_theme.dart`, v4.4.0-d)

- `Hefesto.theme(brightness)`: esquema neutro sembrado en bronce. En oscuro, `surface`, barra superior,
  tarjetas y `surfaceContainerLowest` son `#000000` (ahorro en OLED) y los botones rellenos usan
  `primaryContainer` (casi negro) con borde de bronce. `touchTheme` combina (`merge`) su estilo de
  botón relleno con el del tema en vez de sustituirlo.
- `TemaUi` (preferencia `ui.tema`: `ahorro` de serie, `claro`, `sistema`) da el `themeMode` de `MaterialApp`.
- Iconos: `assets/branding/hefesto.svg` → `node scripts/iconos_hefesto.js` (Playwright + ImageMagick)
  escribe los mipmap de Android (clásico, `_round`, `_background`/`_foreground` del adaptable en
  `mipmap-anydpi-v26`), el `AppIcon` de iOS (opaco), `windows/runner/resources/app_icon.ico` y
  `assets/branding/hefesto-512.png` (Linux en `package_linux.sh` y «Acerca de»).

### Interfaz táctil (`ui/touch.dart`, v4.3.0-g)

- `TouchUi` (singleton, `ChangeNotifier`): preferencia `ui.touch` (`auto`/`on`/`off`) en
  SharedPreferences. En `auto`, activo si `detectTouchHardware()` (Android/iOS siempre; Windows
  `GetSystemMetrics(SM_DIGITIZER)` con `NID_INTEGRATED_TOUCH|NID_EXTERNAL_TOUCH` y `NID_READY`;
  Linux `linuxHasTouchscreen(/proc/bus/input/devices)`: `INPUT_PROP_DIRECT` con ejes absolutos, sin
  lápices, o nombre «touchscreen») o en cuanto llega un `PointerDownEvent` de tipo `touch` (ruta
  global de `GestureBinding`); entonces queda activo en la sesión para que la interfaz no salte.
- `HerreroApp` escucha `TouchUi` y aplica `touchTheme()` (densidad +1, `MaterialTapTargetSize.padded`,
  botones ≥ 52 dp, deslizador y barras gruesos, `TouchTheme(true)` como extensión). Las pantallas
  preguntan con `touchActive(context)`.
- `ZoomPanView` (isométrica y planos): `InteractiveViewer` con doble toque (x2,5 en el punto /
  encajar), `onRotate` (giro de dos dedos en grados, de `ScaleUpdateDetails.rotation`), `onSwipe`
  (fling horizontal > 700 px/s sin ampliar, un dedo) y `onLongPress`.
- Ficha: el `TabBarView` usa `PageScrollPhysics` en táctil salvo en las pestañas de dibujo (3, 4, 6),
  donde `EdgeSwipe` pone franjas de 22 px en los bordes. `EdgeSwipe(enabled:)` no cambia el árbol para
  no perder el estado de las pestañas.
- `showTouchActions()` (hoja inferior con vibración) para las pulsaciones largas; `Dismissible` en
  proyectos (borrado diferido con *Deshacer*; lo pendiente se borra al salir) y recientes.
- Pruebas: `test/touch_test.dart`.

### Editor gráfico de la estructura (`engine/drawing.dart`, `engine/designer_drawing.dart`, `screens/structure_editor_screen.dart`, v4.3.0-m)

- `StructureDrawing`: nudos `DrawNode(u, v, support)` (u horizontal, v altura, m; apoyo libre,
  articulado o empotrado) y barras `DrawBar(a, b, role, profile, hinged)`; `frames` y `spacing`
  (repetición a lo largo de x), `link` (correas/atados) y `bracing` (cruces en vanos extremos).
  `addBar` reutiliza nudos y parte las barras que atraviesa; `fromDesign(Design)` toma el primer
  pórtico (plano y-z) o, si no hay, el alzado x-z más poblado, y `connectLoose()` une los extremos
  que en el diseño se dibujan por las caras. Se guarda en `StructureSpec.drawing` (`spec_json`).
- `designFromSpec` llama a `_designDrawing` si hay dibujo. Análisis matricial 2D de primer orden
  (3 GDL por nudo; barras articuladas solo con rigidez axil y un muelle de giro de 1e-7 para que no
  sea singular; un pivote < 1e-10 marca mecanismo). Cargas: cubierta y suelo por metro de
  proyección horizontal × ancho tributario (separación o 1 m), peso propio, viento 0,8/0,5·qe en
  los pilares extremos, empuje en pasamanos y carga puntual en la barra cargada más larga.
  Combinaciones 1,35G+1,5Q+0,9W, 1,35G+0,75Q+1,5W, 0,8G+1,5W y ELS G+Q. Esfuerzos a 11 puntos por
  barra; comprobaciones (`_drawChecks`): Nb,Rd con Lk = L (2L en ménsula) y radio mínimo,
  interacción lineal N/Nb + M/Mc, tracción, cortante, esbeltez 200/300 y flecha (biapoyada con
  momentos de extremo, o desplome relativo en ménsula). Iteración: cada barra automática pide el
  perfil más ligero de su lista que cumple con η ≤ 0,90 y se unifica por función (el más pesado);
  se reanaliza hasta que no cambia (máx. 14 vueltas). Correas `_beamFor`, atados `_columnFor`,
  cruces `_tieFor` (redondos), placa base `_basePlate` con la reacción pésima.
- Pantalla: `CustomPainter` con rejilla, cotas, apoyos y barras coloreadas por función;
  `GestureDetector.onScale*` (un puntero dibuja/mueve; dos, desplazan y amplían), `Listener` para
  rueda y botón derecho/central, y para el punto de apoyo real (antes del umbral de arrastre).
  Deshacer con copias del dibujo (100 pasos). Panel lateral (≥ 900 px) o inferior.
- Pruebas: `test/drawing_test.dart` (pórtico, qL²/8 del análisis, cercha, barandilla, mecanismo,
  guardado y diseño → dibujo) y `test/structure_editor_test.dart` (dibujar con ratón y toques,
  apoyos, borrar, perfil y longitud, ida y vuelta desde la ficha).

### Editor 3D, copiar/pegar y cálculo de barras espaciales (`engine/designer_drawing3d.dart`, v4.3.0-p)

- `DrawNode` lleva `w` (fondo, m; se guarda como `w` en el JSON solo si ≠ 0). `StructureDrawing.is3d`
  es cierto si hay nudos a distinto fondo: entonces el dibujo es la estructura entera y `frames`
  no se repite (`repeated` = frames > 1 && !is3d). `expandTo3d()` convierte un pórtico repetido en
  3D (copias del pórtico, correas en los nudos de faldón, vigas de atado en el resto y cruces
  articuladas en los vanos extremos); `gable3d()` es la plantilla.
- Portapapeles: `extract(selBars, selNodes)` (fragmento con funciones, perfiles, articulaciones y
  apoyos), `anchorNode` (nudo más bajo, delante a la izquierda), `paste(frag, du, dv, dw:)` (nudos
  que coinciden se reutilizan, barras que pasan por un nudo pegado se parten, los nudos nuevos
  conservan el apoyo), `duplicate(... copies, join)` (con `join` une cada nudo no apoyado con su
  copia: correa si toca un faldón, viga de atado si no), `removeSelection` y `where(predicado)`.
- Editor: cámara ortográfica con guiñada y cabeceo (alzado 0/0, planta 0/90, lateral -90/0, 3D
  libre); `project`/`toWorld` intersecan el rayo de la pantalla con el plano de trabajo (eje fijo
  y valor). En vistas de eje solo se eligen/ajustan los nudos del plano. Rectángulo de selección
  en pantalla; selección múltiple (`_mBars`, `_mNodes` solo con nudos sueltos); portapapeles
  estático `StructureEditorScreenState.clipboard`; atajos con `Focus.onKeyEvent` que ignora las
  teclas si el foco está en un `EditableText`.
- Cálculo (`_designDrawing3d`): 6 GDL por nudo, rigidez local 12×12 (EA, GJ con J aproximado por
  familia, EIy en el plano del alma y EIz), ejes locales con el alma en el plano vertical de la barra
  (en barras verticales, según el ancho); nudos ordenados por Cuthill-McKee inverso y Cholesky en
  banda, una factorización para todas las combinaciones. Mecanismo si un pivote < 1e-10·máx o un
  desplazamiento > 5 m / giro > 1 rad (solo lo sujetan los muelles de giro). Cargas: superficie en
  las correas/viguetas si existen o en la dirección de menor luz, con ancho de carga = mitad de la
  distancia en planta a las paralelas vecinas que se solapan; viento 0,8/0,5·qe en los pilares de
  fachada en u y en w (ancho entre pilares vecinos), seis combinaciones ELU + ELS. `_drawChecks`
  suma Mz/Mc,z (módulo elástico débil) a la interacción. Geometría: x = w, y = u, z = v; paños de
  cubierta/suelo entre barras paralelas desplazadas en horizontal (sin repetir el mismo paño).
- Pruebas: `test/drawing3d_test.dart` (ménsula PL³/3EI en u y en w, eje débil, qL²/8, equilibrio
  de un pórtico en L, mecanismo, JSON, pasar a 3D, pegar uniendo, duplicar con atado, nave 3D y
  entreplanta 3D) y `test/structure_editor_test.dart` (copiar/pegar con teclado, duplicar,
  rectángulo, vista 3D, órbita, barra entre fondos, plano de trabajo).

### 9.1 Avatares animados (`avatar/`, v4.4.0-b)

Compatibles con **Infinito Avatares** (JosebaMuro/9000-tokens, `avatar.go`, `avatar_anim.go`,
`avatarVersion` 1.13.0.b desde v4.4.0-c; la primera integración, v4.4.0-b, era la 1.9.0.a).

- `avatar/avatar_pack.dart` (Dart puro, app y TUI): paquete Muse en `<datos>/avatares/<id>/`
  (`avatar.json` con `format: muse-avatar`, `version: 1`, `still`, `states`, `dark`, `source`,
  `created`; clips en `animations/<estado-con-guiones>[-dark].<ext>`). `statesFromName`, `_groupKey`
  e importación son los de Infinito: ZIP o archivos sueltos, un avatar por carpeta, `__MACOSX` y
  ocultos fuera, 200 MB por archivo y 1 GB en total, un clip sin estado hace de `idle`. Un clip
  compartido (`idle-and-connecting`) se copia una vez con el nombre del primer estado en el orden de
  Muse. `clip()` aplica los respaldos (`connecting`/`waking`/`milestone`→`idle`,
  `waiting`/`making`→`working`→`idle`). `file()` nunca sale de la carpeta. `exportZip` escribe el
  mismo ZIP que `ExportAvatar` de Infinito. Los avatares de Infinito se leen de
  `dirname(infinitoConfigPath())/avatares` (solo escritorio) con la clave `infinito:<id>`; su elegido
  es `avatar_ia` de su `config.json`.
- `avatar/avatar_activity.dart`: estado actual. `begin(estado)` / `run` / `track`; prioridad
  `making_something` > `waiting_for_subagents` > `working` > `connecting`; al acabar bien el último
  trabajo, `milestone_level_up` 2,4 s (no con `celebrate: false`: conectar, embeddings, `understand`).
  Sin temporizadores: los estados de una vez caducan al leer `state` (las pruebas de widgets no dejan
  timers pendientes). Ganchos: `ModelGate.hold/run` (`avatarStateFor`: understand/reason → working;
  photo/plans/sketch → making_something), `startRemoteLlm`, `remoteEmbed/Image/ImageEdit/Vision`
  y `EmbeddedFreeLlmApi.endpoint` (connecting).
- `avatar/avatar_motion.dart`: las poses de `motions` de Infinito (escala, giro, desplazamiento,
  opacidad por estado). `avatar/avatar_view.dart`: `AnimatedAvatar` enseña GIF/WebP animados con
  `Image.file`; sin clip o con vídeo, la imagen fija con la pose en directo y los adornos de
  Infinito en un `CustomPainter` (bocadillo, satélites, chispas, confeti, anillo). Sin avatar:
  `Icons.engineering`. En `flutter test` no se anima en bucle (`AnimatedAvatar.animate`).
  `AppAvatars`: prefs `avatar.ia` (''/`infinito`/id/`infinito:id`) y `avatar.enabled`.
- Pantallas: `screens/avatars_screen.dart` (Ajustes → Avatares animados y «Estados y clips»;
  `squareAvatarPng` recorta con `dart:ui`, en retratos algo arriba como Infinito, a 480 px).
- TUI: `avatarFace` (ASCII) en la cabecera; `--avatares`, `--importar-avatar`.
- Compatibilidad comprobada: un avatar creado y exportado por Infinito Avatares 1.10.0 (GIF) se
  importa con `herrero-tui --importar-avatar`, y el ZIP que exporta Herrero lo importa Infinito
  (`POST /app/upload/avatar`, `mode=import`).
- **Estados propios** (Infinito 1.10.0.a, `avatar_custom.go`): `CustomState` (`custom_states` del
  manifiesto: `id`, `name`, `kind` animo/sentimiento/situacion/escena, `description`, `action`, `motion`,
  `triggers`, `clip` = `animations/x-<id>.<ext>`, `pose` = `poses/<id>.png`); estado `x-<id>`,
  `AvatarPack.clip('x-<id>')` y `customState`. Importación: solo los de id válido y con su clip en el
  paquete (`poses/` va con su avatar en `_groupKey`). `AvatarStore.saveCustom` (sin IA; motion `auto` →
  `guessCustomMotion`, palabras con `cleanTriggers`), `setCustomClip`, `removeCustom`. Movimientos:
  `customMotions` y `customMotionPose` en `avatar_motion.dart`, adornos en `AvatarOverlayPainter`
  (`motion`). Se juegan una vez (`motionOnce`). `moodState(pack, texto)` = `avMood` de Infinito
  (palabras enteras o comienzos, sin tildes; Herrero anima también los que no tienen clip);
  `AvatarActivity.hear(texto)` (home_screen al pedir) y `moodFor`/`moodDuration` (los pone
  `AppAvatars.load`): al acabar bien se ve `x-<id>` en lugar de `milestone_level_up`.
- **Cara** (Infinito 1.12.0.a, `avatar_face.go` y `lf*` de su GUI): `FaceMarks` (`face`: `lx ly rx ry mx my`
  en fracciones del cuadrado de `squareBase`, `source` detectada/manual; `valid` como Infinito) y
  `face_checked`. `avatar/avatar_face.dart`: `blinkEye`, `openMouth`, `faceFrame` (RGBA de 256 px, Dart
  puro). `expressionAt`/`customExpression`/`blinkAt`/`talkAt` en `avatar_motion.dart`. `FaceStill`
  (avatar_view) recorta la fija como `squareBase` (retratos: `(h-side)/5`), cachea fotogramas por
  apertura (11 × 21 pasos) con `decodeImageFromPixels`. Solo sobre la imagen fija (no sobre poses).
  No hay detección de caras en Herrero (se conserva la del paquete); `setFace` para marcarla a mano
  (`FaceMarkDialog`).
- Campos desconocidos del manifiesto: `AvatarPack.extra`, se reescriben al guardar y exportar; `rev`.
- **Voz** (Infinito 1.12.0.a, `avatar_voice.go` y `avSpeak`/`lfLevel`): `avatar/avatar_voice.dart` (Dart
  puro): `cleanSpeech` (port exacto), `remoteSpeech` (`POST /v1/audio/speech` con `input`, `voice`,
  `response_format: wav`), `systemSpeech` (Windows: PowerShell + System.Speech a WAV, texto por
  archivo; Linux: `espeak-ng`/`espeak -v es -w`), `speechEnvelope` (WAV PCM 8/16/24/32 bits o float →
  apertura de boca cada 20 ms con `(rms − 0,012) × 7`, la escala del `AnalyserNode` de Infinito).
  `avatar/avatar_speaker.dart`: `AvatarSpeech` (prefs `avatar.voz`, de serie activada, y
  `avatar.voz.nombre`), `say(texto, force)`: fuente (`DefaultSpeechSource`: endpoint si `usable`, si no
  la del sistema) → `AudioSpeechPlayer` (paquete `audioplayers`, archivo temporal y
  `DeviceFileSource`) → `level` a 30 Hz (sube rápido, baja despacio; con mp3, `talkAt`). Termina con
  `onPlayerComplete` o por la duración del WAV. `AnimatedAvatar(voice: true)` (LiveAvatar y la vista
  previa de Ajustes): al hablar con cara usa la fija con `FaceStill` y la boca = `level × 0,85`, y
  mueve un poco la cabeza. `UnderstandScreen` habla al acabar `_startAi` («Voy a dibujar …» con
  `summaryText`) y tiene «Escuchar». `AvatarSpeech.auto` es false en `flutter test`. Linux necesita
  `libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev` para compilar; el .deb saca las dependencias
  con `ldd`. La TUI no habla.
- Compatibilidad 1.13.0.b comprobada: avatar con estado propio y cara creado y exportado por Infinito
  (`CreateAvatarFromImage` + `GenerateCustomState` + `ExportAvatar`) → `herrero-tui
  --importar-avatar`; ZIP de Herrero con estado propio y cara manual → `ImportAvatarPath` de Infinito
  (conserva los dos estados y la cara `manual`).
- Pruebas: `test/avatar_test.dart`, `test/avatar_infinito_113_test.dart`, `test/avatar_voice_test.dart` y
  `test/avatars_screen_test.dart` (`HERRERO_OUT=<carpeta>` guarda una captura de la pantalla; con
  `HERRERO_FACE=<foto>` también la de la cara viva).

## 10. Plataformas, compilación y publicación

- `flutter pub get`, `python3 scripts/ort_runtime.py <android|windows|linux|ios>`, `flutter build …`.
- Linux: se compila en Ubuntu 22.04 (glibc 2.35) con `clang cmake ninja-build pkg-config
  libgtk-3-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev` (GStreamer: reproductor de la voz del avatar); el paquete lleva `libonnxruntime` 1.20 con el nombre que espera el paquete pub
  (`libonnxruntime.so.1.15.1`), `herrero-tui` y el instalador. CUDA: paquete GPU descargable
  (ONNX Runtime 1.20.1 GPU, cudart, cuBLAS, cuDNN 9…) que se precarga al arrancar; al iniciar se
  despierta la gráfica (`nvidia-modprobe`, `cuInit`); `HERRERO_CUDA_MEM_MB` limita cada sesión.
- Permisos: Android `INTERNET`, `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`; iOS
  `NSCameraUsageDescription`, `NSLocationWhenInUseUsageDescription`.
- CI (`.github/workflows/build.yml`): pruebas → Android (APK universal y arm64), Windows (instalador
  y portable), **Linux (tar.gz con app, TUI e instalador; la TUI se prueba en un pty)**, instalador en Ubuntu 24.04, iOS (IPA sin firmar). Un commit en `main` con `[release]` publica
  la release con binarios, manual de usuario, documentación técnica y `Herrero-codigo-fuente.zip`
  (`git archive`).

## 11. Pruebas

`flutter test` (incluye `test/tui_test.dart`, `accel_test`, `gpu_pack_test`). Nuevas en 4.3:
- `test/comprehension_bench_test.dart`: banco de 155 descripciones (609 datos, desde v4.3.0-i con
  piezas, relaciones y comprobaciones de norma) con lo que debe salir en la ficha; exige ≥ 150
  descripciones y ≥ 97 % (v4.3.0-c: 92,8 %; v4.3.0-d: 100 %; v4.3.0-i: 100 %).
- `test/comprehension_models_bench_test.dart`: el mismo banco con modelos. `HERRERO_REASON_ES=<carpeta>`
  (+ `LD_LIBRARY_PATH` con ONNX Runtime) mide con jina-es; `HERRERO_ENDPOINT` (+ `_KEY`, `_MODEL`,
  `HERRERO_BENCH_MAX`) con un endpoint OpenAI. Escribe `build/bench/*.json`. El job del CI
  «Banco de comprensión con modelos» lo pasa con jina-es (release `models-reason-es-v1`) y, si
  están los secretos `HERRERO_ENDPOINT*`, con ese endpoint (GitHub Models con el token del workflow
  contesta «OK» en texto plano y no sirve), y deja la tabla en el resumen del workflow. v4.3.0-i con jina-es:
  609/609 datos; la tipología solo por embeddings acierta 106 de 155 (las reglas deciden el resto).
- `test/comprehension_plus_test.dart`: resumen, piezas, comprobaciones, aprendizaje por parecido y
  voz + croquis.
- `test/material_catalog_test.dart`: catálogo, sinónimos y regionalismos, cubierta → peso/foto,
  secciones que no son medidas y la barandilla de balcón sobre peto.
- `test/pricing_test.dart`: normalización de materiales, números, lectura de factura y tarifa,
  radio, conversión €/m↔€/kg, niveles de coincidencia, antigüedad, presupuesto sin inventar precios,
  almacén de proyectos (guardar, índice, duplicar, búsqueda, reconstrucción, borrado).
- `test/sections_test.dart`: cada apartado aislado con destinatario y numeración propia (leyendo el
  PDF generado), presupuesto con líneas sin precio, turnos de modelos, consulta y lectura de
  OpenStreetMap, texto de tarifas web.
- `test/open_b2b_test.dart`: bases B2B abiertas por país (`lib/services/open_b2b.dart`): país por
  idioma, fuentes y licencias por país, lectores de Wikidata, SIRENE, Brønnøysund y Eurostat,
  consultas y fusión de resultados sin repetir.
