// Movimiento de cada estado del avatar, el mismo con que Infinito Avatares
// anima una imagen sin IA (avatar_anim.go: `motions`). Herrero lo aplica en
// directo a la imagen fija cuando el estado no tiene clip o el clip es un
// vídeo. Dart puro.
import 'dart:math' as math;

/// Pose de un instante: escala, giro (radianes), desplazamiento (fracción del
/// lado) y opacidad.
class AvatarPose {
  const AvatarPose({this.scale = 1, this.rot = 0, this.dx = 0, this.dy = 0, this.alpha = 1});
  final double scale, rot, dx, dy, alpha;
}

double _ease(double t) => t * t * (3 - 2 * t);

/// Segundos que dura un ciclo del estado. Los estados propios (`x-<id>`)
/// duran lo de su movimiento ([motion]).
double motionSeconds(String state, {String motion = ''}) => state.startsWith('x-')
    ? (customMotions[motion] ?? customMotions['calma']!).seconds
    : switch (state) {
  'waking' => 2.4,
  'working' => 2,
  'waiting_for_subagents' => 3,
  'making_something' => 2.5,
  'milestone_level_up' => 2.4,
        _ => 4, // idle, connecting
      };

/// Pose del estado en el instante [t] del ciclo (0..1).
AvatarPose motionPose(String state, double t, {String motion = ''}) {
  if (state.startsWith('x-')) return customMotionPose(motion, t);
  const tau = 2 * math.pi;
  switch (state) {
    case 'waking':
      if (t < .55) {
        final u = _ease(t / .55);
        return AvatarPose(scale: .82 + .22 * u, dy: .06 * (1 - u), alpha: u);
      }
      final u = (t - .55) / .45;
      return AvatarPose(scale: 1.04 - .04 * _ease(u) + .01 * math.sin(tau * u));
    case 'working':
      final s = math.sin(tau * t);
      return AvatarPose(rot: .045 * s, dx: .012 * s, dy: -.012 * math.cos(tau * t).abs());
    case 'waiting_for_subagents':
      return AvatarPose(scale: .97 + .01 * math.sin(2 * tau * t), rot: .02 * math.sin(tau * t));
    case 'making_something':
      final s = math.sin(tau * t);
      return AvatarPose(scale: 1.02 + .02 * math.sin(2 * tau * t), rot: .03 * s, dy: .01 * s);
    case 'milestone_level_up':
      final jump = t < .5 ? math.sin(math.pi * t / .5) : 0.0;
      return AvatarPose(scale: 1 + .06 * jump, rot: .05 * math.sin(3 * tau * t) * (1 - t), dy: -.09 * jump);
    case 'connecting':
      // como idle, algo más rápido y con un pulso
      final s = math.sin(2 * tau * t);
      return AvatarPose(scale: 1 + .012 * s, alpha: .85 + .15 * (0.5 + 0.5 * s));
    default: // idle
      final s = math.sin(tau * t);
      return AvatarPose(scale: 1 + .018 * s, rot: .012 * math.sin(tau * t + 1), dy: -.008 * s);
  }
}

/// Estados de una sola vez (no se repiten en bucle): despertar, ¡hecho! y los
/// estados propios, que salen cuando la conversación los nombra.
bool motionOnce(String state) => state == 'waking' || state == 'milestone_level_up' || state.startsWith('x-');

// ---------- Estados propios (Infinito Avatares 1.10.0.a: avatar_custom.go) ----------

/// Movimiento de un estado propio: nombre, palabras para elegirlo solo y
/// duración del ciclo. La pose es [customMotionPose] y el adorno lo pinta la
/// vista.
class CustomMotion {
  const CustomMotion(this.label, this.words, this.seconds);
  final String label;
  final List<String> words;
  final double seconds;
}

