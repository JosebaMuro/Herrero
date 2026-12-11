// Banco de descripciones para medir la comprensión por reglas (sin modelos):
// cada caso dice qué debe salir en la ficha. Se cuenta cada dato por separado
// y se exige un mínimo de aciertos para que no se pierda comprensión.
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/understanding.dart';

class Case {
  final String prompt;
  final StructureType type;
  final double? length, width, height;
  final String? roofing, cladding, finish, variant, grade;
  final Map<String, String> parts;
  final double? liveLoad; // kN/m²
  // terreno y apoyo
  final String? profile, base, mount;
  final double? slope, drop;
  final List<String> obstacles;
  // descripción compuesta: piezas que deben salir y relaciones («barandilla:lado:ambos lados»)
  final List<String> pieces;
  final List<String> relations;
  // comprobaciones de norma y geometría que deben saltar (trozo de la regla) o ninguna
  final List<String> checks;
  final bool noChecks;
  // flujo de lectura: ambigüedades que deben salir («contradiccion:height»), ninguna, o preguntas
  final List<String> ambiguities;
  final bool noAmbiguity;
  final List<String> asks; // campos por los que tiene que preguntar primero
  final bool unusedNumber; // tiene que avisar de una cifra sin usar
  const Case(this.prompt, this.type,
      {this.length,
      this.width,
      this.height,
      this.roofing,
      this.cladding,
      this.finish,
      this.variant,
      this.grade,
      this.parts = const {},
      this.liveLoad,
      this.profile,
      this.base,
      this.mount,
      this.slope,
      this.drop,
      this.obstacles = const [],
      this.pieces = const [],
      this.relations = const [],
      this.checks = const [],
      this.noChecks = false,
      this.ambiguities = const [],
      this.noAmbiguity = false,
      this.asks = const [],
      this.unusedNumber = false});
}

const joseba = 'Barandilla de balcon formada por 5 listones frontales de 20×50 mm horizontales, con llanta de 30×5 mm '
    'vertical en extremos y centro y 170 mm de llanta hacia el interior en parte superior e inferior. Tiene una altura '
    'exterior de 390 mm e interior de 685 mm para union por el interior de la fachada del balcon. Lleva a media altura '
    'entre las llantas, apolladas y soldadas longitudinal para poner tiestos.';

