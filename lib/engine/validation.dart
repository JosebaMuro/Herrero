// Comprobación de la ficha contra la norma y la geometría antes de aceptarla:
// alturas de protección, anchos de paso, tramos de escalera, huecos y que las
// medidas cuadren entre sí. Cada fallo trae una pregunta con arreglos que se
// aplican a la ficha con un toque. Resúmenes propios de la norma, orientativos.
import 'dart:math' as math;

import 'comprehension_aids.dart';
import 'composition.dart';
import 'model.dart' hide Check;
import 'parser.dart' show normalize;

/// Arreglo propuesto: etiqueta del botón, campo de la ficha y valor.
typedef Fix = (String label, String field, Object value);

/// Resultado de una comprobación que no se cumple.
class SpecCheck {
  final String rule; // de dónde sale (CTE DB-SUA 1, geometría…)
  final String text; // qué no cuadra, en forma de pregunta
  final bool blocking; // no cumple la norma o las medidas no pueden ser
  final List<Fix> fixes;
  const SpecCheck(this.rule, this.text, {this.blocking = false, this.fixes = const []});

  @override
  String toString() => '${blocking ? '✗' : '!'} $rule: $text';
}

String _f(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2).replaceAll('.', ',');

/// Altura de caída que dice el texto («a 7 m del suelo», «balcón de un 3.º»).
double? _fallHeight(String t) {
  final m = RegExp(r'(?:caida|desnivel|altura de caida|vacio) de (\d+(?:\.\d+)?)\s*m|a (\d+(?:\.\d+)?)\s*m (?:del suelo|de altura sobre)')
      .firstMatch(t);
  if (m != null) return double.parse(m[1] ?? m[2]!);
  final floor = RegExp(r'(?:planta|piso)\s*(\d+)|(\d+)\s*(?:o|º|ª)?\s*(?:planta|piso)|(primer|segundo|tercer|cuarto|quinto) (?:piso|planta)')
      .firstMatch(t);
  if (floor == null) return null;
  const words = {'primer': 1, 'segundo': 2, 'tercer': 3, 'cuarto': 4, 'quinto': 5};
  final n = int.tryParse(floor[1] ?? floor[2] ?? '') ?? words[floor[3]] ?? 0;
  return n * 3.0;
}

