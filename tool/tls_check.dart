// Diagnóstico: genera la identidad como la app y prueba un servidor TLS + cliente.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:basic_utils/basic_utils.dart';
import 'package:pointycastle/pointycastle.dart' show ECPrivateKey, ECPublicKey, RSAPrivateKey, RSAPublicKey;

Future<bool> probar(String nombre, String cert, String key) async {
  print('==== $nombre ====');
  print('PEM con \\r: ${cert.contains('\r')}');
  try {
    final viejo = cert.split('\n').where((l) => !l.startsWith('-----') && l.trim().isNotEmpty).join().trim();
    base64Decode(viejo);
    print('huella con el método viejo: OK');
  } catch (e) {
    print('huella con el método viejo: ERROR $e');
  }
  print(cert.split('\n').first);
  print(key.split('\n').first);
  try {
    final ctx = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(cert))
      ..usePrivateKeyBytes(utf8.encode(key));
    print('contexto OK');
    final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, ctx);
    print('bindSecure OK puerto ${server.port}');
    server.listen((r) => r.response
      ..write('hola')
      ..close());
    final c = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..badCertificateCallback = (cert, h, p) {
        print('certificado visto: ${cert.subject} der=${cert.der.length} bytes');
        return true;
      };
    final req = await c.getUrl(Uri.parse('https://127.0.0.1:${server.port}/'));
    final res = await req.close();
    print('respuesta: ${await utf8.decoder.bind(res).join()}');
    await server.close(force: true);
    c.close(force: true);
    print('RESULTADO $nombre: OK');
    return true;
  } catch (e, st) {
    print('RESULTADO $nombre: ERROR $e');
    print(st);
    return false;
  }
}

(String, String) generarEc() {
  final pair = CryptoUtils.generateEcKeyPair();
  final priv = pair.privateKey as ECPrivateKey;
  final pub = pair.publicKey as ECPublicKey;
  final csr = X509Utils.generateEccCsrPem({'CN': 'WiFiDrop'}, priv, pub);
  final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 3650 * 3);
  return (cert, CryptoUtils.encodeEcPrivateKeyToPem(priv));
}

Future<void> main() async {
  // 0) Igual que la app: generar en otro hilo (Isolate.run)
  try {
    final (cert, key) = await Isolate.run(generarEc);
    await probar('EC en Isolate', cert, key);
  } catch (e, st) {
    print('RESULTADO EC en Isolate: ERROR $e\n$st');
  }
  // 1) EC (como la app hoy)
  try {
    final pair = CryptoUtils.generateEcKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;
    final csr = X509Utils.generateEccCsrPem({'CN': 'WiFiDrop'}, priv, pub);
    final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 3650 * 3);
    await probar('EC', cert, CryptoUtils.encodeEcPrivateKeyToPem(priv));
  } catch (e, st) {
    print('RESULTADO EC: ERROR al generar $e\n$st');
  }
  // 2) RSA 2048 (alternativa)
  try {
    final sw = Stopwatch()..start();
    final pair = CryptoUtils.generateRSAKeyPair(keySize: 2048);
    print('RSA generado en ${sw.elapsedMilliseconds} ms');
    final priv = pair.privateKey as RSAPrivateKey;
    final pub = pair.publicKey as RSAPublicKey;
    final csr = X509Utils.generateRsaCsrPem({'CN': 'WiFiDrop'}, priv, pub);
    final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 3650 * 3);
    await probar('RSA', cert, CryptoUtils.encodeRSAPrivateKeyToPem(priv));
  } catch (e, st) {
    print('RESULTADO RSA: ERROR al generar $e\n$st');
  }
}
