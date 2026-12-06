import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../engine/voice_sketch.dart';
import '../services/dictation.dart';
import 'plan_import_screen.dart';

/// Croquis rápido a mano (dedo, lápiz o ratón) con las cotas escritas encima,
/// junto con la descripción dictada o escrita. La visión IA (SmolVLM local o
/// el endpoint) lee el dibujo y sus cotas; lo que falte en el texto se añade.
class SketchScreen extends StatefulWidget {
  final String text;
  const SketchScreen({super.key, this.text = ''});

  @override
  State<SketchScreen> createState() => _SketchScreenState();
}

class _SketchScreenState extends State<SketchScreen> {
  final _strokes = <List<Offset>>[];
  late final _text = TextEditingController(text: widget.text);
  final _focus = FocusNode();
  Size _canvas = Size.zero;
  double _pen = 3;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _dictate() async {
    if (!Dictation.supported) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Dictation.hint)));
      return;
    }
    _focus.requestFocus();
    try {
      final said = await Dictation.listen();
      if (said == null || said.trim().isEmpty || !mounted) return;
      final clean = cleanDictation(said);
      setState(() => _text.text = _text.text.trim().isEmpty ? clean : '${_text.text.trim()}, $clean');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Dictado: $e')));
    }
  }

  /// El dibujo en PNG, con fondo blanco y trazo negro (como un croquis en papel).
  Future<Uint8List?> _png() async {
    if (_strokes.isEmpty || _canvas.isEmpty) return null;
    const scale = 2.0;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(scale);
    _SketchPainter(_strokes, _pen, Colors.black).paint(c, _canvas);
    final img = await rec.endRecording().toImage((_canvas.width * scale).round(), (_canvas.height * scale).round());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _read() async {
    final png = await _png();
    if (!mounted) return;
    if (png == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Dibuja primero el croquis con sus cotas.')));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PlanImportScreen(sketch: png, sketchText: _text.text.trim())));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Voz y croquis'), actions: [
        IconButton(
          tooltip: 'Deshacer el último trazo',
          icon: const Icon(Icons.undo),
          onPressed: _strokes.isEmpty ? null : () => setState(_strokes.removeLast),
        ),
        IconButton(
          tooltip: 'Borrar el dibujo',
          icon: const Icon(Icons.delete_outline),
          onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
        ),
      ]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  controller: _text,
                  focusNode: _focus,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'Dicta o escribe: «marquesina para dos coches, panel sándwich, galvanizada»',
                    suffixIcon: IconButton(
                      key: const ValueKey('dictar-croquis'),
                      tooltip: 'Dictar',
                      icon: const Icon(Icons.mic_none),
                      onPressed: _dictate,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Dibuja la planta o el alzado y escribe las cotas al lado de cada línea (5, 3, 2,5…).',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                const SizedBox(height: 6),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: cs.outlineVariant)),
                      child: LayoutBuilder(builder: (context, box) {
                        _canvas = box.biggest;
                        return GestureDetector(
                          key: const ValueKey('lienzo'),
                          behavior: HitTestBehavior.opaque,
                          onPanStart: (d) => setState(() => _strokes.add([d.localPosition])),
                          onPanUpdate: (d) => setState(() => _strokes.last.add(d.localPosition)),
                          child: CustomPaint(painter: _SketchPainter(_strokes, _pen, Colors.black), size: Size.infinite),
                        );
                      }),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  const Icon(Icons.edit, size: 18),
                  Expanded(
                    child: Slider(value: _pen, min: 2, max: 8, divisions: 6, label: 'Trazo', onChanged: (v) => setState(() => _pen = v)),
                  ),
                  FilledButton.icon(
                    onPressed: _read,
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Leer croquis y cotas'),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _SketchPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final double width;
  final Color color;
  _SketchPainter(this.strokes, this.width, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final p = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawCircle(s.first, width / 2, p..style = PaintingStyle.fill);
        p.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (final o in s.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_SketchPainter old) => true;
}