/// Comprueba la ficha. [prompt] es el texto original, [comp] sus piezas y
/// [facts] las cifras leídas por reglas.
List<SpecCheck> validateSpec(StructureSpec s,
    {String prompt = '', Composition comp = Composition.empty, List<Fact> facts = const []}) {
  final t = normalize(prompt);
  final out = <SpecCheck>[];
  final v = s.variant;
  final form = v.split(' · ').first.trim();

  // --- Medidas que no pueden ser ----------------------------------------------
  for (final (field, name, value) in [('length', 'largo', s.length), ('width', 'ancho', s.width), ('height', 'alto', s.height)]) {
    if (value < 0 || value > 200) {
      out.add(SpecCheck('Geometría', 'El $name de ${_f(value)} m no es posible: ¿qué medida es?', blocking: true));
    } else if (value > 0 && value < 0.05 && !(field == 'width' && s.type == StructureType.barandilla)) {
      out.add(SpecCheck('Geometría', 'El $name de ${_f(value)} m es muy pequeño: ¿estaba en centímetros o milímetros?',
          blocking: true, fixes: [('${_f(value * 100)} m', field, value * 100), ('${_f(value * 1000)} m', field, value * 1000)]));
    }
  }

  // --- Barandillas: altura de protección (CTE DB-SUA 1 §3.2.1) -----------------
  final railed = s.type == StructureType.barandilla;
  if (railed && form != 'pasamanos a pared') {
    final fall = _fallHeight(t);
    final need = fall != null && fall >= 6 ? 1.10 : 0.90;
    final onParapet = v.contains('sobre peto') || comp.of('barandilla').any((r) => r.kind == 'sobre' && r.target == 'peto');
    final peto = comp.of('barandilla').where((r) => r.target == 'peto' && r.detail.isNotEmpty).firstOrNull;
    double? petoH;
    if (peto != null) {
      final n = double.tryParse(peto.detail.split(' ').first.replaceAll(',', '.'));
      if (n != null) petoH = peto.detail.endsWith('cm') ? n / 100 : peto.detail.endsWith('mm') ? n / 1000 : n;
    }
    // sobre peto, la altura de la ficha ya es la de la cara interior (peto incluido)
    final total = s.height;
    if (s.height > 0 && total < need - 1e-6) {
      final extra = onParapet ? ' por dentro (con el peto${petoH == null ? '' : ' de ${_f(petoH)} m'})' : '';
      out.add(SpecCheck(
        'CTE DB-SUA 1 §3.2.1',
        'La barandilla queda a ${_f(total)} m$extra y la norma pide al menos ${_f(need)} m '
            '${need > 1 ? 'con más de 6 m de caída' : 'con caída de hasta 6 m'}. ¿Se sube?',
        // sobre el peto protege también el peto: se avisa sin parar
        blocking: !onParapet,
        fixes: [
          ('Subir a ${_f(need)} m', 'height', need),
          if (need < 1.1) ('Subir a 1,10 m (más de 6 m de caída)', 'height', 1.1),
        ],
      ));
    } else if (fall == null && total >= 0.9 && total < 1.1 && RegExp(r'balcon|terraza|azotea|mirador').hasMatch(t) &&
        RegExp(r'(?:planta|piso)\s*\d|(?:tercer|cuarto|quinto|sexto)').hasMatch(t)) {
      out.add(SpecCheck('CTE DB-SUA 1 §3.2.1',
          'Si la caída supera los 6 m (a partir de un 3.º piso, más o menos) la barandilla tiene que medir 1,10 m. ¿Es el caso?',
          fixes: [('Sí, a 1,10 m', 'height', 1.1)]));
    }
    if (s.height > 1.6 && !onParapet) {
      out.add(SpecCheck('Geometría', 'Una barandilla de ${_f(s.height)} m es más alta de lo habitual: ¿es una valla o un cerramiento?',
          fixes: [('Es una valla', 'type', StructureType.valla), ('Dejar a 1,10 m', 'height', 1.1)]));
    }
  }

  // --- Escaleras (CTE DB-SUA 1 §4.2) --------------------------------------------
  if (s.type == StructureType.escalera) {
    final ladder = form == 'escala de gato';
    final spiral = form == 'caracol';
    if (ladder) {
      if (s.height > 4 && !RegExp(r'aros|jaula|linea de vida|anticaidas').hasMatch(t)) {
        out.add(SpecCheck('RD 486/1997 anexo I §9',
            'Una escala fija de más de 4 m necesita protección circundante (aros) o línea de vida. Se calcularán con aros.'));
      }
      if (s.width > 0 && (s.width < 0.4 || s.width > 0.8)) {
        out.add(SpecCheck('RD 486/1997 anexo I §9', 'El ancho entre largueros (${_f(s.width)} m) debe estar entre 0,40 y 0,80 m.',
            fixes: [('0,45 m', 'width', 0.45)]));
      }
    } else {
      final minW = spiral ? 0.7 : (RegExp(r'vivienda|casa|chalet|domestic|privad').hasMatch(t) ? 0.8 : 1.0);
      if (s.width > 0 && s.width < (spiral ? 0.7 : 0.8) - 1e-6) {
        out.add(SpecCheck(
          'CTE DB-SUA 1 §4.2.2',
          '${spiral ? 'El ancho de paso de la de caracol' : 'El ancho de paso'} (${_f(s.width)} m) es menor que el mínimo '
              '(${_f(spiral ? 0.7 : 0.8)} m en uso restringido). ¿Se ensancha?',
          blocking: !spiral || s.width < 0.6,
          fixes: [('Ancho ${_f(spiral ? 0.7 : 0.8)} m', 'width', spiral ? 0.7 : 0.8), if (!spiral) ('Ancho 1 m', 'width', 1.0)],
        ));
      } else if (s.width > 0 && s.width < minW - 1e-6 && !spiral) {
        out.add(SpecCheck('CTE DB-SUA 1 §4.2.2',
            'Para uso general (no vivienda) el ancho mínimo es 1,00 m; tiene ${_f(s.width)} m. ¿Es de uso restringido?',
            fixes: [('Ancho 1 m', 'width', 1.0)]));
      }
      if (!spiral && form != 'en l' && form != 'en u' && s.height > 3.2 + 1e-6) {
        out.add(SpecCheck(
          'CTE DB-SUA 1 §4.2.2',
          'Un solo tramo puede salvar como mucho 3,20 m y la escalera sube ${_f(s.height)} m: necesita una meseta intermedia. '
              '¿Qué forma lleva?',
          blocking: true,
          fixes: [('En L (meseta de giro)', 'variant', 'en l'), ('En U (ida y vuelta)', 'variant', 'en u')],
        ));
      }
      if (!spiral && s.width >= 1.2 && !RegExp(r'ambos lados|dos lados|doble pasamanos').hasMatch(t) &&
          !comp.of('barandilla').any((r) => r.target == 'ambos lados')) {
        out.add(SpecCheck('CTE DB-SUA 1 §4.2.4',
            'Con ${_f(s.width)} m de ancho el pasamanos tiene que ir a ambos lados. Se tendrá en cuenta.'));
      }
    }
    if (s.height <= 0) {
      out.add(SpecCheck('Geometría', 'Falta la altura que salva la escalera.', blocking: true));
    }
  }

  // --- Pasarelas y altillos -------------------------------------------------------
  if (s.type == StructureType.pasarela && s.width > 0 && s.width < 0.6 - 1e-6) {
    out.add(SpecCheck('RD 486/1997 anexo I §3', 'Una pasarela debe tener al menos 0,60 m de ancho útil; tiene ${_f(s.width)} m.',
        blocking: true, fixes: [('0,80 m', 'width', 0.8), ('1 m', 'width', 1.0)]));
  }
  if (s.type == StructureType.entreplanta) {
    if (s.height > 0 && s.height < 2.2 - 1e-6) {
      out.add(SpecCheck('CTE DB-SUA 2 / RD 486/1997',
          'Bajo el altillo quedan ${_f(s.height)} m libres; para estar o pasar debajo hacen falta al menos 2,20 m '
              '(2,50 m en lugares de trabajo). ¿Se sube?',
          fixes: [('2,50 m', 'height', 2.5), ('Está bien así', 'note', 'solo almacenaje debajo')]));
    }
    if (s.liveLoad > 0 && s.liveLoad < 2 - 1e-6) {
      out.add(SpecCheck('CTE DB-SE-AE tabla 3.1', 'La sobrecarga de ${_f(s.liveLoad * 100)} kg/m² es menor que la mínima de uso '
          '(200 kg/m² en zonas privadas).', blocking: true, fixes: [('200 kg/m²', 'liveLoad', 200.0), ('300 kg/m²', 'liveLoad', 300.0)]));
    }
  }

  // --- Marquesinas para coches: gálibo y plazas ------------------------------------
  if (s.type == StructureType.marquesina) {
    final cars = RegExp(r'(\d+|dos|tres|cuatro|cinco|seis)\s+(?:coches|vehiculos|plazas|turismos|furgonetas)').firstMatch(t);
    if (cars != null) {
      const w = {'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6};
      final n = int.tryParse(cars[1]!) ?? w[cars[1]] ?? 1;
      final front = math.max(s.length, s.width), depth = math.min(s.length, s.width);
      if (front > 0 && front < n * 2.3 - 1e-6) {
        out.add(SpecCheck('Geometría', 'Para $n plazas hacen falta unos ${_f(n * 2.5)} m de frente (2,30–2,50 m por coche) y hay '
            '${_f(front)} m. ¿Se amplía?', fixes: [('Largo ${_f(n * 2.5)} m', 'length', n * 2.5)]));
      }
      if (depth > 0 && depth < 4.5 - 1e-6) {
        out.add(SpecCheck('Geometría', 'Un coche mide unos 4,5–5 m: con ${_f(depth)} m de fondo no queda cubierto entero.',
            fixes: [('Fondo 5 m', 'width', 5.0)]));
      }
      if (s.height > 0 && s.height < 2.1 - 1e-6) {
        out.add(SpecCheck('Geometría', 'Con ${_f(s.height)} m de altura libre no pasan bien los coches (mínimo 2,10–2,20 m).',
            blocking: s.height < 1.9, fixes: [('2,20 m', 'height', 2.2), ('2,50 m', 'height', 2.5)]));
      }
    }
    final low = facts.where((f) => f.label.startsWith('altura en la parte baja')).firstOrNull?.value;
    final high = facts.where((f) => f.label.startsWith('altura en la parte alta')).firstOrNull?.value;
    final span = math.min(s.length, s.width);
    if (low != null && high != null && span > 0 && high > low) {
      final pct = (high - low) / span * 100;
      if (pct < _minSlope(s.roofing)) {
        out.add(SpecCheck('Geometría', 'La caída de la cubierta (${_f(pct)} %) es menor que la mínima para ${s.roofing} '
            '(${_f(_minSlope(s.roofing))} %): el agua puede quedarse. ¿Se baja la parte baja?'));
      }
    }
  }

  // --- Naves: pendiente de la cubierta con alero y cumbrera -----------------------
  if (s.type == StructureType.nave) {
    final ridge = facts.where((f) => f.label.startsWith('altura a cumbrera')).firstOrNull?.value;
    final eave = facts.where((f) => f.label.startsWith('altura al alero')).firstOrNull?.value ?? s.height;
    if (ridge != null && s.width > 0 && ridge > eave) {
      final pct = (ridge - eave) / (s.width / 2) * 100;
      if (pct < _minSlope(s.roofing)) {
        out.add(SpecCheck('Geometría', 'Con alero a ${_f(eave)} m y cumbrera a ${_f(ridge)} m la cubierta cae un ${_f(pct)} %, '
            'menos que el mínimo para ${s.roofing} (${_f(_minSlope(s.roofing))} %).'));
      } else if (pct > 60) {
        out.add(SpecCheck('Geometría', 'La cubierta cae un ${_f(pct)} %: muy inclinada para una nave. ¿Son bien las alturas?'));
      }
    }
  }

  // --- Vallas, cancelas, rejas ------------------------------------------------------
  if (s.type == StructureType.valla && form != 'reja' && s.height > 2.5) {
    out.add(SpecCheck('Ordenanza municipal',
        'Una valla de ${_f(s.height)} m suele superar lo que permiten las ordenanzas (habitual 2–2,5 m). Compruébalo.'));
  }
  if (s.type == StructureType.valla && form == 'reja' && RegExp(r'barrotes|cuadradillo').hasMatch(t)) {
    final gap = RegExp(r'(?:separacion|hueco|cada)\s+(?:de\s+)?(\d+(?:\.\d+)?)\s*(cm|mm)').firstMatch(t);
    if (gap != null) {
      final g = double.parse(gap[1]!) / (gap[2] == 'cm' ? 100 : 1000);
      if (g > 0.12) {
        out.add(SpecCheck('Seguridad', 'Con ${_f(g * 100)} cm entre barrotes cabe una persona por la reja (máx. 12 cm).'));
      }
    }
  }
  if ((railed || s.type == StructureType.escalera) && RegExp(r'barrotes|balaustres').hasMatch(t)) {
    final gap = RegExp(r'(?:separacion|hueco|cada|separados)\s+(?:de\s+|a\s+)?(\d+(?:\.\d+)?)\s*(cm|mm)').firstMatch(t);
    if (gap != null) {
      final g = double.parse(gap[1]!) / (gap[2] == 'cm' ? 100 : 1000);
      if (g > 0.10 + 1e-6) {
        out.add(SpecCheck('CTE DB-SUA 1 §3.2.3', 'Los huecos de la barandilla no pueden dejar pasar una esfera de 10 cm y '
            'tiene ${_f(g * 100)} cm entre barrotes. Se pondrán a 10 cm como mucho.', blocking: true,
            fixes: [('Barrotes cada 10 cm', 'note', 'barrotes cada 10 cm')]));
      }
    }
  }
  if (s.type == StructureType.cancela && s.length > 0) {
    final sliding = v.contains('corredera') || t.contains('corredera');
    if (!sliding && s.length > 5 && !RegExp(r'dos hojas|2 hojas|doble hoja').hasMatch(t)) {
      out.add(SpecCheck('Geometría', 'Una hoja abatible de ${_f(s.length)} m pesa mucho en las bisagras: ¿de dos hojas o corredera?',
          fixes: [('Corredera', 'variant', 'corredera'), ('Dos hojas', 'variant', 'abatible dos hojas')]));
    }
  }

  // --- Las medidas cuadran entre sí -------------------------------------------------
  final parts = RegExp(r'(\d+|dos|tres|cuatro|cinco|seis)\s+(?:tramos|vanos|modulos|paños|panos)\s+de\s+(\d+(?:\.\d+)?)\s*(?:m|metros)?(?![\d.])')
      .firstMatch(t);
  if (parts != null && s.type != StructureType.escalera) {
    const w = {'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6};
    final n = int.tryParse(parts[1]!) ?? w[parts[1]] ?? 0;
    final each = double.parse(parts[2]!);
    final sum = n * each;
    if (n > 0 && s.length > 0 && (sum - s.length).abs() > 0.05 && sum < 200) {
      out.add(SpecCheck('Geometría', '$n ${parts[0]!.contains('vano') ? 'vanos' : 'tramos'} de ${_f(each)} m suman ${_f(sum)} m, '
          'pero el largo es ${_f(s.length)} m. ¿Cuál vale?', blocking: true, fixes: [
        ('Largo ${_f(sum)} m', 'length', sum),
        ('Largo ${_f(s.length)} m (los tramos se reparten)', 'note', 'tramos repartidos en ${_f(s.length)} m'),
      ]));
    }
  }
  if (s.bay != null && s.bay! > 0 && s.length > 0 && s.type == StructureType.nave) {
    final n = s.length / s.bay!;
    if ((n - n.round()).abs() > 0.05) {
      out.add(SpecCheck('Geometría', 'Con pórticos cada ${_f(s.bay!)} m, ${_f(s.length)} m no da vanos enteros '
          '(${n.toStringAsFixed(1).replaceAll('.', ',')}). Se repartirán por igual.'));
    }
  }
  // dos medidas en planta que no coinciden con largo y ancho
  final plan = facts.where((f) => f.label.startsWith('medidas en planta')).firstOrNull;
  if (plan != null && s.length > 0 && (plan.value - math.max(s.length, s.width)).abs() > 0.05 &&
      s.type != StructureType.escalera && s.type != StructureType.barandilla && s.type != StructureType.valla) {
    out.add(SpecCheck('Geometría', 'El texto dice «${plan.quote}» y la ficha tiene ${_f(s.length)} × ${_f(s.width)} m. ¿Cuál vale?',
        fixes: [('Largo ${_f(plan.value)} m', 'length', plan.value)]));
  }
  return out;
}

/// Pendiente mínima habitual de cada cubierta (%).
double _minSlope(String roofing) {
  final r = normalize(roofing);
  if (r.contains('teja')) return 26;
  if (r.contains('sandwich')) return 5;
  if (r.contains('policarbonato') || r.contains('vidrio')) return 5;
  if (r.contains('ondulada') || r.contains('fibrocemento') || r.contains('asfalt')) return 10;
  if (r.contains('grecada') || r.contains('chapa')) return 5;
  return 2;
}
