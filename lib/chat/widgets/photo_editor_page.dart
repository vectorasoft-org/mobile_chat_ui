import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../services/chat_localizations.dart';

/// A Telegram-style, pre-send photo editor. The user draws, highlights, adds
/// movable text and rotates the picked/taken photo BEFORE it is sent; Done
/// flattens the result to PNG bytes, Cancel discards.
///
/// Pure Flutter, no extra dependency: strokes are a [CustomPainter], text is
/// draggable widgets, and the flattened image is read back with
/// [RenderRepaintBoundary.toImage]. The whole editable surface keeps the
/// photo's own aspect ratio so what is captured matches what is shown.
class PhotoEditorPage extends StatefulWidget {
  final Uint8List imageBytes;

  const PhotoEditorPage({super.key, required this.imageBytes});

  /// Opens the editor full-screen over [context]. Resolves to the edited PNG
  /// bytes on Done, or `null` if the user cancelled — in which case the caller
  /// must NOT send anything.
  static Future<Uint8List?> edit(BuildContext context, Uint8List bytes) {
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute<Uint8List>(
        fullscreenDialog: true,
        builder: (_) => PhotoEditorPage(imageBytes: bytes),
      ),
    );
  }

  @override
  State<PhotoEditorPage> createState() => _PhotoEditorPageState();
}

enum _Tool { pen, highlighter, text }

/// One freehand line. A whole stroke is one [Path] drawn once, so a translucent
/// highlighter keeps an even alpha instead of darkening where it overlaps
/// itself.
class _Stroke {
  final List<Offset> points;
  final Color color;
  final double width;
  final bool highlight;

  _Stroke(this.color, this.width, this.highlight) : points = <Offset>[];
}

/// A movable, re-editable text label, positioned by its top-left corner in the
/// editable surface's own pixels.
class _TextItem {
  String text;
  Offset pos;
  Color color;
  double fontSize;

  _TextItem(this.text, this.pos, this.color, this.fontSize);
}

/// An edit in creation order, so Undo removes the most recent one whether it
/// was a stroke or a text.
class _Op {
  final _Stroke? stroke;
  final _TextItem? text;

  _Op.stroke(this.stroke) : text = null;
  _Op.text(this.text) : stroke = null;
}

class _PhotoEditorPageState extends State<PhotoEditorPage> {
  final GlobalKey _boundaryKey = GlobalKey();

  final List<_Op> _ops = <_Op>[];
  _Stroke? _current;

  _Tool _tool = _Tool.pen;
  Color _color = const Color(0xFFFF3B30); // red
  double _penWidth = 5;
  bool _rendering = false;
  int _quarterTurns = 0;

  /// The editable surface's on-screen size (the frame text and strokes live
  /// in), set on each layout. Default text size and bounds clamping read it.
  Size _childSize = Size.zero;

  /// A text's size when a pinch-to-scale gesture began.
  double _scaleStartFont = 0;

  double _imgWidth = 1;
  double _imgHeight = 1;
  bool _sized = false;

