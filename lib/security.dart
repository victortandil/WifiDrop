import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart' as c;
import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/pointycastle.dart' show ECPrivateKey, ECPublicKey;

/// Identidad criptográfica del dispositivo y utilidades de emparejamiento.
///
/// - Cada dispositivo tiene un certificado propio (EC P-256) para su servidor TLS.
/// - Al emparejar, los dos muestran el mismo código de 6 dígitos (compromiso-revelación):
///   un intruso no puede hacer coincidir los códigos. Del emparejamiento sale:
///   la huella del certificado del otro (para fijarla) y una clave compartida (HMAC)
///   con la que cada pedido demuestra de quién viene.
class Security {
  static late String certPem;
  static late String keyPem;
  static late String fingerprint;
  /// Si el cifrado no pudo activarse, el motivo (se muestra en Configuración).
  static String? lastError;

  static Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    final certFile = File('${dir.path}${Platform.pathSeparator}identidad_cert.pem');
    final keyFile = File('${dir.path}${Platform.pathSeparator}identidad_key.pem');
    if (await certFile.exists() && await keyFile.exists()) {
      certPem = await certFile.readAsString();
      keyPem = await keyFile.readAsString();
    } else {
      // La primera vez: generar en otro hilo (unos segundos en equipos lentos)
      final (cert, key) = await Isolate.run(_generate);
      certPem = cert;
      keyPem = key;
      await keyFile.writeAsString(keyPem, flush: true);
      await certFile.writeAsString(certPem, flush: true);
    }
    fingerprint = fpOfDer(_pemToDer(certPem));
  }

  static (String, String) _generate() {
    final pair = CryptoUtils.generateEcKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;
    final csr = X509Utils.generateEccCsrPem({'CN': 'WiFiDrop'}, priv, pub);
    final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 3650 * 3);
    return (cert, CryptoUtils.encodeEcPrivateKeyToPem(priv));
  }

  /// Extrae el contenido binario de un PEM (tolera saltos de línea \n o \r\n).
  static Uint8List _pemToDer(String pem) {
    final m = RegExp(r'-----BEGIN [^-]+-----([\s\S]*?)-----END [^-]+-----').firstMatch(pem);
    final body = (m?.group(1) ?? pem).replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');
    return base64Decode(body);
  }

  static String fpOfDer(List<int> der) => c.sha256.convert(der).toString();

  static SecurityContext serverContext() => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(certPem))
    ..usePrivateKeyBytes(utf8.encode(keyPem));

  static String randomHex(int bytes) {
    final r = Random.secure();
    return List.generate(bytes, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static String sha256Hex(String s) => c.sha256.convert(utf8.encode(s)).toString();

  /// Código de 6 dígitos que ambos muestran. fpR = huella del que responde, fpI = del que inicia.
  static String pairingCode(String fpR, String fpI, String nR, String nI) {
    final h = c.sha256.convert(utf8.encode('wifidrop-pair|$fpR|$fpI|$nR|$nI')).bytes;
    final n = ((h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3]) & 0x7fffffff;
    return (n % 1000000).toString().padLeft(6, '0');
  }

  /// Clave compartida que queda después de emparejar.
  static String pairingKey(String fpR, String fpI, String nR, String nI) =>
      c.sha256.convert(utf8.encode('wifidrop-key|$fpR|$fpI|$nR|$nI')).toString();

  /// Firma de un pedido: "id.timestamp.hmac".
  static String authHeader(String myId, String key, String method, String path) {
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final mac = c.Hmac(c.sha256, utf8.encode(key)).convert(utf8.encode('$myId|$ts|$method|$path')).toString();
    return '$myId.$ts.$mac';
  }

  /// Verifica la firma; devuelve el id del emisor si es válida.
  static String? verifyAuth(String? header, String Function(String id)? keyOf, String method, String path) {
    if (header == null || keyOf == null) return null;
    final parts = header.split('.');
    if (parts.length != 3) return null;
    final id = parts[0];
    final ts = int.tryParse(parts[1]) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if ((now - ts).abs() > 600) return null; // relojes muy desfasados o pedido viejo
    final key = keyOf(id);
    if (key.isEmpty) return null;
    final mac = c.Hmac(c.sha256, utf8.encode(key)).convert(utf8.encode('$id|$ts|$method|$path')).toString();
    return mac == parts[2] ? id : null;
  }
}
