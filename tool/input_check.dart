// Verifica que los bloques INPUT se arman con el formato de Windows (64 bits).
import 'dart:ffi';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

void main() {
  final p = calloc<Uint8>(80);
  final bd = ByteData.sublistView(p.asTypedList(80));
  // mouse: mover 5,-3
  bd.setUint32(0, 0, Endian.little);
  bd.setInt32(8, 5, Endian.little);
  bd.setInt32(12, -3, Endian.little);
  bd.setUint32(20, 1, Endian.little);
  // teclado: 'ñ' unicode
  bd.setUint32(40, 1, Endian.little);
  bd.setUint16(50, 'ñ'.codeUnitAt(0), Endian.little);
  bd.setUint32(52, 4, Endian.little);
  final raw = p.asTypedList(80);
  final ok = raw[8] == 5 && raw[12] == 0xFD && raw[40] == 1 && raw[50] == 0xF1 && raw[52] == 4;
  print('Escritura en memoria nativa: ${ok ? "OK" : "FALLA"}');
  calloc.free(p);
  if (!ok) throw Exception('formato INPUT incorrecto');
}
