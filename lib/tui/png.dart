// Codificador PNG mínimo (RGBA de 8 bits, sin filtros) para la TUI y el modo servidor.
import 'dart:io';
import 'dart:typed_data';

final _crcTable = () {
  final t = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    t[n] = c;
  }
  return t;
}();

int _crc(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// PNG de [rgba] (width × height × 4 bytes).
Uint8List encodePng(Uint8List rgba, int width, int height) {
  final raw = BytesBuilder(copy: false);
  final row = width * 4;
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // sin filtro
    raw.add(Uint8List.sublistView(rgba, y * row, (y + 1) * row));
  }
  final out = BytesBuilder(copy: false)..add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    final td = [...type.codeUnits, ...data];
    final crc = ByteData(4)..setUint32(0, _crc(td));
    out
      ..add(len.buffer.asUint8List())
      ..add(td)
      ..add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bits
    ..setUint8(9, 6) // RGBA
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', ZLibCodec(level: 6).encode(raw.takeBytes()));
  chunk('IEND', const []);
  return out.takeBytes();
}
