import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/designer.dart';
import '../engine/drawing.dart';
import '../engine/model.dart';
import '../engine/parser.dart';
import '../engine/profiles.dart';
import '../ui/touch.dart';
import 'project_screen.dart';

String _n(double v, [int d = 2]) => v.toStringAsFixed(d).replaceAll('.', ',');
double? _p(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

/// Herramientas del editor.
enum EditTool { select, bar, support, erase }

extension on EditTool {
  (IconData, String) get look => switch (this) {
        EditTool.select => (Icons.pan_tool_alt_outlined, 'Mover / elegir'),
        EditTool.bar => (Icons.timeline, 'Barra'),
        EditTool.support => (Icons.change_history, 'Apoyo'),
        EditTool.erase => (Icons.delete_outline, 'Borrar'),
      };
}

/// Color de cada función de barra (también en la leyenda).
Color roleColor(MemberRole r) => switch (r) {
      MemberRole.column || MemberRole.post || MemberRole.gablePost => const Color(0xFF1565C0),
      MemberRole.beam || MemberRole.joist => const Color(0xFF2E7D32),
      MemberRole.rafter || MemberRole.chordTop => const Color(0xFFC62828),
      MemberRole.chordBottom => const Color(0xFFAD1457),
      MemberRole.diagonal || MemberRole.strut || MemberRole.brace || MemberRole.tie => const Color(0xFFEF6C00),
      MemberRole.handrail || MemberRole.rail || MemberRole.baluster => const Color(0xFF6A1B9A),
      _ => const Color(0xFF455A64),
    };

/// Editor gráfico de la estructura: se dibuja el pórtico (o el alzado) con
/// barras y nudos, con cotas reales en metros, y la app calcula el resto
/// (perfiles, despiece, soldaduras, planos, presupuesto, render y foto IA).
///
/// Ratón: arrastrar para dibujar o mover, rueda para ampliar, botón derecho
/// o central para desplazar. Táctil: un dedo dibuja o mueve, dos dedos
/// desplazan y amplían.
class StructureEditorScreen extends StatefulWidget {
  /// Ficha de partida (tipología, cargas, cubierta, acabado…). Null = nueva.
  final StructureSpec? spec;

  /// Dibujo de partida. Null = plantilla de pórtico a dos aguas.
  final StructureDrawing? drawing;

  /// true: al calcular devuelve la ficha con el dibujo (Navigator.pop) en vez
  /// de abrir una ficha nueva. Se usa al editar desde la ficha del proyecto.
  final bool returnSpec;

  const StructureEditorScreen({super.key, this.spec, this.drawing, this.returnSpec = false});

  @override
  State<StructureEditorScreen> createState() => StructureEditorScreenState();
}

class StructureEditorScreenState extends State<StructureEditorScreen> {
  late StructureDrawing dr = widget.drawing?.copy() ?? StructureDrawing.gable(span: 10, eave: 4.5, frames: 4, spacing: 5);
  late StructureType type = widget.spec?.type ?? StructureType.nave;
  late String roofing = widget.spec?.roofing ?? 'chapa grecada';
  EditTool tool = EditTool.bar;
  double grid = 0.25; // paso de la rejilla (m)
  bool snapOrtho = true;

  final _undo = <StructureDrawing>[];
  final _redo = <StructureDrawing>[];

  // selección
  DrawBar? _bar;
  int? _node;

  // vista: píxeles por metro y origen (posición en pantalla de u = 0, v = 0)
  double _scale = 40;
  Offset _origin = Offset.zero;
  Size _size = Size.zero;
  bool _fitted = false;

  // gestos
  Offset? _dragStart; // en metros (ya ajustado)
  Offset? _dragNow;
  int? _movingNode;
  bool _panning = false;
  double _startScale = 1;
  Offset _startFocal = Offset.zero;
  Offset _startOrigin = Offset.zero;
  int _pointers = 0;
  Offset? _down; // donde se apoyó el dedo o el ratón (antes del umbral de arrastre)
  Offset? _tapStart; // primer punto de una barra «toque a toque»

  StructureDrawing get drawing => dr;

  // -------------------------------------------------------------------------
  // Coordenadas
  // -------------------------------------------------------------------------

  Offset toScreen(double u, double v) => Offset(_origin.dx + u * _scale, _origin.dy - v * _scale);
  Offset toWorld(Offset p) => Offset((p.dx - _origin.dx) / _scale, (_origin.dy - p.dy) / _scale);

  double get _hitPx => touchActive(context) ? 22 : 12;

  void _fit() {
    if (_size.isEmpty) return;
    final u0 = dr.nodes.isEmpty ? 0.0 : dr.uMin, u1 = dr.nodes.isEmpty ? 10.0 : dr.uMax;
    final v0 = dr.nodes.isEmpty ? 0.0 : math.min(0.0, dr.vMin), v1 = dr.nodes.isEmpty ? 5.0 : dr.vMax;
    final w = math.max(1.0, u1 - u0), h = math.max(1.0, v1 - v0);
    _scale = math.min((_size.width - 120) / w, (_size.height - 110) / h).clamp(8.0, 600.0);
    final cx = (u0 + u1) / 2, cy = (v0 + v1) / 2;
    _origin = Offset(_size.width / 2 - cx * _scale, _size.height / 2 + cy * _scale);
  }

  /// Ajusta un punto: a un nudo cercano, a la rejilla y (opcional) en ortogonal desde [from].
  Offset snap(Offset world, {Offset? from, int? except}) {
    var best = -1;
    var bd = _hitPx / _scale;
    for (var i = 0; i < dr.nodes.length; i++) {
      if (i == except) continue;
      final n = dr.nodes[i];
      final d = (Offset(n.u, n.v) - world).distance;
      if (d <= bd) {
        bd = d;
        best = i;
      }
    }
    if (best >= 0) return Offset(dr.nodes[best].u, dr.nodes[best].v);
    var p = Offset((world.dx / grid).roundToDouble() * grid, (world.dy / grid).roundToDouble() * grid);
    if (from != null && snapOrtho) {
      final d = p - from;
      final ang = math.atan2(d.dy.abs(), d.dx.abs()) * 180 / math.pi;
      if (ang < 5) p = Offset(p.dx, from.dy);
      if (ang > 85) p = Offset(from.dx, p.dy);
    }
    return p;
  }

  int? _nodeAtScreen(Offset s) {
    int? best;
    var bd = _hitPx;
    for (var i = 0; i < dr.nodes.length; i++) {
      final d = (toScreen(dr.nodes[i].u, dr.nodes[i].v) - s).distance;
      if (d <= bd) {
        bd = d;
        best = i;
      }
    }
    return best;
  }

  DrawBar? _barAtScreen(Offset s) {
    DrawBar? best;
    var bd = _hitPx;
    for (final b in dr.bars) {
      final a = toScreen(dr.nodes[b.a].u, dr.nodes[b.a].v), c = toScreen(dr.nodes[b.b].u, dr.nodes[b.b].v);
      final ab = c - a;
      final l2 = ab.distanceSquared;
      if (l2 < 1) continue;
      final t = (((s - a).dx * ab.dx + (s - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
      final d = (a + ab * t - s).distance;
      if (d <= bd) {
        bd = d;
        best = b;
      }
    }
    return best;
  }

  // -------------------------------------------------------------------------
  // Edición con deshacer
  // -------------------------------------------------------------------------

  void edit(void Function() f) {
    _undo.add(dr.copy());
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    setState(f);
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(dr.copy());
    setState(() {
      dr = _undo.removeLast();
      _bar = null;
      _node = null;
    });
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(dr.copy());
    setState(() {
      dr = _redo.removeLast();
      _bar = null;
      _node = null;
    });
  }

  /// Añade una barra entre dos puntos del dibujo (metros).
  void addBar(Offset a, Offset b) {
    if ((a - b).distance < 0.01) return;
    edit(() {
      final bar = dr.addBar(a.dx, a.dy, b.dx, b.dy, tol: 0.005);
      _bar = bar;
      _node = null;
    });
  }

  // -------------------------------------------------------------------------
  // Gestos
  // -------------------------------------------------------------------------

  void _onTap(Offset s) {
    final w = toWorld(s);
    switch (tool) {
      case EditTool.select:
        final n = _nodeAtScreen(s);
        final b = n == null ? _barAtScreen(s) : null;
        setState(() {
          _node = n;
          _bar = b;
        });
      case EditTool.bar:
        final p = snap(w, from: _tapStart);
        if (_tapStart == null) {
          setState(() => _tapStart = p);
        } else {
          final a = _tapStart!;
          setState(() => _tapStart = null);
          addBar(a, p);
        }
      case EditTool.support:
        final n = _nodeAtScreen(s);
        if (n == null) return;
        edit(() {
          final nd = dr.nodes[n];
          nd.support = switch (nd.support) {
            DrawSupport.none => DrawSupport.fixed,
            DrawSupport.fixed => DrawSupport.pinned,
            DrawSupport.pinned => DrawSupport.none,
          };
          _node = n;
          _bar = null;
        });
      case EditTool.erase:
        final n = _nodeAtScreen(s);
        if (n != null) {
          edit(() {
            dr.removeNode(n);
            _node = null;
            _bar = null;
          });
          return;
        }
        final b = _barAtScreen(s);
        if (b != null) {
          edit(() {
            dr.removeBar(b);
            _bar = null;
            _node = null;
          });
        }
    }
  }

  void _onScaleStart(ScaleStartDetails e) {
    _startScale = _scale;
    _startFocal = e.localFocalPoint;
    _startOrigin = _origin;
    _panning = e.pointerCount >= 2 || _pointers >= 2;
    if (_panning) return;
    final at = _down ?? e.localFocalPoint;
    final w = toWorld(at);
    if (tool == EditTool.bar) {
      _dragStart = snap(w);
      _dragNow = _dragStart;
    } else if (tool == EditTool.select) {
      final n = _nodeAtScreen(at);
      if (n != null) {
        _undo.add(dr.copy());
        _redo.clear();
        _movingNode = n;
        setState(() {
          _node = n;
          _bar = null;
        });
      } else {
        _panning = true;
      }
    } else {
      _panning = true;
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails e) {
    if (e.pointerCount >= 2 && !_panning) {
      // pasa a desplazar/ampliar si entra un segundo dedo
      _panning = true;
      _dragStart = null;
      _dragNow = null;
      if (_movingNode != null) {
        _movingNode = null;
        undo();
      }
      _startScale = _scale;
      _startFocal = e.localFocalPoint;
      _startOrigin = _origin;
    }
    if (_panning) {
      setState(() {
        final ns = (_startScale * e.scale).clamp(4.0, 2000.0);
        // mantiene fijo el punto bajo los dedos
        final w = Offset((_startFocal.dx - _startOrigin.dx) / _startScale, (_startOrigin.dy - _startFocal.dy) / _startScale);
        _scale = ns;
        _origin = Offset(e.localFocalPoint.dx - w.dx * ns, e.localFocalPoint.dy + w.dy * ns);
      });
      return;
    }
    final w = toWorld(e.localFocalPoint);
    if (_dragStart != null) {
      setState(() => _dragNow = snap(w, from: _dragStart));
    } else if (_movingNode != null) {
      final p = snap(w, except: _movingNode);
      setState(() {
        dr.nodes[_movingNode!]
          ..u = p.dx
          ..v = p.dy;
      });
    }
  }

  void _onScaleEnd(ScaleEndDetails e) {
    if (_dragStart != null && _dragNow != null) {
      final a = _dragStart!, b = _dragNow!;
      _dragStart = null;
      _dragNow = null;
      if ((a - b).distance * _scale > 8) {
        _tapStart = null;
        addBar(a, b);
      } else {
        setState(() {});
      }
    }
    if (_movingNode != null) {
      final n = _movingNode!;
      _movingNode = null;
      // si cae encima de otro nudo, se funden
      final nd = dr.nodes[n];
      final dup = [
        for (var i = 0; i < dr.nodes.length; i++)
          if (i != n && (Offset(dr.nodes[i].u, dr.nodes[i].v) - Offset(nd.u, nd.v)).distance < 0.005) i
      ];
      setState(() {
        if (dup.isNotEmpty) _merge(dup.first, n);
      });
    }
    _panning = false;
  }

  /// Funde el nudo [from] en [into].
  void _merge(int into, int from) {
    for (final b in dr.bars) {
      if (b.a == from) b.a = into;
      if (b.b == from) b.b = into;
    }
    dr.bars.removeWhere((b) => b.a == b.b);
    final seen = <String>{};
    dr.bars.removeWhere((b) => !seen.add(b.a < b.b ? '${b.a}-${b.b}' : '${b.b}-${b.a}'));
    if (dr.nodes[from].support != DrawSupport.none && dr.nodes[into].support == DrawSupport.none) {
      dr.nodes[into].support = dr.nodes[from].support;
    }
    dr.removeNode(from);
    _node = into > from ? into - 1 : into;
  }

  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final f = e.scrollDelta.dy > 0 ? 1 / 1.15 : 1.15;
    final w = toWorld(e.localPosition);
    setState(() {
      _scale = (_scale * f).clamp(4.0, 2000.0);
      _origin = Offset(e.localPosition.dx - w.dx * _scale, e.localPosition.dy + w.dy * _scale);
    });
  }

  Offset? _mousePan;
  Offset? _hover;

  // -------------------------------------------------------------------------
  // Calcular
  // -------------------------------------------------------------------------

  StructureSpec buildSpec() {
    final base = widget.spec ?? parsePrompt(type.label);
    final keepParams = widget.spec != null && widget.spec!.type == type;
    final b = keepParams ? base : parsePrompt(type.label);
    return StructureSpec(
      type: type,
      length: b.length,
      width: b.width,
      height: b.height,
      slopePct: b.slopePct,
      bay: dr.frames > 1 ? dr.spacing : null,
      roofing: roofing,
      snow: b.snow,
      wind: b.wind,
      liveLoad: b.liveLoad,
      use: b.use,
      grade: base.grade,
      railing: b.railing,
      finish: base.finish,
      pointLoad: b.pointLoad,
      levels: b.levels,
      variant: b.variant,
      cladding: b.cladding,
      fab: base.fab,
      site: base.site,
      drawing: dr.copy(),
    );
  }

  Future<void> _calculate() async {
    final probs = dr.problems();
    if (probs.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(probs.join('\n'))));
      return;
    }
    final s = buildSpec();
    if (widget.returnSpec) {
      Navigator.pop(context, s);
      return;
    }
    final d = designFromSpec(s, 'Estructura dibujada a mano: ${type.label.toLowerCase()}');
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProjectScreen(design: d)));
  }

  void _template(String t) {
    edit(() {
      dr = switch (t) {
        'nave' => StructureDrawing.gable(),
        'marquesina' => StructureDrawing.canopy(),
        'entreplanta' => StructureDrawing.platform(),
        'cercha' => StructureDrawing.truss(),
        'barandilla' => StructureDrawing.railing(),
        _ => StructureDrawing(frames: dr.frames, spacing: dr.spacing),
      };
      type = switch (t) {
        'nave' => StructureType.nave,
        'marquesina' => StructureType.marquesina,
        'entreplanta' => StructureType.entreplanta,
        'cercha' => StructureType.cercha,
        'barandilla' => StructureType.barandilla,
        _ => type,
      };
      if (t == 'entreplanta') roofing = 'chapa lagrimada';
      _bar = null;
      _node = null;
      _fitted = false;
    });
  }

  void _help() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Cómo dibujar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            SizedBox(height: 8),
            Text('• Dibuja un pórtico (o el alzado de una barandilla, valla, cancela…) en metros reales. '
                'Con varios pórticos, el dibujo se repite a lo largo con la separación indicada.'),
            Text('• Barra: arrastra de un punto a otro, o toca el inicio y luego el final. Se ajusta a la rejilla, '
                'a los nudos y en horizontal/vertical.'),
            Text('• Apoyo: toca un nudo para cambiar entre empotrado, articulado y libre.'),
            Text('• Mover / elegir: arrastra un nudo para moverlo; toca una barra para cambiar su función, perfil o longitud.'),
            Text('• Ratón: rueda para ampliar, botón derecho o central para desplazar. Táctil: dos dedos para desplazar y ampliar.'),
            Text('• Teclado: Ctrl+Z / Ctrl+Y, Supr borra lo elegido, Esc cancela.'),
            SizedBox(height: 8),
            Text('Al pulsar Calcular, la app elige los perfiles (o respeta los que fijes), y prepara despiece, '
                'soldaduras, planos, presupuesto, render y foto IA.'),
          ]),
        ),
      );

  // -------------------------------------------------------------------------
  // Interfaz
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 900;
    final canvas = _canvas(context);
    final panel = _panel(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): redo,
        const SingleActivator(LogicalKeyboardKey.delete): _deleteSelected,
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() {
              _tapStart = null;
              _bar = null;
              _node = null;
            }),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Dibujar la estructura'),
            actions: [
              IconButton(tooltip: 'Deshacer (Ctrl+Z)', icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : undo),
              IconButton(tooltip: 'Rehacer (Ctrl+Y)', icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : redo),
              IconButton(
                  tooltip: 'Encajar el dibujo',
                  icon: const Icon(Icons.fit_screen),
                  onPressed: () => setState(_fit)),
              PopupMenuButton<String>(
                tooltip: 'Empezar desde…',
                icon: const Icon(Icons.auto_awesome_mosaic_outlined),
                onSelected: _template,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'nave', child: Text('Pórtico a dos aguas (nave)')),
                  PopupMenuItem(value: 'marquesina', child: Text('Marquesina a un agua')),
                  PopupMenuItem(value: 'entreplanta', child: Text('Entreplanta / plataforma')),
                  PopupMenuItem(value: 'cercha', child: Text('Cercha en celosía')),
                  PopupMenuItem(value: 'barandilla', child: Text('Barandilla (alzado)')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'vacio', child: Text('Hoja en blanco')),
                ],
              ),
              IconButton(tooltip: 'Ayuda', icon: const Icon(Icons.help_outline), onPressed: _help),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FilledButton.icon(
                  key: const ValueKey('calcular-dibujo'),
                  onPressed: _calculate,
                  icon: const Icon(Icons.calculate),
                  label: Text(widget.returnSpec ? 'Aplicar' : 'Calcular'),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: wide
                ? Row(children: [
                    Expanded(child: canvas),
                    const VerticalDivider(width: 1),
                    SizedBox(width: 340, child: panel),
                  ])
                : Column(children: [
                    Expanded(child: canvas),
                    const Divider(height: 1),
                    SizedBox(height: math.min(300, MediaQuery.of(context).size.height * 0.38), child: panel),
                  ]),
          ),
        ),
      ),
    );
  }

  void _deleteSelected() {
    if (_bar != null) {
      final b = _bar!;
      edit(() {
        dr.removeBar(b);
        _bar = null;
      });
    } else if (_node != null) {
      final n = _node!;
      edit(() {
        dr.removeNode(n);
        _node = null;
      });
    }
  }

  Widget _canvas(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Stack(children: [
      LayoutBuilder(builder: (context, c) {
        _size = Size(c.maxWidth, c.maxHeight);
        if (!_fitted && !_size.isEmpty) {
          _fitted = true;
          _fit();
        }
        return Listener(
          onPointerDown: (e) {
            _pointers++;
            _down = _pointers == 1 ? e.localPosition : null;
            if (e.kind == PointerDeviceKind.mouse && (e.buttons & (kSecondaryMouseButton | kMiddleMouseButton)) != 0) {
              _mousePan = e.localPosition;
            }
          },
          onPointerMove: (e) {
            if (_mousePan != null) {
              setState(() => _origin += e.localPosition - _mousePan!);
              _mousePan = e.localPosition;
            }
          },
          onPointerUp: (_) {
            _pointers = math.max(0, _pointers - 1);
            _mousePan = null;
          },
          onPointerCancel: (_) {
            _pointers = math.max(0, _pointers - 1);
            _mousePan = null;
          },
          onPointerHover: (e) => setState(() => _hover = e.localPosition),
          onPointerSignal: _onWheel,
          child: GestureDetector(
            key: const ValueKey('lienzo-estructura'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) => _onTap(e.localPosition),
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd: _onScaleEnd,
            child: CustomPaint(
              size: Size.infinite,
              painter: _DrawingPainter(
                dr: dr,
                scale: _scale,
                origin: _origin,
                grid: grid,
                selBar: _bar,
                selNode: _node,
                preview: _dragStart != null && _dragNow != null ? (_dragStart!, _dragNow!) : null,
                tapStart: _tapStart,
                hover: tool == EditTool.bar && _hover != null ? snap(toWorld(_hover!), from: _tapStart) : null,
                colors: cs,
                font: Theme.of(context).textTheme.bodySmall?.fontFamily,
              ),
            ),
          ),
        );
      }),
      Positioned(
        left: 8,
        top: 8,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final t in EditTool.values)
                IconButton(
                  key: ValueKey('herramienta-${t.name}'),
                  tooltip: t.look.$2,
                  isSelected: tool == t,
                  icon: Icon(t.look.$1),
                  style: tool == t ? IconButton.styleFrom(backgroundColor: cs.primaryContainer) : null,
                  onPressed: () => setState(() {
                    tool = t;
                    _tapStart = null;
                  }),
                ),
            ]),
          ),
        ),
      ),
      Positioned(
        right: 8,
        bottom: 8,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Rejilla '),
              DropdownButton<double>(
                value: grid,
                underline: const SizedBox(),
                items: [for (final g in const [0.01, 0.05, 0.1, 0.25, 0.5, 1.0]) DropdownMenuItem(value: g, child: Text('${_n(g, g < 0.1 ? 2 : (g < 1 ? 2 : 0))} m'))],
                onChanged: (v) => setState(() => grid = v ?? grid),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Orto'),
                selected: snapOrtho,
                onSelected: (v) => setState(() => snapOrtho = v),
              ),
            ]),
          ),
        ),
      ),
      if (_tapStart != null)
        Positioned(
          left: 72,
          top: 12,
          child: Chip(label: Text('Toca el final de la barra (inicio ${_n(_tapStart!.dx)}; ${_n(_tapStart!.dy)} m)')),
        ),
    ]);
  }

  Widget _panel(BuildContext context) {
    final children = _bar != null
        ? _barPanel(_bar!)
        : (_node != null && _node! < dr.nodes.length ? _nodePanel(_node!) : _structurePanel());
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: children);
  }

  List<Widget> _structurePanel() {
    final total = dr.bars.fold<double>(0, (s, b) => s + dr.barLength(b));
    return [
      Text('Estructura', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      DropdownButtonFormField<StructureType>(
        initialValue: type,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Tipo (cargas, textos y foto IA)', isDense: true),
        items: [for (final t in StructureType.values) DropdownMenuItem(value: t, child: Text(t.label, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() => type = v ?? type),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: _NumField(
            key: ValueKey('porticos-${dr.frames}'),
            label: 'Pórticos (1 = un plano)',
            value: '${dr.frames}',
            onDone: (t) {
              final v = int.tryParse(t.trim());
              if (v != null && v >= 1 && v <= 200 && v != dr.frames) edit(() => dr.frames = v);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _NumField(
            key: ValueKey('separacion-${dr.spacing}'),
            label: 'Separación',
            suffix: 'm',
            enabled: dr.frames > 1,
            value: _n(dr.spacing),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v > 0.1 && v <= 30 && v != dr.spacing) edit(() => dr.spacing = v);
            },
          ),
        ),
      ]),
      if (dr.frames > 1) ...[
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Correas y vigas de atado entre pórticos'),
          value: dr.link,
          onChanged: (v) => edit(() => dr.link = v ?? dr.link),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Cruces de San Andrés en vanos extremos'),
          value: dr.bracing,
          onChanged: (v) => edit(() => dr.bracing = v ?? dr.bracing),
        ),
      ],
      _NumField(
        key: ValueKey('cubierta-$roofing'),
        label: 'Cubierta / suelo',
        value: roofing,
        text: true,
        onDone: (t) => setState(() => roofing = t.trim().isEmpty ? roofing : t.trim()),
      ),
      const SizedBox(height: 10),
      Text('${dr.bars.length} barras · ${dr.nodes.length} nudos · ${_n(total)} m de perfil por pórtico'
          '${dr.nodes.isEmpty ? '' : ' · ${_n(dr.uMax - dr.uMin)} x ${_n(dr.vMax)} m'}'),
      for (final p in dr.problems())
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(Icons.warning_amber, size: 18, color: Theme.of(context).colorScheme.error),
            const SizedBox(width: 6),
            Expanded(child: Text(p)),
          ]),
        ),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 4, children: [
        for (final r in const [MemberRole.column, MemberRole.beam, MemberRole.rafter, MemberRole.diagonal, MemberRole.handrail])
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 14, height: 4, color: roleColor(r)),
            const SizedBox(width: 4),
            Text(r.label, style: const TextStyle(fontSize: 12)),
          ]),
      ]),
    ];
  }

  List<Widget> _barPanel(DrawBar b) {
    final i = dr.bars.indexOf(b);
    if (i < 0) return _structurePanel();
    final l = dr.barLength(b);
    final pa = dr.nodes[b.a], pb = dr.nodes[b.b];
    final ang = math.atan2(pb.v - pa.v, pb.u - pa.u) * 180 / math.pi;
    return [
      Row(children: [
        Expanded(child: Text('Barra ${i + 1}', style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Borrar barra', icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected),
        IconButton(tooltip: 'Cerrar', icon: const Icon(Icons.close), onPressed: () => setState(() => _bar = null)),
      ]),
      DropdownButtonFormField<MemberRole>(
        key: ValueKey('funcion-$i-${b.role.name}'),
        initialValue: drawRoles.contains(b.role) ? b.role : MemberRole.beam,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Función', isDense: true),
        items: [for (final r in drawRoles) DropdownMenuItem(value: r, child: Text(r.label))],
        onChanged: (v) {
          if (v == null || v == b.role) return;
          edit(() {
            b.role = v;
            b.hinged = DrawBar.hingedByDefault(v);
          });
        },
      ),
      const SizedBox(height: 8),
      _ProfileField(
        key: ValueKey('perfil-$i-${b.profile}'),
        value: b.profile,
        onChanged: (v) => edit(() => b.profile = v),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: _NumField(
            key: ValueKey('largo-$i-${l.toStringAsFixed(3)}'),
            label: 'Longitud',
            suffix: 'm',
            value: _n(l, 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v > 0.01 && (v - l).abs() > 1e-4) edit(() => dr.setBarLength(b, v));
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text('Ángulo ${_n(ang, 1)}°')),
      ]),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('Articulada en los extremos (solo axil)'),
        value: b.hinged,
        onChanged: (v) => edit(() => b.hinged = v ?? b.hinged),
      ),
    ];
  }

  List<Widget> _nodePanel(int n) {
    final nd = dr.nodes[n];
    return [
      Row(children: [
        Expanded(child: Text('Nudo ${n + 1}', style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Borrar nudo', icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected),
        IconButton(tooltip: 'Cerrar', icon: const Icon(Icons.close), onPressed: () => setState(() => _node = null)),
      ]),
      Row(children: [
        Expanded(
          child: _NumField(
            key: ValueKey('u-$n-${nd.u}'),
            label: 'Horizontal',
            suffix: 'm',
            value: _n(nd.u, 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v != nd.u) edit(() => nd.u = v);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _NumField(
            key: ValueKey('v-$n-${nd.v}'),
            label: 'Altura',
            suffix: 'm',
            value: _n(nd.v, 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v != nd.v) edit(() => nd.v = v);
            },
          ),
        ),
      ]),
      const SizedBox(height: 10),
      SegmentedButton<DrawSupport>(
        segments: const [
          ButtonSegment(value: DrawSupport.none, label: Text('Libre')),
          ButtonSegment(value: DrawSupport.pinned, label: Text('Articulado')),
          ButtonSegment(value: DrawSupport.fixed, label: Text('Empotrado')),
        ],
        selected: {nd.support},
        onSelectionChanged: (v) => edit(() => nd.support = v.first),
      ),
      const SizedBox(height: 8),
      Text('${dr.barsAt(n).length} barra(s) llegan a este nudo.'),
    ];
  }
}

/// Campo de número (o texto) que aplica al pulsar Intro o al salir.
class _NumField extends StatefulWidget {
  final String label;
  final String value;
  final String? suffix;
  final bool enabled;
  final bool text;
  final void Function(String) onDone;
  const _NumField({super.key, required this.label, required this.value, required this.onDone, this.suffix, this.enabled = true, this.text = false});
  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final _c = TextEditingController(text: widget.value);
  final _f = FocusNode();
  @override
  void initState() {
    super.initState();
    _f.addListener(() {
      if (!_f.hasFocus) widget.onDone(_c.text);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        focusNode: _f,
        enabled: widget.enabled,
        keyboardType: widget.text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true, signed: true),
        decoration: InputDecoration(labelText: widget.label, suffixText: widget.suffix, isDense: true),
        onSubmitted: widget.onDone,
      );
}

/// Perfil de la barra: automático o uno del catálogo (con búsqueda).
class _ProfileField extends StatelessWidget {
  final String value;
  final void Function(String) onChanged;
  const _ProfileField({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final names = [for (final p in allProfiles) p.name];
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: value.isEmpty ? 'Automático' : value),
      optionsBuilder: (t) {
        final q = t.text.toUpperCase().replaceAll(' ', '');
        if (q.isEmpty || q == 'AUTOMÁTICO') return ['Automático', ...names.take(40)];
        // primero los que empiezan así («HEA2» → HEA 200… antes que «Inox…»), luego los que lo contienen
        final hit = names.where((n) => n.toUpperCase().replaceAll(' ', '').contains(q)).toList();
        final first = hit.where((n) => n.toUpperCase().replaceAll(' ', '').startsWith(q));
        return ['Automático', ...{...first, ...hit}.take(40)];
      },
      onSelected: (v) => onChanged(v == 'Automático' ? '' : v),
      fieldViewBuilder: (context, c, f, submit) => TextField(
        controller: c,
        focusNode: f,
        decoration: const InputDecoration(labelText: 'Perfil (Automático = lo elige la app)', isDense: true),
        onSubmitted: (v) {
          final p = profileByName(v);
          onChanged(p?.name ?? '');
        },
        onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
      ),
    );
  }
}

class _DrawingPainter extends CustomPainter {
  final StructureDrawing dr;
  final double scale;
  final Offset origin;
  final double grid;
  final DrawBar? selBar;
  final int? selNode;
  final (Offset, Offset)? preview;
  final Offset? tapStart;
  final Offset? hover;
  final ColorScheme colors;
  final String? font;
  _DrawingPainter({
    this.font,
    required this.dr,
    required this.scale,
    required this.origin,
    required this.grid,
    required this.selBar,
    required this.selNode,
    required this.preview,
    required this.tapStart,
    required this.hover,
    required this.colors,
  });

  Offset s(double u, double v) => Offset(origin.dx + u * scale, origin.dy - v * scale);

  /// Texto centrado en [at]; con [away] (vector unitario) se aparta de ese
  /// punto lo justo para no pisar la línea.
  void _text(Canvas c, String t, Offset at, {Color? color, double size = 11, bool center = true, Color? bg, Offset? away}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: color ?? colors.onSurface, fontSize: size, fontFamily: font)),
      textDirection: TextDirection.ltr,
    )..layout();
    if (away != null) at += away * (6 + away.dx.abs() * tp.width / 2 + away.dy.abs() * tp.height / 2);
    final o = center ? at - Offset(tp.width / 2, tp.height / 2) : at;
    if (bg != null) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - 2, o.dy - 1, tp.width + 4, tp.height + 2), const Radius.circular(3)),
          Paint()..color = bg);
    }
    tp.paint(c, o);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    // rejilla: líneas menores según el zoom y mayores cada metro
    var step = grid;
    while (step * scale < 12) {
      step *= 2;
    }
    final u0 = (0 - origin.dx) / scale, u1 = (size.width - origin.dx) / scale;
    final v1 = origin.dy / scale, v0 = (origin.dy - size.height) / scale;
    final minor = Paint()
      ..color = colors.outlineVariant.withValues(alpha: 0.35)
      ..strokeWidth = 0.5;
    final major = Paint()
      ..color = colors.outlineVariant.withValues(alpha: 0.8)
      ..strokeWidth = 0.8;
    final majorStep = step >= 1 ? (step * 5) : 1.0;
    for (var u = (u0 / step).floor() * step; u <= u1; u += step) {
      final isMajor = (u / majorStep - (u / majorStep).round()).abs() < 1e-6;
      canvas.drawLine(s(u, v0), s(u, v1), isMajor ? major : minor);
      if (isMajor) _text(canvas, _n(u, u == u.roundToDouble() ? 0 : 1), s(u, v0) + const Offset(0, -10), size: 9, color: colors.outline);
    }
    for (var v = (v0 / step).floor() * step; v <= v1; v += step) {
      final isMajor = (v / majorStep - (v / majorStep).round()).abs() < 1e-6;
      canvas.drawLine(s(u0, v), s(u1, v), isMajor ? major : minor);
      if (isMajor) _text(canvas, _n(v, v == v.roundToDouble() ? 0 : 1), s(u0, v) + const Offset(14, 0), size: 9, color: colors.outline);
    }
    // suelo
    canvas.drawLine(s(u0, 0), s(u1, 0), Paint()
      ..color = colors.outline
      ..strokeWidth = 1.5);

    // barras
    for (var i = 0; i < dr.bars.length; i++) {
      final b = dr.bars[i];
      final a = dr.nodes[b.a], c = dr.nodes[b.b];
      final pa = s(a.u, a.v), pc = s(c.u, c.v);
      final sel = identical(b, selBar);
      final col = roleColor(b.role);
      if (sel) {
        canvas.drawLine(pa, pc, Paint()
          ..color = colors.primary.withValues(alpha: 0.35)
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round);
      }
      canvas.drawLine(pa, pc, Paint()
        ..color = col
        ..strokeWidth = b.role == MemberRole.baluster ? 2 : 4
        ..strokeCap = StrokeCap.round);
      if (b.hinged) {
        final d = (pc - pa);
        final l = d.distance;
        if (l > 20) {
          final dir = d / l;
          for (final p in [pa + dir * 8, pc - dir * 8]) {
            canvas.drawCircle(p, 3.5, Paint()..color = colors.surface);
            canvas.drawCircle(p, 3.5, Paint()
              ..color = col
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5);
          }
        }
      }
      // cota de la barra (y perfil fijado)
      final len = dr.barLength(b);
      if ((pc - pa).distance > 46 || sel) {
        final mid = (pa + pc) / 2;
        final d = pc - pa;
        final nrm = d.distance < 1 ? const Offset(0, -1) : Offset(-d.dy, d.dx) / d.distance;
        final label = b.profile.isEmpty ? '${_n(len)} m' : '${_n(len)} m · ${b.profile}';
        _text(canvas, label, mid, away: nrm.dy > 0 ? -nrm : nrm, size: 10.5, color: col, bg: colors.surface.withValues(alpha: 0.85));
      }
    }
    // nudos y apoyos
    for (var i = 0; i < dr.nodes.length; i++) {
      final n = dr.nodes[i];
      final p = s(n.u, n.v);
      final sel = i == selNode;
      switch (n.support) {
        case DrawSupport.fixed:
          final r = Rect.fromCenter(center: p + const Offset(0, 4), width: 26, height: 8);
          canvas.drawRect(r, Paint()..color = colors.onSurface);
          for (var k = 0; k < 5; k++) {
            final x = r.left + k * 6.0;
            canvas.drawLine(Offset(x, r.bottom), Offset(x - 5, r.bottom + 6), Paint()
              ..color = colors.onSurface
              ..strokeWidth = 1);
          }
        case DrawSupport.pinned:
          final path = Path()
            ..moveTo(p.dx, p.dy)
            ..lineTo(p.dx - 9, p.dy + 13)
            ..lineTo(p.dx + 9, p.dy + 13)
            ..close();
          canvas.drawPath(path, Paint()
            ..color = colors.onSurface
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6);
          canvas.drawLine(Offset(p.dx - 12, p.dy + 15), Offset(p.dx + 12, p.dy + 15), Paint()
            ..color = colors.onSurface
            ..strokeWidth = 1.5);
        case DrawSupport.none:
          break;
      }
      canvas.drawCircle(p, sel ? 7 : 4.5, Paint()..color = sel ? colors.primary : colors.onSurface);
      canvas.drawCircle(p, sel ? 4 : 2.5, Paint()..color = colors.surface);
      if (sel) {
        _text(canvas, '(${_n(n.u)}; ${_n(n.v)})', p + const Offset(0, -18), bg: colors.surface.withValues(alpha: 0.9));
      }
    }
    // cotas generales (ancho y alto)
    if (dr.nodes.length >= 2) {
      final ua = dr.uMin, ub = dr.uMax, top = dr.vMax, low = math.min(0.0, dr.vMin);
      final y = s(0, low).dy + 34;
      final dim = Paint()
        ..color = colors.tertiary
        ..strokeWidth = 1;
      if (ub - ua > 0.01) {
        canvas.drawLine(Offset(s(ua, 0).dx, y), Offset(s(ub, 0).dx, y), dim);
        for (final u in [ua, ub]) {
          canvas.drawLine(Offset(s(u, 0).dx, y - 5), Offset(s(u, 0).dx, y + 5), dim);
        }
        _text(canvas, '${_n(ub - ua)} m', Offset((s(ua, 0).dx + s(ub, 0).dx) / 2, y + 10), color: colors.tertiary, size: 12);
      }
      if (top - low > 0.01) {
        final x = s(ua, 0).dx - 34;
        canvas.drawLine(Offset(x, s(0, low).dy), Offset(x, s(0, top).dy), dim);
        for (final v in [low, top]) {
          canvas.drawLine(Offset(x - 5, s(0, v).dy), Offset(x + 5, s(0, v).dy), dim);
        }
        _text(canvas, '${_n(top - low)} m', Offset(x, (s(0, low).dy + s(0, top).dy) / 2), color: colors.tertiary, size: 12,
            bg: colors.surface.withValues(alpha: 0.9));
      }
      if (dr.frames > 1) {
        _text(canvas, '× ${dr.frames} pórticos cada ${_n(dr.spacing)} m', Offset((s(ua, 0).dx + s(ub, 0).dx) / 2, y + 26),
            color: colors.tertiary, size: 11);
      }
    }
    // barra en curso
    final pv = preview ?? (tapStart != null && hover != null ? (tapStart!, hover!) : null);
    if (pv != null) {
      final (a, b) = pv;
      final pa = s(a.dx, a.dy), pb = s(b.dx, b.dy);
      canvas.drawLine(pa, pb, Paint()
        ..color = colors.primary
        ..strokeWidth = 3);
      final l = (b - a).distance;
      final ang = math.atan2(b.dy - a.dy, b.dx - a.dx) * 180 / math.pi;
      _text(canvas, '${_n(l)} m · ${_n(ang, 0)}°', pb + const Offset(0, -20), color: colors.primary, size: 12,
          bg: colors.surface.withValues(alpha: 0.9));
    }
    if (tapStart != null) canvas.drawCircle(s(tapStart!.dx, tapStart!.dy), 6, Paint()..color = colors.primary);
    if (hover != null && preview == null) {
      canvas.drawCircle(s(hover!.dx, hover!.dy), 3, Paint()..color = colors.primary.withValues(alpha: 0.6));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