const customMotions = <String, CustomMotion>{
  'alegria': CustomMotion('Alegría (bota y brilla)', [
    'feliz', 'alegr', 'content', 'happy', 'joy', 'risa', 'rie', 'sonri', 'smile', 'diver', 'fun', 'ilusion', //
    'entusias', 'exito', 'gan',
  ], 2),
  'tristeza': CustomMotion('Tristeza (se encoge, tono azul y lluvia)', [
    'trist', 'sad', 'pena', 'llor', 'cry', 'melanc', 'nostalg', 'solo', 'lonely', 'decepc', 'perd', 'dolor', 'duelo',
  ], 4),
  'enfado': CustomMotion('Enfado (tiembla, tono rojo)', [
    'enfad', 'enoj', 'ira', 'rabia', 'furi', 'angry', 'mad', 'molest', 'frustr', 'odio', 'hate',
  ], 1.6),
  'sorpresa': CustomMotion('Sorpresa (salto hacia delante)', [
    'sorpr', 'surpr', 'asombr', 'wow', 'increib', 'impact', 'shock', 'inesper',
  ], 2),
  'calma': CustomMotion('Calma (respira lento, halo suave)', [
    'calm', 'tranquil', 'paz', 'peace', 'relaj', 'relax', 'seren', 'medit', 'zen', 'descans',
  ], 6),
  'amor': CustomMotion('Amor (late y salen corazones)', [
    'amor', 'love', 'quier', 'enamor', 'cariñ', 'carin', 'ternur', 'romant', 'beso', 'kiss', 'gracias', 'agradec',
  ], 2),
  'miedo': CustomMotion('Miedo (tiembla y se oscurece)', [
    'miedo', 'asust', 'scared', 'fear', 'terror', 'pánico', 'panico', 'nervi', 'ansie', 'anxi', 'preocup', 'worr',
  ], 2),
  'orgullo': CustomMotion('Orgullo (se yergue, destello)', [
    'orgull', 'proud', 'logr', 'victor', 'campe', 'valient', 'brave', 'confian', 'segur',
  ], 2.4),
  'cansancio': CustomMotion('Cansancio (se adormece)', [
    'cansa', 'tired', 'sueñ', 'suen', 'sleep', 'dormi', 'agota', 'aburr', 'bored', 'noche',
  ], 5),
  'fiesta': CustomMotion('Fiesta (baila con confeti)', [
    'fiesta', 'party', 'bail', 'danc', 'celebr', 'cumple', 'birthday', 'music', 'músic', 'canta', 'salt', 'jump', //
    'brind', 'aplaud',
  ], 2),
  'pensativo': CustomMotion('Pensativo (mira de lado)', [
    'pens', 'reflex', 'think', 'duda', 'doubt', 'curios', 'pregunt', 'misteri', 'intrig',
  ], 4),
  'escena': CustomMotion('Escena (cámara lenta, acercamiento)', [
    'escena', 'scene', 'paisaje', 'playa', 'bosque', 'ciudad', 'espacio', 'viaje', 'lluvia', 'nieve', 'mar', 'camin', //
    'pase', 'walk', 'mira', 'observ', 'contempl',
  ], 6),
};

Iterable<String> get customMotionIds => customMotions.keys;

