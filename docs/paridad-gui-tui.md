# Herrero: funciones de la app (GUI) y de la terminal (TUI y servidor)

Evaluación de la v4.3.0-s en **Linux** (x64 y ARM64) y **Windows** (10/11 y Windows Server 2019,
2022 y 2025). La TUI es `herrero-tui` (Dart puro, sin Flutter); el **modo servidor**
(`herrero-tui --servidor`) da una web y una API JSON para usarlo desde otros equipos.
Las tres comparten el motor de cálculo y la carpeta de datos (proyectos, precios y ajustes).

Leyenda: **Sí** = igual que la app · **Parcial** = está, con la diferencia que se indica · **No** = no cabe.

| Función de la app | TUI Linux | TUI Windows | Servidor (web/API) | Diferencias |
|---|---|---|---|---|
| Petición en lenguaje natural, diccionario y autocompletar | Sí | Sí | Sí | Autocompletar: en la TUI, Tab pone ejemplos e historial con ↑↓; sin sugerencias mientras se escribe |
| Ficha «Lo que he entendido» con el origen de cada dato | Sí | Sí | Sí | |
| Corregir la ficha (medidas, acero, acabado, cubierta, forma, ubicación, terreno, uso, tipología) | Sí | Sí | Sí | En la TUI: ↑↓ y «e»; en la web: «Corregir datos de la ficha» |
| Comprobaciones de la ficha con arreglo propuesto, piezas de la descripción, aclaraciones | Parcial | Parcial | Parcial | Se ven las notas; los botones de arreglo rápido solo en la app |
| IA local de comprensión y razonamiento (e5-small, Qwen3) | Sí (CPU y CUDA) | Sí (CPU y DirectML) | Sí | |
| Endpoint de IA: FreeLLMAPI integrado, pasarela de Infinito u otro OpenAI | Sí | Sí | Sí | Usa el de Ajustes de la app o `--endpoint`; «i» en IA y GPU |
| Avatar animado de la IA (Infinito Avatares) | Parcial | Parcial | No | TUI: carita de texto por estado, `--avatares` (con estados propios) e `--importar-avatar`; crear, elegir, estados propios, cara, voz y exportar en la app (la TUI no habla) |
| Predimensionado CTE DB-SE-A / EC3, comprobaciones ELU/ELS | Sí | Sí | Sí | |
| Despiece, chapas y tornillería | Sí | Sí | Sí | |
| Soldadura (cordones, garganta, consumible, especificación) | Sí | Sí | Sí | |
| Montaje y normativa | Sí | Sí | Sí | |
| Optimizador de corte (barras, retales) | Sí | Sí | Sí | Usa los ajustes de corte de la app; se cambian en la app |
| Presupuesto con la base de precios y tarifas | Sí | Sí | Sí | Lee los precios de la app; no hay pantalla para editar precios ni fijar una línea a mano |
| Base de precios: facturas y tarifas (OCR), distribuidores cercanos y B2B, mapa | No | No | No | Necesitan cámara, mapa o selector de ficheros: en la app. La TUI usa lo que se guarde |
| Proyectos guardados (guardar, abrir, lista) | Sí | Sí | Sí | Los mismos que la app en ese equipo; estado y cliente se editan en la app (en la web: nombre, cliente y obra) |
| Catálogo de perfiles (prontuario, 37 series) | Sí | Sí | Sí | |
| Catálogo de materiales con fotos y colores RAL | Parcial | Parcial | Parcial | Se eligen por texto (acero, acabado, cubierta); sin fotos ni muestrario RAL |
| Isométrica con marcas y cotas | Parcial | Parcial | Sí | TUI: se exporta en SVG (no se ve en la terminal); web: en pantalla |
| Render 3D con sombras | Parcial | Parcial | Sí | Mismo z-buffer de la app; TUI: se exporta en PNG; web: en pantalla. Sin girar la cámara |
| Proyecto completo en PDF y apartados por separado | Sí | Sí | Sí | La isométrica va en vectorial |
| Planos CAD A3 en PDF (color y B/N para plotter) y DXF 2D | Sí | Sí | Sí | |
| Modelo 3D en DXF y SketchUp 2017 (.dae) | Sí | Sí | Sí | |
| Despiece y presupuesto en CSV, memoria | Sí | Sí | Sí | |
| Editor gráfico 2D/3D (dibujar la estructura y calcularla) | No | No | No | Es dibujo con ratón o dedo |
| Foto IA realista (SD-Turbo / SANA) | No | No | No | Necesita la GPU y la vista de la app; se puede añadir al servidor más adelante |
| Croquis a mano y voz | No | No | No | Cámara, lienzo y micrófono |
| Importar plano (PDF/imagen con OCR y visión) | No | No | No | Hoy solo en la app; el lector es de Dart y se puede pasar a la TUI más adelante |
| Gestor de modelos de IA (descargar, comprobar) | Parcial | Parcial | Parcial | Modelos de comprensión y razonamiento (`--descargar-modelos`); los de foto y visión, en la app |
| Paquete CUDA, motor y prueba de velocidad | Sí | Sí (DirectML) | Sí | |
| Pantalla táctil y gestos | No | No | Sí (web) | |

## Cómo se usa

- **Terminal interactiva**: `herrero-tui`. Ctrl+P proyectos, Ctrl+T catálogo, Ctrl+G IA y GPU, F1 ayuda.
  En el resultado: pestañas 1-9, «w» guarda el proyecto y «e» lo exporta todo.
- **Órdenes**: `herrero-tui --calcular "…" [--dato height=3,1] [--tipo nave] [--guardar NOMBRE] [--exportar CARPETA]`,
  `--proyectos`, `--abrir ID`, `--catalogo "HEA 200"`, `--endpoint URL|integrado|infinito|app|no`.
- **Servidor**: `herrero-tui --servidor --escuchar 0.0.0.0 --puerto 8080 --clave CLAVE`, y desde otro
  equipo `http://SERVIDOR:8080/`. API: `POST /api/entender`, `POST /api/calcular`,
  `GET /api/ficheros/ID/NOMBRE`, `GET|POST /api/proyectos`, `GET /api/catalogo?q=`.
- **Windows Server**: `Herrero-windows-servidor.zip` + `instalar-herrero-windows.ps1 -Servicio`
  (servicio «Herrero» con WinSW, arranque automático, reinicio si falla, cortafuegos opcional).
- **Linux sin escritorio**: `herrero-servidor.service` (systemd) en el paquete de Linux.

## Cómo se ha comprobado

- Linux: `test/tui/pty_smoke.py` y `test/tui/pty_parity.py` (TUI en un terminal de verdad),
  `test/tui_headless_test.dart` (PDF, render, isométrica, 3D, presupuesto, corte, catálogo,
  proyectos y servidor HTTP) y `test/tui/servidor_prueba.ps1` contra el servidor.
- Windows: `test/tui/winpty_parity.py` (la TUI en ConPTY, la consola de Windows Terminal), órdenes y
  exportación, y el servidor; en **Windows Server 2022 y 2025** se instala como servicio con el
  instalador y se prueba la web y la API, el reinicio del servicio y la desinstalación.
