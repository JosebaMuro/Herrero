// Consola de Windows en modo VT (secuencias ANSI de entrada y salida) para la TUI.
// Windows 10 / Server 2016 y posteriores (conhost y Windows Terminal) las entienden,
// pero hay que activarlas: si no, las flechas no llegan y los colores salen como texto.
import 'dart:ffi' as ffi;
import 'dart:io';

typedef _GetStdHandleC = ffi.IntPtr Function(ffi.Int32);
typedef _GetStdHandleD = int Function(int);
typedef _GetModeC = ffi.Int32 Function(ffi.IntPtr, ffi.Pointer<ffi.Uint32>);
typedef _GetModeD = int Function(int, ffi.Pointer<ffi.Uint32>);
typedef _SetModeC = ffi.Int32 Function(ffi.IntPtr, ffi.Uint32);
typedef _SetModeD = int Function(int, int);
typedef _SetCpC = ffi.Int32 Function(ffi.Uint32);
typedef _SetCpD = int Function(int);
typedef _GetCpC = ffi.Uint32 Function();
typedef _GetCpD = int Function();
typedef _AllocC = ffi.Pointer<ffi.Void> Function(ffi.Uint32, ffi.IntPtr);
typedef _AllocD = ffi.Pointer<ffi.Void> Function(int, int);
typedef _FreeC = ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>);
typedef _FreeD = ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>);

const _enableProcessedInput = 0x0001;
const _enableLineInput = 0x0002;
const _enableEchoInput = 0x0004;
const _enableVtInput = 0x0200;
const _enableProcessedOutput = 0x0001;
const _enableVtProcessing = 0x0004;

class WinConsole {
  WinConsole._();
  static final instance = WinConsole._();

  int? _inMode, _outMode, _inCp, _outCp;
  bool _raw = false;

  ffi.DynamicLibrary? get _k32 {
    if (!Platform.isWindows) return null;
    try {
      return ffi.DynamicLibrary.open('kernel32.dll');
    } catch (_) {
      return null;
    }
  }

  /// Activa VT (entrada y salida) y UTF-8. Devuelve false si no es una consola.
  bool enterRaw() {
    final k = _k32;
    if (k == null || _raw) return _raw;
    try {
      final getStd = k.lookupFunction<_GetStdHandleC, _GetStdHandleD>('GetStdHandle');
      final getMode = k.lookupFunction<_GetModeC, _GetModeD>('GetConsoleMode');
      final setMode = k.lookupFunction<_SetModeC, _SetModeD>('SetConsoleMode');
      final alloc = k.lookupFunction<_AllocC, _AllocD>('LocalAlloc');
      final free = k.lookupFunction<_FreeC, _FreeD>('LocalFree');
      final hIn = getStd(-10), hOut = getStd(-11);
      final p = alloc(0x40, 4).cast<ffi.Uint32>();
      try {
        if (getMode(hIn, p) != 0) {
          _inMode = p.value;
          final m = (p.value | _enableVtInput | _enableProcessedInput) & ~(_enableLineInput | _enableEchoInput);
          setMode(hIn, m);
        }
        if (getMode(hOut, p) != 0) {
          _outMode = p.value;
          setMode(hOut, p.value | _enableVtProcessing | _enableProcessedOutput);
        }
      } finally {
        free(p.cast());
      }
      final getIn = k.lookupFunction<_GetCpC, _GetCpD>('GetConsoleCP');
      final getOut = k.lookupFunction<_GetCpC, _GetCpD>('GetConsoleOutputCP');
      final setIn = k.lookupFunction<_SetCpC, _SetCpD>('SetConsoleCP');
      final setOut = k.lookupFunction<_SetCpC, _SetCpD>('SetConsoleOutputCP');
      _inCp = getIn();
      _outCp = getOut();
      setIn(65001);
      setOut(65001);
      _raw = _inMode != null;
      return _raw;
    } catch (_) {
      return false;
    }
  }

  /// Deja la consola como estaba.
  void restore() {
    final k = _k32;
    if (k == null) return;
    try {
      final getStd = k.lookupFunction<_GetStdHandleC, _GetStdHandleD>('GetStdHandle');
      final setMode = k.lookupFunction<_SetModeC, _SetModeD>('SetConsoleMode');
      if (_inMode != null) setMode(getStd(-10), _inMode!);
      if (_outMode != null) setMode(getStd(-11), _outMode!);
      final setIn = k.lookupFunction<_SetCpC, _SetCpD>('SetConsoleCP');
      final setOut = k.lookupFunction<_SetCpC, _SetCpD>('SetConsoleOutputCP');
      if (_inCp != null) setIn(_inCp!);
      if (_outCp != null) setOut(_outCp!);
    } catch (_) {}
    _raw = false;
  }

  /// Solo UTF-8 en la salida (para el modo no interactivo: --calcular, --servidor…).
  void utf8Output() {
    final k = _k32;
    if (k == null) return;
    try {
      k.lookupFunction<_SetCpC, _SetCpD>('SetConsoleOutputCP')(65001);
    } catch (_) {}
  }
}