String _fold(String s) {
  const from = 'áéíóúüñÁÉÍÓÚÜÑ';
  const to = 'aeiouunaeiouun';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

/// El movimiento que mejor encaja con el texto (como `guessMotion`).
String guessCustomMotion(String kind, String text) {
  final t = _fold(text.toLowerCase());
  var best = '', bestN = 0;
  for (final k in customMotions.keys.toList()..sort()) {
    var n = 0;
    for (final w in customMotions[k]!.words) {
      if (t.contains(_fold(w))) n++;
    }
    if (n > bestN) {
      best = k;
      bestN = n;
    }
  }
  if (best.isNotEmpty) return best;
  return kind == 'escena' || kind == 'situacion' ? 'escena' : 'calma';
}

/// Pose de un movimiento propio en el instante [t] del ciclo (0..1).
AvatarPose customMotionPose(String motion, double t) {
  const tau = 2 * math.pi;
  switch (motion) {
    case 'alegria':
      final b = math.sin(tau * t).abs();
      return AvatarPose(scale: 1 + .03 * b, rot: .03 * math.sin(tau * t), dy: -.05 * b);
    case 'tristeza':
      final s = math.sin(tau * t);
      return AvatarPose(scale: .97 + .01 * s, rot: -.03, dy: .03 + .01 * s);
    case 'enfado':
      return AvatarPose(scale: 1.02, rot: .015 * math.sin(14 * math.pi * t), dx: .012 * math.sin(18 * math.pi * t));
    case 'sorpresa':
      final k = t < .3 ? math.sin(math.pi * t / .3) : 0.0;
      return AvatarPose(scale: 1 + .1 * k, dy: -.03 * k);
    case 'amor':
      final b = math.max(0.0, math.sin(2 * tau * t));
      return AvatarPose(scale: 1 + .035 * b);
    case 'miedo':
      return AvatarPose(scale: .95, dx: .008 * math.sin(30 * math.pi * t), dy: .02);
    case 'orgullo':
      final u = _ease(math.min(1, t / .4));
      return AvatarPose(scale: 1 + .05 * u, dy: -.03 * u);
    case 'cansancio':
      final s = math.sin(tau * t);
      return AvatarPose(scale: .98, rot: .05 + .03 * s, dy: .03 + .015 * s);
    case 'fiesta':
      return AvatarPose(
        scale: 1.02,
        rot: .08 * math.sin(tau * t),
        dx: .03 * math.sin(tau * t),
        dy: -.03 * math.sin(2 * tau * t).abs(),
      );
    case 'pensativo':
      final s = math.sin(tau * t);
      return AvatarPose(rot: .04 + .015 * s, dx: .015 * s);
    case 'escena':
      final u = .5 - .5 * math.cos(tau * t);
      return AvatarPose(scale: 1 + .08 * u, dx: .03 * u - .015, dy: -.02 * u);
    default: // calma
      final s = math.sin(tau * t);
      return AvatarPose(scale: 1 + .015 * s, dy: -.006 * s);
  }
}

// ---------- Cara: parpadeo y labios (Infinito Avatares 1.12.0.a: avatar_face.go) ----------

double smoothstep(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Apertura de los ojos (1 = abiertos) con parpadeos en los segundos [times].
double blinkAt(double t, List<double> times) {
  var o = 1.0;
  for (final c in times) {
    final dt = (t - c).abs();
    if (dt < .09) o = math.min(o, smoothstep(0, .09, dt));
  }
  return o;
}

/// Boca al hablar: sílabas irregulares con pausas.
double talkAt(double t, double level) {
  final s = math.sin(2 * math.pi * 3.7 * t).abs() * .6 + math.sin(2 * math.pi * 5.3 * t + 1.3).abs() * .4;
  final pause = smoothstep(.15, .35, math.sin(2 * math.pi * .45 * t + .4).abs());
  return level * s * pause;
}

/// Ojos (apertura) y boca (0..1) de un estado en el segundo [t] de un ciclo de
/// [dur] segundos (`expressionAt`).
(double, double) expressionAt(String state, double t, double dur) {
  switch (state) {
    case 'waking':
      var open = smoothstep(.2, .9, t);
      if (t > 1.6) open = blinkAt(t, const [1.9]);
      return (open, .25 * smoothstep(1.1, 1.5, t) * (1 - smoothstep(2.0, 2.4, t)));
    case 'idle':
      return (blinkAt(t, [.9, dur * .62, dur * .62 + .28]), 0);
    case 'working':
      return (blinkAt(t, const [.55, 1.6]), talkAt(t, .55));
    case 'waiting_for_subagents':
      return (blinkAt(t, const [1.1, 2.4]), 0);
    case 'making_something':
      return (blinkAt(t, const [.7, 1.9]), talkAt(t, .25));
    case 'milestone_level_up':
      return (blinkAt(t, const [1.8]), .55 * smoothstep(.05, .3, t) * (1 - smoothstep(1.4, 1.9, t)));
    default:
      return (blinkAt(t, [.8, dur * .7]), 0);
  }
}

/// Lo mismo para los estados propios, según su movimiento (`customExpression`).
(double, double) customExpression(String motion, double t, double dur) {
  var open = blinkAt(t, [.8, dur * .68]);
  var mouth = 0.0;
  switch (motion) {
    case 'alegria':
    case 'fiesta':
      mouth = .3 + .15 * math.sin(2 * math.pi * t / dur * 2).abs();
    case 'sorpresa':
      mouth = .7 * smoothstep(.05, .25, t) * (1 - smoothstep(dur - .5, dur - .1, t));
      open = 1;
    case 'cansancio':
      open = .45 + .2 * math.sin(2 * math.pi * t / dur);
      if (t > dur * .4 && t < dur * .6) open = .1;
    case 'enfado':
      open = .8;
  }
  return (open, mouth);
}
