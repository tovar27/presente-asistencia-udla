import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Gestiona en almacenamiento local si la sesión de Firebase Auth debe
/// mantenerse activa entre reinicios de la aplicación, usando path_provider
/// para no depender de paquetes externos adicionales.
class PreferenciasSesion {
  static const String _nombreArchivo = 'presente_recordar_sesion.flag';
  static bool _cacheWeb = true;

  static Future<File> _obtenerArchivo() async {
    final Directory directorio = await getApplicationDocumentsDirectory();
    return File('${directorio.path}/$_nombreArchivo');
  }

  /// Guarda la elección del checkbox "Recordar sesión" tras iniciar sesión
  /// o completar la verificación de cuenta.
  static Future<void> guardarRecordarSesion(bool recordar) async {
    if (kIsWeb) {
      _cacheWeb = recordar;
      return;
    }
    try {
      final File archivo = await _obtenerArchivo();
      await archivo.writeAsString(recordar ? '1' : '0', flush: true);
    } catch (_) {
      // Si el sistema de archivos no responde, no bloqueamos el flujo de acceso.
    }
  }

  /// Retorna true si la sesión persistida en FirebaseAuth debe conservarse
  /// al abrir la aplicación en frío.
  static Future<bool> debeRecordarSesion() async {
    if (kIsWeb) return _cacheWeb;
    try {
      final File archivo = await _obtenerArchivo();
      if (!await archivo.exists()) return true;
      final String contenido = await archivo.readAsString();
      return contenido.trim() == '1';
    } catch (_) {
      return true;
    }
  }
}