  static const List<Color> _palette = <Color>[
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFFFF3B30),
    Color(0xFFFF9500),
    Color(0xFFFFCC00),
    Color(0xFF34C759),
    Color(0xFF007AFF),
    Color(0xFFAF52DE),
  ];

  static const List<double> _widths = <double>[3, 6, 11];

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    final ui.Image img = await decodeImageFromList(widget.imageBytes);
    if (!mounted) return;
    setState(() {
      _imgWidth = img.width.toDouble();
      _imgHeight = img.height.toDouble();
      _sized = true;
    });
    img.dispose();
  }

  List<_Stroke> get _strokes => <_Stroke>[
        for (final op in _ops)
          if (op.stroke != null) op.stroke!,
      ];

  List<_TextItem> get _texts => <_TextItem>[
        for (final op in _ops)
          if (op.text != null) op.text!,
      ];

  bool get _canUndo => _ops.isNotEmpty;

  void _undo() {
    if (_ops.isEmpty) return;
    setState(() => _ops.removeLast());
  }

  double get _effectiveWidth =>
      _tool == _Tool.highlighter ? _penWidth * 3.2 : _penWidth;

  void _onPanStart(DragStartDetails d) {
    if (_tool == _Tool.text) return;
    final stroke = _Stroke(_color, _effectiveWidth, _tool == _Tool.highlighter)
      ..points.add(d.localPosition);
    setState(() => _current = stroke);
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final c = _current;
    if (c == null) return;
    setState(() => c.points.add(d.localPosition));
  }

  void _onPanEnd(DragEndDetails d) {
    final c = _current;
    if (c == null) return;
    setState(() {
      _ops.add(_Op.stroke(c));
      _current = null;
    });
  }

  void _onTapUp(TapUpDetails d) {
    if (_tool != _Tool.text) return;
    _editText(null, d.localPosition);
  }

  Future<void> _editText(_TextItem? existing, Offset? at) async {
    final controller = TextEditingController(text: existing?.text ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ChatLocalizations.text(ctx, 'editText')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: null,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: ChatLocalizations.text(ctx, 'editTextHint'),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ChatLocalizations.text(ctx, 'cancelButton')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(ChatLocalizations.text(ctx, 'editDone')),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (existing != null) {
        if (result.isEmpty) {
          _ops.removeWhere((op) => op.text == existing);
        } else {
          existing.text = result;
          existing.color = _color;
        }
      } else if (result.isNotEmpty && at != null) {
        final fontSize = _defaultFontSize();
        final pos = _clampInside(at, _measureText(result, fontSize));
        _ops.add(_Op.text(_TextItem(result, pos, _color, fontSize)));
      }
    });
  }

  /// Default text size, driven by the surface width so the flattened result is
  /// always the same fraction of the photo (~width / 18) whatever the screen
  /// size — short text fits without running off the edge. The web editor uses
  /// the same fraction of the image width.
  double _defaultFontSize() {
    final w = _childSize.width > 0 ? _childSize.width : 320.0;
    return (w / 18).clamp(14.0, w / 6);
  }

  /// Measured size of [text] at [fontSize], in the surface's own pixels, so a
  /// new label can be kept inside the photo.
  Size _measureText(String text, double fontSize) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fontSize, height: 1.1),
      ),
      textDirection: TextDirection.ltr,
    )..layout(
        maxWidth: _childSize.width > 0 ? _childSize.width : double.infinity,
      );
    return tp.size;
  }

  /// Keeps a new label's box inside the photo, with a small margin.
  Offset _clampInside(Offset pos, Size size) {
    const m = 6.0;
    final maxX = math.max(m, _childSize.width - size.width - m);
    final maxY = math.max(m, _childSize.height - size.height - m);
    return Offset(pos.dx.clamp(m, maxX), pos.dy.clamp(m, maxY));
  }

  Future<void> _done() async {
    if (_rendering) return;
    setState(() => _rendering = true);
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      // Capture at roughly the photo's native resolution.
      final displayWidth = boundary.size.width;
      final ratio = displayWidth <= 0
          ? 1.0
          : (_imgWidth / displayWidth).clamp(1.0, 4.0);
      final ui.Image image = await boundary.toImage(pixelRatio: ratio);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted) return;
      Navigator.of(context).pop(data?.buffer.asUint8List());
    } catch (_) {
      if (mounted) setState(() => _rendering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _topBar(),
            Expanded(
              child: _sized
                  ? LayoutBuilder(builder: _buildCanvasArea)
                  : const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
            ),
            _toolBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvasArea(BuildContext context, BoxConstraints cons) {
    final bool rotated = _quarterTurns.isOdd;
    final double aspect =
        rotated ? _imgHeight / _imgWidth : _imgWidth / _imgHeight;
    double w = cons.maxWidth;
    double h = w / aspect;
    if (h > cons.maxHeight) {
      h = cons.maxHeight;
      w = h * aspect;
    }
    // The frame text and strokes live in is the child of the RotatedBox, whose
    // size is swapped for a quarter turn. Sizing and clamping read it.
    _childSize = rotated ? Size(h, w) : Size(w, h);
    return Center(
      child: SizedBox(
        width: w,
        height: h,
        child: RepaintBoundary(
          key: _boundaryKey,
          child: RotatedBox(
            quarterTurns: _quarterTurns,
            // Inside the rotation the surface always carries the photo's own
            // aspect ratio, so the image fills it without distortion and every
            // stroke / text coordinate is in this one frame.
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Image.memory(
                  widget.imageBytes,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                ),
                CustomPaint(
                  size: Size.infinite,
                  painter: _StrokePainter(_strokes, _current),
                ),
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: _onPanStart,
                    onPanUpdate: _onPanUpdate,
                    onPanEnd: _onPanEnd,
                    onTapUp: _onTapUp,
                  ),
                ),
                for (final t in _texts) _textWidget(t),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _textWidget(_TextItem t) {
    return Positioned(
      left: t.pos.dx,
      top: t.pos.dy,
      child: GestureDetector(
        // Tap re-edits; one finger drags; a two-finger pinch scales the label.
        onTap: () => _editText(t, null),
        onScaleStart: (_) => _scaleStartFont = t.fontSize,
        onScaleUpdate: (d) => setState(() {
          if (d.scale != 1.0) {
            t.fontSize = (_scaleStartFont * d.scale)
                .clamp(10.0, math.max(20.0, _childSize.width / 3));
          }
          t.pos += d.focalPointDelta;
        }),
        child: Text(
          t.text,
          style: TextStyle(
            color: t.color,
            fontSize: t.fontSize,
            height: 1.1,
            shadows: const <Shadow>[
              Shadow(blurRadius: 4, color: Color(0x66000000)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: <Widget>[
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            tooltip: ChatLocalizations.text(context, 'cancelButton'),
            onPressed:
                _rendering ? null : () => Navigator.of(context).maybePop(),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.undo, color: Colors.white),
            tooltip: ChatLocalizations.text(context, 'editUndo'),
            onPressed: _canUndo && !_rendering ? _undo : null,
          ),
          IconButton(
            icon: const Icon(Icons.rotate_90_degrees_ccw, color: Colors.white),
            tooltip: ChatLocalizations.text(context, 'editRotate'),
            onPressed: _rendering
                ? null
                : () => setState(() => _quarterTurns = (_quarterTurns + 3) % 4),
          ),
          TextButton(
            onPressed: _rendering ? null : _done,
            child: _rendering
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    ChatLocalizations.text(context, 'editDone'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _toolBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      color: Colors.black,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: <Widget>[
                for (final c in _palette) _swatch(c),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              _toolButton(_Tool.pen, Icons.edit, 'editDraw'),
              _toolButton(_Tool.highlighter, Icons.brush, 'editHighlight'),
              _toolButton(_Tool.text, Icons.title, 'editTextTool'),
              _widthButton(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _swatch(Color c) {
    final bool on = c == _color;
    return GestureDetector(
      onTap: () => setState(() => _color = c),
      child: Container(
        width: 32,
        height: 32,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(
            color: on ? Colors.white : Colors.white24,
            width: on ? 3 : 1,
          ),
        ),
      ),
    );
  }

  Widget _toolButton(_Tool tool, IconData icon, String key) {
    final bool on = _tool == tool;
    return IconButton(
      icon: Icon(icon, color: on ? Colors.white : Colors.white54),
      tooltip: ChatLocalizations.text(context, key),
      onPressed: () => setState(() => _tool = tool),
    );
  }

  Widget _widthButton() {
    final int idx = _widths.indexOf(_penWidth);
    return IconButton(
      icon: const Icon(Icons.line_weight, color: Colors.white54),
      tooltip: ChatLocalizations.text(context, 'editStroke'),
      onPressed: () => setState(
        () => _penWidth = _widths[(idx + 1) % _widths.length],
      ),
    );
  }
}

class _StrokePainter extends CustomPainter {
  final List<_Stroke> strokes;
  final _Stroke? current;

  _StrokePainter(this.strokes, this.current);

  void _draw(Canvas canvas, _Stroke s) {
    if (s.points.isEmpty) return;
    final paint = Paint()
      ..color = s.highlight ? s.color.withValues(alpha: 0.38) : s.color
      ..strokeWidth = s.width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (s.points.length == 1) {
      canvas.drawPoints(ui.PointMode.points, s.points, paint);
      return;
    }
    final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
    for (int i = 1; i < s.points.length; i++) {
      path.lineTo(s.points[i].dx, s.points[i].dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _draw(canvas, s);
    }
    final c = current;
    if (c != null) _draw(canvas, c);
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}
