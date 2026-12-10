"""La TUI en una consola de Windows de verdad (ConPTY, la de Windows Terminal): escribe una
petición, corrige un dato de la ficha, calcula, recorre pestañas, guarda el proyecto, lo abre
desde Proyectos, busca en el catálogo, abre «IA y GPU» y sale. Es la misma prueba que
pty_parity.py (Linux). Uso: python winpty_parity.py herrero-tui.exe   (pip install pywinpty)"""
import os, sys, tempfile, threading, time
from winpty import PtyProcess

exe = os.path.abspath(sys.argv[1])
datos = tempfile.mkdtemp(prefix='herrero-datos-')
env = {**os.environ, 'HERRERO_DATOS': datos}
proc = PtyProcess.spawn([exe, '--motor', 'cpu'], env=env, dimensions=(45, 140))
buf = []

def reader():
    while True:
        try:
            buf.append(proc.read(65536))
        except EOFError:
            return
        except Exception:
            return

threading.Thread(target=reader, daemon=True).start()

def send(s, wait=0.8):
    proc.write(s)
    time.sleep(wait)

time.sleep(4)
send('marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada', 0.8)
send('\r', 3.0)            # ficha
send('\x1b[B' * 3, 0.8)    # tercer dato: altura
send('e', 0.8)
send('\x15', 0.5)          # Ctrl+U
send('3,1', 0.5)
send('\r', 1.5)
send('\r', 3.0)            # calcular
send('\x1b[C', 0.8)        # flecha: Despiece
send('3', 0.8)             # Soldadura
send('7', 0.8)             # Corte
send('8', 0.8)             # Presupuesto
send('w', 1.5)             # guardar
send('\x10', 1.5)          # Ctrl+P proyectos
send('\r', 2.0)            # abrir
send('\x14', 0.8)          # Ctrl+T catálogo
send('hea 200', 1.5)
send('\x1b', 0.6)
send('\x07', 2.0)          # Ctrl+G IA y GPU
send('\x1b', 0.6)
send('\x11', 2.0)          # Ctrl+Q salir
for _ in range(20):
    if not proc.isalive():
        break
    time.sleep(0.5)
alive = proc.isalive()
if alive:
    proc.terminate(force=True)
text = ''.join(buf)
checks = ['HERRERO', 'Lo que he entendido', 'cambiado por ti', '3,10 m', 'Despiece', 'Cordón total', 'Sierra', 'TOTAL',
          'Guardado en Proyectos', 'Proyectos guardados', 'abierto', 'HEA 200', 'ONNX Runtime']
missing = [c for c in checks if c not in text]
saved = os.path.isdir(os.path.join(datos, 'proyectos')) and len(os.listdir(os.path.join(datos, 'proyectos'))) > 0
print('sigue abierto:', alive, '· salida:', proc.exitstatus, '· caracteres:', len(text), '· faltan:', missing, '· proyecto guardado:', saved)
if missing or alive or not saved:
    print(text[-5000:])
    sys.exit(1)