const cases = <Case>[
  // --- Texto de prueba de Joseba (barandilla de balcón sobre el peto) -----------
  Case(joseba, StructureType.barandilla, length: 3, height: 0.685, variant: 'sobre peto · tiestos'),
  // --- Secciones de perfil que no son medidas de la estructura ------------------
  Case('reja de ventana de 1200 x 1000 mm con cuadradillo de 12 mm', StructureType.valla, length: 1.2, height: 1.0),
  Case('reja para ventana de 900 x 1100 mm con barrotes de cuadradillo 14 mm', StructureType.valla, length: 0.9, height: 1.1),
  Case('altillo de 7 x 3,5 con vigas IPE 160 y pilares de tubo 100x100x5 a 2,6 m', StructureType.entreplanta,
      length: 7, width: 3.5, height: 2.6, parts: {'vigas': 'IPE 160', 'pilares': 'SHS 100x5'}),
  Case('cobertizo de 4 x 2,5 m con techo de chapa minionda, 2,2 m de alto', StructureType.marquesina,
      length: 4, width: 2.5, height: 2.2, roofing: 'chapa ondulada'),
  Case('marquesina a un agua de 8 x 4 m con calaminón TR4, 3 m de alto', StructureType.marquesina,
      length: 8, width: 4, height: 3, roofing: 'chapa grecada'),
  Case('barandilla de 6 m con montantes de tubo 40x40 y pasamanos de 50x30', StructureType.barandilla, length: 6),
  Case('cancela de 3 m de hueco y 1,8 m de alto con bastidor de tubo 60x40 y barrotes de 20x20', StructureType.cancela,
      length: 3, height: 1.8),
  Case('marquesina de 5 x 3 m con pilares de tubo 100x100x4', StructureType.marquesina,
      length: 5, width: 3, parts: {'pilares': 'SHS 100x4'}),
  Case('barandilla de 4 m de largo con barras horizontales de pletina 40x8', StructureType.barandilla,
      length: 4, variant: 'barras horizontales'),
  // --- Materiales de cubierta ------------------------------------------------
  Case('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada', StructureType.marquesina,
      length: 5.5, width: 5, height: 2.4, roofing: 'panel sándwich', finish: 'galvaniz'),
  Case('Tejavana de 6 x 4 con calaminón, 2,5 m de alto', StructureType.marquesina,
      length: 6, width: 4, height: 2.5, roofing: 'chapa grecada'),
  Case('cobertizo de 5 por 3 metros con techo de calamina para la leña', StructureType.marquesina,
      length: 5, width: 3, roofing: 'chapa ondulada'),
  Case('Pérgola de 4 x 3 m con policarbonato alveolar de 16 mm, lacada en blanco', StructureType.marquesina,
      length: 4, width: 3, roofing: 'policarbonato celular 16 mm', finish: 'lacad'),
  Case('porche de 6 x 3 m cubierto con policarbonato compacto de 6 mm', StructureType.marquesina,
      length: 6, width: 3, roofing: 'policarbonato compacto 6 mm'),
  Case('caseta de 4 x 3 m de 2,5 m de alto con cubierta de onduline', StructureType.nave,
      length: 4, width: 3, height: 2.5, roofing: 'placa asfáltica'),
  Case('marquesina de entrada de 3 x 1,5 m con cristal laminado', StructureType.marquesina,
      length: 3, width: 1.5, roofing: 'vidrio laminado'),
  Case('Nave de 30 x 15 m, 6 m al alero, pórticos cada 6 m, panel sándwich de 40 mm, en Vitoria', StructureType.nave,
      length: 30, width: 15, height: 6, roofing: 'panel sándwich 40 mm'),
  Case('nave agrícola de 20 m de luz y 40 de fondo, 7 m al alero, cubierta de fibrocemento', StructureType.nave,
      length: 40, width: 20, height: 7, roofing: 'fibrocemento'),
  Case('nave de 25 x 12, cubierta de chapa grecada y cerramiento de bloque de hormigón', StructureType.nave,
      length: 25, width: 12, roofing: 'chapa grecada', cladding: 'bloque'),
  Case('nave de 18 x 10 m con fachadas de panel sándwich y cubierta de chapa ondulada', StructureType.nave,
      length: 18, width: 10, roofing: 'chapa ondulada', cladding: 'panel sándwich'),
  Case('almacén de 20 x 10 cerrado con calaminón, 5 m de alto', StructureType.nave,
      length: 20, width: 10, height: 5, cladding: 'chapa grecada'),
  Case('pérgola fotovoltaica de 10 x 5 m para 4 coches', StructureType.marquesina,
      length: 10, width: 5, roofing: 'fotovoltaic'),
  Case('porche de 5 x 4 m con teja árabe', StructureType.marquesina, length: 5, width: 4, roofing: 'teja'),
  Case('pérgola bioclimática de lamas de 4 x 4 m', StructureType.marquesina, length: 4, width: 4, roofing: 'sin cubierta'),
  // --- Suelos -------------------------------------------------------------------
  Case('altillo de 8 x 4 m a 3 m de altura para almacén, suelo de tramex', StructureType.entreplanta,
      length: 8, width: 4, height: 3, roofing: 'tramex'),
  Case('entreplanta de 6 x 5 m con chapa lagrimada de 5 mm, a 2,8 m', StructureType.entreplanta,
      length: 6, width: 5, height: 2.8, roofing: 'lagrimada'),
  Case('altillo de 10 x 6 para oficina con forjado de chapa colaborante', StructureType.entreplanta,
      length: 10, width: 6, roofing: 'colaborante'),
  Case('altillo de 5 x 4 con suelo de tablero fenólico para trastero', StructureType.entreplanta,
      length: 5, width: 4, roofing: 'fenólico'),
  Case('altillo de 6 x 3 m con suelo de chapa estriada', StructureType.entreplanta,
      length: 6, width: 3, roofing: 'lagrimada'),
  Case('escalera de 3 m de altura con peldaños de chapa lagrimada', StructureType.escalera,
      height: 3, roofing: 'lagrimada'),
  Case('escalera recta de 2,8 m de alto y 90 cm de ancho, peldaño de rejilla', StructureType.escalera,
      height: 2.8, width: 0.9, roofing: 'tramex'),
  Case('pasarela de 12 m de largo y 1 m de ancho a 4 m de altura, suelo de tramex', StructureType.pasarela,
      length: 12, width: 1, height: 4, roofing: 'tramex'),
  // --- Rellenos -----------------------------------------------------------------
  Case('barandilla de 10 m con cristal laminado para terraza', StructureType.barandilla, length: 10, variant: 'vidrio'),
  Case('barandilla de 8 m de chapa perforada, 1,1 m de alto', StructureType.barandilla,
      length: 8, height: 1.1, variant: 'chapa perforada'),
  Case('barandilla de 12 m de largo con cables de inox', StructureType.barandilla, length: 12, variant: 'cables'),
  Case('barandilla de 6 m con barrotes de llanta, 1 m de alto', StructureType.barandilla,
      length: 6, height: 1, variant: 'barrotes'),
  // --- Perfiles ---------------------------------------------------------------------
  Case('pórtico para polipasto de 1000 kg de 4 m de luz con viga IPN', StructureType.portico,
      width: 4, parts: {'vigas': 'ipn'}),
  Case('nave de 20 x 10 m con pilares HEB 200 y correas de tubo', StructureType.nave,
      length: 20, width: 10, parts: {'pilares': 'HEB 200', 'correas': 'tubo'}),
  Case('escalera de 3 m de alto con zancas de UPN', StructureType.escalera, height: 3, parts: {'zancas': 'upn'}),
  Case('marquesina de 6 x 5 m, pilares de tubo cuadrado de 120 y vigas IPE', StructureType.marquesina,
      length: 6, width: 5, parts: {'vigas': 'ipe'}),
  // --- Acabados y aceros --------------------------------------------------------
  Case('cancela corredera de 4 m de hueco y 2 m de altura con barrotes, lacada en negro', StructureType.cancela,
      length: 4, height: 2, finish: 'lacad'),
  Case('valla de 30 m de largo y 2 m de alto con malla electrosoldada, galvanizada', StructureType.valla,
      length: 30, height: 2, finish: 'galvaniz'),
  Case('soporte para depósito de 5000 litros a 4 m de altura, en acero corten', StructureType.torre,
      height: 4, grade: 'corten'),
  Case('barandilla de inox 316 de 15 m', StructureType.barandilla, length: 15, grade: '316'),
  // --- Terreno y superficie de instalación ----------------------------------------
  Case('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto en terreno con pendiente del 8 %', StructureType.marquesina,
      length: 5.5, width: 5, height: 2.4, profile: 'pendiente', slope: 8),
  Case('valla de 20 m y 1,5 m de alto en una parcela con un desnivel de 1,2 m', StructureType.valla,
      length: 20, height: 1.5, profile: 'pendiente', drop: 1.2, base: 'terreno'),
  Case('valla escalonada de 15 m de largo y 2 m de alto en terreno con desnivel de 1,5 m', StructureType.valla,
      length: 15, height: 2, profile: 'pendiente', drop: 1.5),
  Case('barandilla de rampa de 8 m con pendiente del 6 %', StructureType.barandilla, length: 8, slope: 6),
  Case('nave de 20 x 10 m en ladera con 2 m de desnivel a lo ancho', StructureType.nave,
      length: 20, width: 10, profile: 'pendiente', drop: 2),
  Case('pérgola de 5 x 4 m en un jardín en bancales, 3 niveles con 40 cm de desnivel cada uno', StructureType.marquesina,
      length: 5, width: 4, profile: 'escalonado', drop: 0.8),
  Case('porche de 4 x 3 m con un escalón de 30 cm en el suelo', StructureType.marquesina,
      length: 4, width: 3, profile: 'escalon', drop: 0.3),
  Case('cancela corredera de 5 m de hueco y 2 m de alto en una calle con pendiente del 5 %', StructureType.cancela,
      length: 5, height: 2, slope: 5),
  Case('barandilla de 6 m anclada al canto del forjado de 25 cm', StructureType.barandilla,
      length: 6, base: 'forjado', mount: 'lateral'),
  Case('pérgola de 4 x 3 m adosada a la pared de ladrillo hueco de la vivienda', StructureType.marquesina,
      length: 4, width: 3, base: 'muro', mount: 'lateral'),
  Case('valla de 12 m y 1,5 m de alto sobre murete de 50 cm de bloque', StructureType.valla,
      length: 12, height: 1.5, base: 'muro', mount: 'coronacion'),
  Case('marquesina de 6 x 5 m sobre solera, hay una bajante a 3 m y una arqueta', StructureType.marquesina,
      length: 6, width: 5, base: 'solera', obstacles: ['bajante', 'arqueta']),
  Case('altillo de 6 x 4 m a 2,7 m sobre el forjado de la planta primera', StructureType.entreplanta,
      length: 6, width: 4, height: 2.7, base: 'forjado'),
  Case('valla de 40 m de malla de simple torsión de 2 m en terreno natural con postes hincados', StructureType.valla,
      length: 40, height: 2, base: 'terreno'),
  Case('pérgola de 3 x 3 sobre una tarima de madera en la terraza', StructureType.marquesina,
      length: 3, width: 3, base: 'madera'),
  Case('escalera para salvar un desnivel de 2,8 m', StructureType.escalera, height: 2.8, profile: ''),

  // --- Descripciones compuestas: piezas y relaciones ------------------------------
  Case('escalera en L con barandilla y rellano para subir 3,5 m', StructureType.escalera,
      height: 3.5, variant: 'en l', pieces: ['escalera', 'barandilla', 'meseta'], relations: ['meseta:parte de:escalera']),
  Case('altillo de 6 x 4 a 3 m con escalera de acceso y barandilla en el frente', StructureType.entreplanta,
      length: 6, width: 4, height: 3, pieces: ['altillo', 'escalera', 'barandilla'],
      relations: ['escalera:acceso:altillo', 'barandilla:lado:el frente']),
  Case('escalera recta de 2,6 m de alto con barandilla a ambos lados', StructureType.escalera,
      height: 2.6, variant: 'recta', relations: ['barandilla:lado:ambos lados']),
  Case('escalera en U de 5 m con barandilla solo en el lado libre', StructureType.escalera,
      height: 5, variant: 'en u', relations: ['barandilla:lado:lado libre']),
  Case('barandilla de 4,2 m y 1,10 m de alto sobre peto de 30 cm', StructureType.barandilla,
      length: 4.2, height: 1.4, relations: ['barandilla:sobre:peto']),
  Case('pasarela de 10 m entre dos naves con barandilla a ambos lados y escalera de acceso', StructureType.pasarela,
      length: 10, pieces: ['pasarela', 'barandilla', 'escalera'], relations: ['escalera:acceso:pasarela']),
  Case('plataforma de 4 x 3 a 2,5 m con escala de gato y barandilla perimetral', StructureType.entreplanta,
      length: 4, width: 3, height: 2.5, pieces: ['altillo', 'escala de gato', 'barandilla'],
      relations: ['barandilla:lado:todo el perímetro']),
  Case('escalera de caracol para subir 2,8 m a la azotea con barandilla de barrotes', StructureType.escalera,
      height: 2.8, variant: 'caracol', relations: ['escalera:acceso:azotea']),
  Case('porche de 5 x 3 m con barandilla en el frente', StructureType.marquesina,
      length: 5, width: 3, relations: ['barandilla:lado:el frente']),
  Case('escalera de 3 m con barandilla en el primer tramo', StructureType.escalera,
      height: 3, relations: ['barandilla:tramo:primer tramo']),
  Case('valla de 25 m de malla con una puerta peatonal y una cancela corredera de 4 m', StructureType.valla,
      length: 25, pieces: ['valla', 'puerta peatonal', 'cancela']),
  Case('barandilla de vidrio de 6 m anclada al canto del forjado', StructureType.barandilla,
      length: 6, variant: 'vidrio', relations: ['barandilla:sobre:forjado']),
  Case('altillo de 8 x 5 a 2,8 m para almacén con escalera en L y barandilla con rodapié', StructureType.entreplanta,
      length: 8, width: 5, height: 2.8, pieces: ['altillo', 'escalera', 'barandilla', 'rodapié']),
  Case('nave de 30 x 15 con entreplanta interior de 10 x 5', StructureType.nave, length: 30, width: 15, pieces: ['nave', 'altillo']),
  Case('escalera de acceso a la cubierta con aros de protección de 6 m', StructureType.escalera,
      pieces: ['escalera', 'aros de protección']),
  // --- Norma y geometría que deben saltar --------------------------------------------
  Case('escalera recta de 4 m de alto y 90 cm de ancho', StructureType.escalera, height: 4, width: 0.9, checks: ['§4.2.2']),
  Case('escalera recta de 2,7 m de alto y 60 cm de ancho', StructureType.escalera, height: 2.7, width: 0.6, checks: ['§4.2.2']),
  Case('barandilla de 6 m y 80 cm de alto', StructureType.barandilla, length: 6, height: 0.8, checks: ['§3.2.1']),
  Case('barandilla de 10 m con barrotes separados 15 cm', StructureType.barandilla, length: 10, checks: ['§3.2.3']),
  Case('Marquesina para 3 coches de 5 x 4 m y 2 m de alto', StructureType.marquesina,
      length: 5, width: 4, height: 2, checks: ['Geometría']),
  Case('valla de 20 m en 4 tramos de 6 m', StructureType.valla, length: 20, checks: ['Geometría']),
  Case('pasarela de 8 m y 50 cm de ancho a 3 m', StructureType.pasarela, length: 8, width: 0.5, height: 3, checks: ['RD 486']),
  Case('escala de gato de 6 m para subir al depósito', StructureType.escalera, height: 6, variant: 'escala de gato',
      checks: ['RD 486']),
  Case('altillo de 5 x 3 a 2 m con 150 kg/m2', StructureType.entreplanta, length: 5, width: 3, height: 2, checks: ['DB-SE-AE']),
  Case('cancela abatible de 6 m de hueco y 2 m de alto', StructureType.cancela, length: 6, height: 2, checks: ['Geometría']),
  Case('escalera recta de 2,8 m de alto y 1 m de ancho con barandilla', StructureType.escalera,
      height: 2.8, width: 1, noChecks: true),
  Case('barandilla de 8 m de 1,1 m de alto', StructureType.barandilla, length: 8, height: 1.1, noChecks: true),
  Case('marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto', StructureType.marquesina,
      length: 5.5, width: 5, height: 2.4, noChecks: true),
  // --- Forma de hablar: coloquial, dictado y unidades ----------------------------------
  Case('quiero un techito para el coche de unos 5 por 3 metros', StructureType.marquesina, length: 5, width: 3),
  Case('me hace falta un sitio para aparcar dos coches de 6 x 5', StructureType.marquesina, length: 6, width: 5),
  Case('necesito una nave para guardar el tractor de 15 por 10 y 5 de alto', StructureType.nave,
      length: 15, width: 10, height: 5),
  Case('una escalera para subir al altillo que esta a 3 metros', StructureType.escalera, height: 3),
  Case('hazme una barandilla para la terraza de doce metros', StructureType.barandilla, length: 12),
  Case('cerrar la parcela con valla de 50 m y 2 m de alto', StructureType.valla, length: 50, height: 2),
  Case('una puerta corredera para la entrada de la finca de 5 metros de hueco', StructureType.cancela, length: 5),
  Case('plataforma de trabajo de 3 x 2 a 1,5 m para la maquina', StructureType.entreplanta, length: 3, width: 2, height: 1.5),
  Case('estanteria de 6 m de largo y 3 m de alto con 4 niveles para cajas', StructureType.estanteria,
      length: 6, height: 3),
  Case('torre para deposito de 2000 litros a 3 m', StructureType.torre, height: 3),
  Case('poste para un cartel de 3 x 1 a 4 m de altura', StructureType.poste, height: 4),
  Case('portico con polipasto de 2 toneladas de 5 m de luz y 4 de alto', StructureType.portico, width: 5, height: 4),
  Case('pergola de 400 x 300 cm', StructureType.marquesina, length: 4, width: 3),
  Case('barandilla de 3500 mm de largo y 1100 mm de alto', StructureType.barandilla, length: 3.5, height: 1.1),
  Case('altillo de 6 por 4 metros a dos metros ochenta', StructureType.entreplanta, length: 6, width: 4),
  Case('escalera de tres metros de altura y un metro de ancho', StructureType.escalera, height: 3, width: 1),
  Case('nave de veinte por diez con seis metros al alero', StructureType.nave, length: 20, width: 10, height: 6),
  Case('marquesina de 7x5 panel sandwich galvanizada en Burgos', StructureType.marquesina,
      length: 7, width: 5, roofing: 'panel sándwich', finish: 'galvaniz'),
  Case('cobertizo para lena de 3 x 2 con chapa', StructureType.marquesina, length: 3, width: 2),
  Case('porche de entrada de 4 x 2,5 adosado a la fachada', StructureType.marquesina, length: 4, width: 2.5, base: 'muro'),
  Case('reja de 1,2 x 1 m para la ventana del baño', StructureType.valla, length: 1.2, height: 1),
  Case('pasarela peatonal de 15 m sobre el arroyo de 1,2 m de ancho', StructureType.pasarela, length: 15, width: 1.2),
  Case('cercha para cubrir 12 m de luz', StructureType.cercha, width: 12),
  Case('valla de simple torsion de 100 metros', StructureType.valla, length: 100),
  Case('marquesina a un agua de 6 x 3, la parte alta a 3 y la baja a 2,5', StructureType.marquesina,
      length: 6, width: 3, height: 3),
  Case('entreplanta de 12 x 6 a 3,2 m para oficina con 300 kg/m2', StructureType.entreplanta,
      length: 12, width: 6, height: 3.2, liveLoad: 3),
  Case('nave de 24 m de luz y 60 de fondo, 9 m al alero, en Teruel', StructureType.nave, length: 60, width: 24, height: 9),
  Case('almacen de 15 x 8 m con cubierta de chapa ondulada y 4,5 m de alto', StructureType.nave,
      length: 15, width: 8, height: 4.5, roofing: 'chapa ondulada'),
  Case('marquesina de gasolinera de 20 x 10 a 5 m', StructureType.marquesina, length: 20, width: 10, height: 5),
  Case('pergola de aluminio de 4 x 3 con lamas', StructureType.marquesina, length: 4, width: 3, grade: 'aluminio'),
  Case('barandilla de acero inoxidable 304 de 7 m para la escalera', StructureType.barandilla, length: 7, grade: '304'),
  Case('escalera exterior galvanizada de 3,2 m de alto', StructureType.escalera, height: 3.2, finish: 'galvaniz'),
  Case('cancela de dos hojas de 3,5 m de hueco y 1,8 de alto lacada en verde', StructureType.cancela,
      length: 3.5, height: 1.8, finish: 'lacad'),
  Case('valla de chapa de 10 m y 2 m de alto', StructureType.valla, length: 10, height: 2, variant: 'chapa'),
  Case('barandilla de cables de 9 m', StructureType.barandilla, length: 9, variant: 'cables'),
  Case('escalera de zanca central de 2,9 m', StructureType.escalera, height: 2.9, variant: 'zanca central'),
  Case('escalera de caracol de 3 m de alto', StructureType.escalera, height: 3, variant: 'caracol'),
  Case('pasamanos a pared de 5 m para la escalera del portal', StructureType.barandilla, length: 5, variant: 'pasamanos a pared'),
  Case('altillo de 4 x 4 con suelo de chapa lagrimada a 2,6 m', StructureType.entreplanta,
      length: 4, width: 4, height: 2.6, roofing: 'lagrimada'),
  Case('pasarela de mantenimiento de 20 m con rejilla tramex a 6 m de altura', StructureType.pasarela,
      length: 20, height: 6, roofing: 'tramex'),
  Case('nave ganadera de 40 x 20 con panel sandwich de 30 mm', StructureType.nave,
      length: 40, width: 20, roofing: 'panel sándwich'),
  Case('tejadillo de 2 x 1 sobre la puerta de entrada con policarbonato', StructureType.marquesina,
      length: 2, width: 1, roofing: 'policarbonato'),
  Case('marquesina para placas solares de 15 x 5 m', StructureType.marquesina, length: 15, width: 5, roofing: 'fotovoltaic'),
  Case('nave de 20 x 12 con pilares HEB 240 y vigas IPE 300', StructureType.nave,
      length: 20, width: 12, parts: {'pilares': 'HEB 240', 'vigas': 'IPE 300'}),
  Case('estanteria para palets de 12 m con 5 niveles', StructureType.estanteria, length: 12),
  Case('soporte para aire acondicionado en la cubierta de 2 x 1', StructureType.torre),
  Case('valla de 30 m en terreno con pendiente del 10 %', StructureType.valla, length: 30, slope: 10),
  Case('barandilla de 5 m sobre murete de 40 cm', StructureType.barandilla, length: 5, relations: ['barandilla:sobre:murete']),
  Case('marquesina de 6 x 4 m en Valencia adosada a la nave', StructureType.marquesina, length: 6, width: 4),
  Case('pergola de 5 x 5 en el jardin sobre solera de hormigon', StructureType.marquesina, length: 5, width: 5, base: 'solera'),
  Case('escalera de 3,6 m en L con meseta de 1 x 1', StructureType.escalera, height: 3.6, variant: 'en l'),
  Case('altillo para oficina de 9 x 4 a 2,7 m con forjado de chapa colaborante', StructureType.entreplanta,
      length: 9, width: 4, height: 2.7, roofing: 'colaborante'),
  Case('nave de 25 x 15 m, 7 m al alero, cumbrera a 9 m, chapa grecada, en Zaragoza', StructureType.nave,
      length: 25, width: 15, height: 7, roofing: 'chapa grecada'),
  Case('porche de 6 x 3 con cubierta de teja', StructureType.marquesina, length: 6, width: 3, roofing: 'teja'),
  Case('cancela corredera de 6 m de hueco motorizada', StructureType.cancela, length: 6),
  Case('valla de 15 m de barrotes de 1,5 m de alto sobre murete', StructureType.valla, length: 15, height: 1.5,
      base: 'muro'),
  Case('caseta de obra de 6 x 2,4 m y 2,6 m de alto', StructureType.nave, length: 6, width: 2.4, height: 2.6),
  Case('escalera de emergencia exterior de 9 m de altura en U', StructureType.escalera, height: 9, variant: 'en u'),
  Case('pasarela entre dos edificios de 6 m de largo y 1,2 de ancho', StructureType.pasarela, length: 6, width: 1.2),
  Case('valla metálica de 2 m de alto para el colegio, 80 metros', StructureType.valla, height: 2, length: 80),
  Case('marquesina de parada de autobus de 4 x 1,5 con vidrio', StructureType.marquesina,
      length: 4, width: 1.5, roofing: 'vidrio'),
  Case('altillo de 3 x 2,5 para trastero a 2,4 m con suelo de tablero', StructureType.entreplanta,
      length: 3, width: 2.5, height: 2.4),
  Case('barandilla perimetral de 30 m para la azotea de 1,1 m', StructureType.barandilla, length: 30),
  Case('porche de madera y acero de 5 x 4 con policarbonato bronce', StructureType.marquesina,
      length: 5, width: 4, roofing: 'policarbonato'),
  // --- Prontuario completo: cualquier serie por su nombre (v4.3.0-n) -----------------
  Case('nave de 24 x 12 m con pilares HEA 240 y dinteles IPE 330', StructureType.nave,
      length: 24, width: 12, parts: {'pilares': 'HEA 240', 'vigas': 'IPE 330'}),
  Case('altillo de 6 x 4 con vigas HEM 160 y pilares HEB 140', StructureType.entreplanta,
      length: 6, width: 4, parts: {'vigas': 'HEM 160', 'pilares': 'HEB 140'}),
  Case('pórtico para polipasto de 2 t de 5 m de luz con viga IPN 240', StructureType.portico,
      width: 5, parts: {'vigas': 'IPN 240'}),
  Case('escalera de 3 m de alto con zancas de UPE 180', StructureType.escalera, height: 3, parts: {'zancas': 'UPE 180'}),
  Case('nave de 30 x 15 m con correas Z 200x70x20x2,5', StructureType.nave,
      length: 30, width: 15, parts: {'correas': 'Z 200x70x20x2.5'}),
  Case('nave de 20 x 10 m con correas C 160', StructureType.nave, length: 20, width: 10, parts: {'correas': 'C 160x*'}),
  Case('marquesina de 6 x 3 con correas de omega 40x40x1,5', StructureType.marquesina,
      length: 6, width: 3, parts: {'correas': 'Omega 40x40x1.5'}),
  Case('nave de 20 x 10 con tirantes de redondo 22 y pilares HEA 200', StructureType.nave,
      length: 20, width: 10, parts: {'arriostramiento': 'R22', 'pilares': 'HEA 200'}),
  Case('altillo de 5 x 4 con pilares de tubo 120x120x8 y vigas UPE 200', StructureType.entreplanta,
      length: 5, width: 4, parts: {'pilares': 'SHS 120x8', 'vigas': 'UPE 200'}),
  Case('pasarela de 8 m con vigas de angular 100x50x8', StructureType.pasarela,
      length: 8, parts: {'vigas': 'L 100x50x8'}),
  Case('pérgola de 4 x 3 m con vigas de tubo 140x80x4', StructureType.marquesina,
      length: 4, width: 3, parts: {'vigas': 'RHS 140x80x4'}),
  Case('nave de 20 x 10 con pilares de IPB 200', StructureType.nave, length: 20, width: 10, parts: {'pilares': 'HEB 200'}),
  Case('altillo de 4 x 3 con vigas de doble te 160', StructureType.entreplanta,
      length: 4, width: 3, parts: {'vigas': 'IPE 160'}),
  // --- Prontuario ampliado (v4.3.0-o): variantes, británicas, americanas, conformados y regionalismos
  Case('pérgola de 5 x 4 m con vigas IPE A 200 y pilares HEAA 160', StructureType.marquesina,
      length: 5, width: 4, parts: {'vigas': 'IPE A 200', 'pilares': 'HEAA 160'}),
  Case('marquesina de 8 x 5 con pilares de tubo 80x80 y vigas IPE O 300', StructureType.marquesina,
      length: 8, width: 5, parts: {'pilares': 'SHS 80x*', 'vigas': 'IPE O 300'}),
  Case('nave de 40 x 20 m con pilares HD 400x216 y dinteles IPE 750x147', StructureType.nave,
      length: 40, width: 20, parts: {'pilares': 'HD 400x216', 'vigas': 'IPE 750x147'}),
  Case('nave de 30 x 15 m con pilares UC 203x203x46 y vigas UB 305x165x40', StructureType.nave,
      length: 30, width: 15, parts: {'pilares': 'UC 203x203x46', 'vigas': 'UB 305x165x40'}),
  Case('altillo de 6 x 4 con vigas IPR 10x22 y pilares W 8x31', StructureType.entreplanta,
      length: 6, width: 4, parts: {'vigas': 'W 10x22', 'pilares': 'W 8x31'}),
  Case('nave de 30 x 15 m con correas sigma 200x70x20x2', StructureType.nave,
      length: 30, width: 15, parts: {'correas': 'Sigma 200x70x20x2'}),
  Case('marquesina de 6 x 4 con correas de montén y pilares de PTR 100x100x4', StructureType.marquesina,
      length: 6, width: 4, parts: {'correas': 'c', 'pilares': 'SHS 100x4'}),
  Case('escalera de 3 m de alto con zancas UAP 200', StructureType.escalera, height: 3, parts: {'zancas': 'UAP 200'}),
  Case('barandilla de 6 m con pasamanos de tubo de 1 1/2 pulgadas', StructureType.barandilla,
      length: 6, parts: {'barandilla': 'CHS 48.3x3.25'}),
  Case('valla de 20 m con postes de tubo redondo 48x3', StructureType.valla, length: 20, parts: {'pilares': 'CHS 48.3x3'}),
  Case('estantería de 3 m con pilares de tubo 30x30x1,2', StructureType.estanteria, parts: {'pilares': 'SHS 30x1.2'}),
  Case('pasarela de 6 m con vigas UPN 60 y pasamanos de caño de 2 pulgadas', StructureType.pasarela,
      length: 6, parts: {'vigas': 'UPN 60', 'barandilla': 'CHS 60.3x3.65'}),
  Case('nave de 20 x 10 con tirantes de fierro redondo 36 y pilares HEB 500', StructureType.nave,
      length: 20, width: 10, parts: {'arriostramiento': 'R36', 'pilares': 'HEB 500'}),
  Case('marquesina de 5 x 3 con vigas de U plegada 100x50x3', StructureType.marquesina,
      length: 5, width: 3, parts: {'vigas': 'U plegada 100x50x3'}),
  Case('nave de 20 x 10 m con arriostramiento de angular 150x100x10 y correas Z 250', StructureType.nave,
      length: 20, width: 10, parts: {'arriostramiento': 'L 150x100x10', 'correas': 'Z 250x*'}),
  // en una pasarela la «luz» es el largo que salva, no el ancho de paso
  Case('pasarela de 25 m de luz', StructureType.pasarela, length: 25),
  Case('pasarela de 12 m de luz y 1,5 de ancho', StructureType.pasarela, length: 12, width: 1.5),
  Case('nave de 12 m de luz y 30 de largo', StructureType.nave, length: 30, width: 12),
  // --- Aceros y aleaciones ----------------------------------------------------------
  Case('nave de 40 x 20 m en S460', StructureType.nave, length: 40, width: 20, grade: 's460'),
  Case('pasarela de 15 m en acero S420M', StructureType.pasarela, length: 15, grade: 's420'),
  Case('barandilla de 8 m en inox 316L', StructureType.barandilla, length: 8, grade: '1.4404'),
  Case('barandilla de 6 m de inox dúplex para el puerto', StructureType.barandilla, length: 6, grade: 'dúplex'),
  Case('pérgola de aluminio 6063 de 4 x 3', StructureType.marquesina, length: 4, width: 3, grade: '6063'),
  Case('marquesina de 5 x 3 con tubo S355J2H', StructureType.marquesina, length: 5, width: 3, grade: 's355j2h'),
  Case('nave de 20 x 12 con correas Z en S350GD', StructureType.nave, length: 20, width: 12, grade: 's350gd'),
  Case('escalera de 3 m de alto en acero St 37', StructureType.escalera, height: 3, grade: 's235'),
  Case('barandilla de 5 m en AISI 304', StructureType.barandilla, length: 5, grade: '1.4301'),
  // --- Sin nombrar la estructura: lo decide el embedding del oficio ------------------
  Case('algo para que no se mojen las motos en el patio', StructureType.marquesina),
  Case('para que no se caigan los niños del balcón', StructureType.barandilla),
  Case('cruzar el arroyo de la finca andando', StructureType.pasarela),
  Case('guardar palés de 800 kg en tres niveles', StructureType.estanteria),
  Case('levantar el motor del coche en el taller', StructureType.portico),
  Case('cerrar la finca para que no entren los jabalíes', StructureType.valla),
  Case('que los peatones pasen por encima de la carretera', StructureType.pasarela),
  Case('resguardar la leña del invierno', StructureType.marquesina),
  Case('protección en el borde de la azotea', StructureType.barandilla),
  Case('cubrir 20 m sin pilares en medio con triangulación', StructureType.cercha),
  Case('que no entren ladrones por la ventana del bajo', StructureType.valla),
  Case('un sitio cerrado y grande para las vacas', StructureType.nave),
  Case('cubrir la terraza del bar para los clientes', StructureType.marquesina),
  Case('colgar un polipasto en el taller', StructureType.portico),
  Case('barandilla de 4 m con barrotes de cuadradillo macizo de 14', StructureType.barandilla, length: 4),
  Case('reja de 900 x 900 mm con cuadradillo de 16 mm', StructureType.valla, length: 0.9, height: 0.9),
  Case('torre de 6 m para antena', StructureType.torre, height: 6),
  Case('poste de 8 m para bandera', StructureType.poste, height: 8),
  // --- Flujo de lectura: ambigüedades, contradicciones, unidades y dudas ------
  Case('marquesina de 5 x 3 m y 3 m de alto, aunque la quiero de 2,5 m de alto', StructureType.marquesina,
      length: 5, width: 3, height: 2.5, ambiguities: ['autocorreccion:height']),
  Case('barandilla de 6 m de largo y 1 m de alto, perdón, de 1,10 m de alto', StructureType.barandilla,
      length: 6, height: 1.1, ambiguities: ['autocorreccion:height']),
  Case('nave de 20 m de luz y 40 de fondo, 6 m al alero, y que tenga 7 m de alto para el camión', StructureType.nave,
      length: 40, width: 20, ambiguities: ['contradiccion:height'], asks: ['height']),
  Case('marquesina de 5 x 3 m y 3 m de alto, que tenga 2,5 m de alto', StructureType.marquesina,
      length: 5, width: 3, ambiguities: ['contradiccion:height'], asks: ['height']),
  Case('barandilla de 90 de alto y 6 m de largo', StructureType.barandilla,
      length: 6, height: 0.9, ambiguities: ['unidad:height'], asks: ['height']),
  Case('escalera para subir al altillo de 3 m, 7 de ancho', StructureType.escalera,
      height: 3, width: 0.7, ambiguities: ['unidad:width'], asks: ['width']),
  Case('altillo de 6 x 4 a 2.800 mm para almacén', StructureType.entreplanta,
      length: 6, width: 4, height: 2.8, ambiguities: ['unidad:height']),
  Case('marquesina de 5 x 3 de 25 m de alto', StructureType.marquesina,
      length: 5, width: 3, ambiguities: ['unidad:height'], asks: ['height']),
  Case('valla de 2 m de alto para cerrar la parcela, 45 metros', StructureType.valla,
      length: 45, height: 2, noAmbiguity: true),
  Case('nave de 20 m de luz y 40 de fondo, pórticos cada 5 m, 7 m al alero y 12 de algo', StructureType.nave,
      length: 40, width: 20, height: 7, unusedNumber: true),
  Case('pasarela de 12 m de luz y 1,5 de ancho, a 4 m de altura', StructureType.pasarela,
      length: 12, width: 1.5, height: 4, noAmbiguity: true),
  Case('escalera de 3 m de alto con barandilla de 1 m de alto', StructureType.escalera,
      height: 3, pieces: ['barandilla'], noAmbiguity: true),
  Case('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada en Burgos',
      StructureType.marquesina, length: 5.5, width: 5, height: 2.4, noAmbiguity: true),
  Case('nave de 25 x 12, 6 m al alero y cumbrera a 8, chapa grecada', StructureType.nave,
      length: 25, width: 12, height: 6, noAmbiguity: true),
  Case('pérgola de 4 por 3, la parte alta a 2,7 y la baja a 2,3, con policarbonato', StructureType.marquesina,
      length: 4, width: 3, height: 2.7, noAmbiguity: true),
  Case('cancela corredera de 4 m de hueco y 180 de alto', StructureType.cancela,
      length: 4, height: 1.8, ambiguities: ['unidad:height']),
  Case('altillo de 5 x 4 a 3 m del suelo, mejor dicho a 2,8 m del suelo, para oficina', StructureType.entreplanta,
      length: 5, width: 4, height: 2.8, ambiguities: ['autocorreccion:height']),
];

