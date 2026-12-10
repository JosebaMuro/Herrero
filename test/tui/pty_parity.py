"""Prueba de las funciones de la app en la TUI, en un terminal de verdad (pty): corrige un
dato de la ficha, calcula, recorre Soldadura, Corte y Presupuesto, guarda el proyecto, lo
vuelve a abrir desde Proyectos y busca en el catálogo. Uso: python3 pty_parity.py herrero-tui
(usa una carpeta de datos temporal: HERRERO_DATOS)."""
import os, pty, select, sys, time, fcntl, termios, struct, tempfile

exe = sys.argv[1]
datos = tempfile.mkdtemp(prefix='herrero-datos-')
pid, fd = pty.fork()
if pid == 0:
    os.environ['TERM'] = 'xterm-256color'
    os.environ['HERRERO_DATOS'] = datos
    os.execv(exe, [exe, '--motor', 'cpu'])

fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', 45, 140, 0, 0))
out = b''

def pump(secs):
    global out
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                out += os.read(fd, 65536)
            except OSError:
                return

def send(s, wait=0.6):
    os.write(fd, s.encode() if isinstance(s, str) else s)
    pump(wait)

marks = {}
def mark(name):
    marks[name] = len(out)

pump(2)
send('marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada', 0.5)
send('\r', 2.0)            # ficha
send('\x1b[B' * 3, 0.5)    # tercer dato: altura
send('e', 0.5)             # corregir
send('\x15', 0.3)          # Ctrl+U: borrar
send('3,1', 0.3)
send('\r', 1.0)            # aplicar
mark('ficha')
send('\r', 2.0)            # calcular
send('3', 0.6); mark('soldadura')
send('7', 0.6); mark('corte')
send('8', 0.6); mark('presupuesto')
send('w', 1.0); mark('guardar')
send('\x10', 1.0); mark('proyectos')   # Ctrl+P
send('\r', 1.5); mark('abrir')
send('\x14', 0.6)          # Ctrl+T: catálogo
send('hea 200', 1.0); mark('catalogo')
send('\x1b', 0.4)
send('\x03', 1.5)
_, status = os.waitpid(pid, 0)
text = out.decode('utf-8', 'replace')
checks = ['cambiado por ti', '3,10 m', 'Cordón total', 'Sierra', 'TOTAL', 'Guardado en Proyectos', 'Proyectos guardados',
          'abierto', 'HEA 200', 'kg/m']
missing = [c for c in checks if c not in text]
saved = os.listdir(os.path.join(datos, 'proyectos')) if os.path.isdir(os.path.join(datos, 'proyectos')) else []
code = os.waitstatus_to_exitcode(status)
print('salida:', code, '· bytes:', len(out), '· faltan:', missing, '· proyectos guardados:', len(saved))
if missing or code != 0 or not saved:
    print(text[-4000:])
    sys.exit(1)
