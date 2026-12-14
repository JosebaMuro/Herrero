// Estado del avatar de la IA según lo que hace Herrero en cada momento, con
// los estados de Muse / Infinito Avatares. Dart puro (app y TUI).
import 'dart:async';

/// Prioridad de los estados de trabajo cuando hay varios a la vez.
const _priority = ['making_something', 'waiting_for_subagents', 'working', 'connecting'];

/// Cuánto duran los estados que se ven una vez (como los clips de Infinito).
const wakingDuration = Duration(milliseconds: 2400);
const milestoneDuration = Duration(milliseconds: 2400);

class AvatarActivity {
  AvatarActivity({this.onceDuration = milestoneDuration});

  static final AvatarActivity instance = AvatarActivity();

  final Duration onceDuration;
  final _active = <int, String>{};
  var _next = 0;
  String _once = '';
  DateTime _onceUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final _ctrl = StreamController<String>.broadcast(sync: true);

  /// Cambios de estado.
  Stream<String> get changes => _ctrl.stream;

  /// Estado actual: un trabajo en marcha, un estado de una vez (despertar,
  /// ¡hecho!) o en reposo.
  String get state {
    if (_active.isNotEmpty) {
      for (final s in _priority) {
        if (_active.containsValue(s)) return s;
      }
      return _active.values.first;
    }
    if (_once.isNotEmpty && !DateTime.now().isBefore(_onceUntil)) _once = '';
    return _once.isEmpty ? 'idle' : _once;
  }

  /// Lo que le queda al estado de una vez (despertar, ¡hecho!), o cero.
  Duration get onceRemaining {
    if (_active.isNotEmpty || _once.isEmpty) return Duration.zero;
    final d = _onceUntil.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  bool get busy => _active.isNotEmpty;

  void _emit(String before) {
    final now = state;
    if (now != before && !_ctrl.isClosed) _ctrl.add(now);
  }

  // Sin temporizadores (no dejan nada pendiente en las pruebas): el estado de
  // una vez caduca solo y quien lo enseña vuelve a leer [state] al acabar.
  void _setOnce(String s, Duration d, [String? from]) {
    final before = from ?? state;
    _once = s;
    _onceUntil = DateTime.now().add(d);
    _emit(before);
  }

  /// Al abrir la app: el avatar se despierta una vez.
  void wake() => _setOnce('waking', wakingDuration);

  /// Empieza un trabajo. Devuelve la función que lo termina (se puede llamar
  /// más de una vez). Si acaba bien y era el último, se ve «¡hecho!» (salvo
  /// con [celebrate] en false: conectar, embeddings, pasos intermedios).
  void Function({bool ok}) begin(String state, {bool celebrate = true}) {
    final before = this.state;
    final id = _next++;
    _active[id] = state;
    _once = '';
    _emit(before);
    return ({bool ok = true}) {
      final b = this.state;
      if (_active.remove(id) == null) return;
      if (_active.isEmpty && ok && celebrate) {
        _setOnce('milestone_level_up', onceDuration, b);
      } else {
        _emit(b);
      }
    };
  }

  /// Sigue un futuro: el estado dura lo que tarde.
  Future<T> track<T>(String state, Future<T> future, {bool celebrate = true}) {
    final end = begin(state, celebrate: celebrate);
    return future.then(
      (v) {
        end();
        return v;
      },
      onError: (Object e, StackTrace st) {
        end(ok: false);
        return Future<T>.error(e, st);
      },
    );
  }

  /// Ejecuta un trabajo con el estado puesto desde antes de empezar.
  Future<T> run<T>(String state, Future<T> Function() job, {bool celebrate = true}) {
    final end = begin(state, celebrate: celebrate);
    final Future<T> f;
    try {
      f = job();
    } catch (e, st) {
      end(ok: false);
      return Future<T>.error(e, st);
    }
    return f.then(
      (v) {
        end();
        return v;
      },
      onError: (Object e, StackTrace st) {
        end(ok: false);
        return Future<T>.error(e, st);
      },
    );
  }

  /// Para las pruebas.
  void reset() {
    _active.clear();
    _once = '';
  }
}

/// Carita de texto por estado, para la TUI (solo ASCII: vale en cualquier terminal).
String avatarFace(String state) => switch (state) {
  'waking' => '(o.o)',
  'connecting' => '(._.)~',
  'working' => '(-_-)...',
  'waiting_for_subagents' => '(o_o)?',
  'making_something' => '(^_^)*',
  'milestone_level_up' => r'\(^o^)/',
  _ => '(^_^)',
};