/// Puntúa la ficha [u] frente a lo esperado en [c]: (aciertos, datos, fallos).
(int, int, List<String>) score(Case c, Understanding u) {
  var ok = 0, total = 0;
  final fails = <String>[];
  void check(String what, bool good, Object got) {
    total++;
    if (good) {
      ok++;
    } else {
      fails.add('«${c.prompt}» → $what: $got');
    }
  }

  bool near(double a, double b) => (a - b).abs() < 0.01;
  final s = u.spec;
  check('tipo', u.type == c.type, u.type.name);
  if (c.length != null) check('largo', near(s.length, c.length!), s.length);
  if (c.width != null) check('ancho', near(s.width, c.width!), s.width);
  if (c.height != null) check('alto', near(s.height, c.height!), s.height);
  if (c.roofing != null) check('cubierta', s.roofing.contains(c.roofing!), s.roofing);
  if (c.cladding != null) check('cerramiento', s.cladding.contains(c.cladding!), s.cladding);
  if (c.finish != null) check('acabado', s.finish.toLowerCase().contains(c.finish!), s.finish);
  if (c.variant != null) check('variante', s.variant.contains(c.variant!), s.variant);
  if (c.grade != null) check('acero', s.grade.name.toLowerCase().contains(c.grade!), s.grade.name);
  c.parts.forEach((k, v) => check('perfil $k', (s.parts[k] ?? '').toLowerCase() == v.toLowerCase(), s.parts));
  final st = s.site;
  if (c.profile != null) check('terreno', st.profile == c.profile, st.profile);
  if (c.slope != null) check('pendiente del terreno', near(st.slopePct, c.slope!), st.slopePct);
  if (c.drop != null) check('desnivel', near(st.drop, c.drop!), st.drop);
  if (c.base != null) check('soporte', st.base == c.base, st.base);
  if (c.mount != null) check('fijación', st.mount == c.mount, st.mount);
  final comp = u.composition;
  for (final p in c.pieces) {
    check('pieza $p', comp.pieces.any((x) => x.kind == p), comp.pieces.map((x) => x.kind).toList());
  }
  for (final r in c.relations) {
    final [piece, kind, target] = r.split(':');
    check('relación $r', comp.relations.any((x) => x.piece == piece && x.kind == kind && x.target == target),
        comp.relations.map((x) => '${x.piece}:${x.kind}:${x.target}').toList());
  }
  for (final k in c.checks) {
    check('comprobación $k', u.checks.any((x) => x.rule.contains(k)), u.checks.map((x) => x.rule).toList());
  }
  if (c.noChecks) check('sin avisos de norma', u.checks.isEmpty, u.checks.map((x) => x.text).toList());
  final amb = u.flow.ambiguities.map((a) => a.id).toList();
  for (final a in c.ambiguities) {
    check('ambigüedad $a', amb.contains(a), amb);
  }
  if (c.noAmbiguity) check('sin ambigüedades', amb.isEmpty && u.flow.unused.isEmpty, [...amb, ...u.flow.unused]);
  for (final f in c.asks) {
    check('pregunta primero por $f', u.questions.isNotEmpty && u.questions.first.field == f,
        u.questions.map((q) => q.field).toList());
  }
  if (c.unusedNumber) check('cifra sin usar', u.flow.unused.isNotEmpty, u.flow.unused);
  for (final o in c.obstacles) {
    check('obstáculo $o', st.obstacles.any((x) => x.kind == o), st.obstacles.map((x) => x.kind).toList());
  }
  return (ok, total, fails);
}

void main() {
  test('banco de comprensión por reglas', () {
    var ok = 0, total = 0;
    final fails = <String>[];
    for (final c in cases) {
      final (o, t, f) = score(c, understand(c.prompt));
      ok += o;
      total += t;
      fails.addAll(f);
    }
    // ignore: avoid_print
    print('Comprensión por reglas: ${cases.length} descripciones, $ok / $total datos '
        '(${(100 * ok / total).toStringAsFixed(1)} %)\n${fails.join('\n')}');
    expect(cases.length, greaterThanOrEqualTo(228));
    // v4.3.0-c daba 92,8 % en este banco; con el catálogo y las secciones de perfil, 100 %.
    // v4.3.0-n: prontuario completo, aceros nuevos y descripciones sin nombre de estructura (embedding del oficio).
    // v4.3.0-o: prontuario ampliado (variantes IPE/HE, UB/UC/W, sigma, pulgadas, regionalismos de América).
    // v4.4.0-a: flujo de lectura en 7 pasos (contradicciones, autocorrecciones, unidades, dudas y verificación).
    expect(ok / total, greaterThanOrEqualTo(0.97));
  });
}
