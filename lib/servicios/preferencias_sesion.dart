// Servicio encargado de guardar y consultar en el almacenamiento local del dispositivo
// si el usuario marcó la opción de mantener su sesión iniciada al cerrar y volver a abrir la app.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class PreferenciasSesion {
  static const String _nombreArchivo = 'presente_recordar_sesion.flag';
  static bool _cacheWeb = true;

  // Obtiene la ruta del archivo local donde se guarda la preferencia de sesión
  static Future<File> _obtenerArchivo() async {
    final Directory directorio = await getApplicationDocumentsDirectory();
    return File('${directorio.path}/$_nombreArchivo');
  }

  // Guarda si el usuario eligió recordar su sesión al iniciar sesión o verificar su correo
  static Future<void> guardarRecordarSesion(bool recordar) async {
    if (kIsWeb) {
      _cacheWeb = recordar;
      return;
    }
    try {
      final File archivo = await _obtenerArchivo();
      await archivo.writeAsString(recordar ? '1' : '0', flush: true);
    } catch (_) {
      // Si el sistema de archivos no responde, no bloquea el flujo de acceso
    }
  }

  // Devuelve verdadero si la sesión guardada debe mantenerse activa al abrir la aplicación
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
