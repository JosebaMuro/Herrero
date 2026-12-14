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

/// Segundos que dura un ciclo del estado.
double motionSeconds(String state) => switch (state) {
  'waking' => 2.4,
  'working' => 2,
  'waiting_for_subagents' => 3,
  'making_something' => 2.5,
  'milestone_level_up' => 2.4,
  _ => 4, // idle, connecting
};

/// Pose del estado en el instante [t] del ciclo (0..1).
AvatarPose motionPose(String state, double t) {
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

/// Estados de una sola vez (no se repiten en bucle).
bool motionOnce(String state) => state == 'waking' || state == 'milestone_level_up';
