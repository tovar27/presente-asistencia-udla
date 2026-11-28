import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';

class ResultadoAsistencia {
  final bool exito;
  final String mensaje;
  final bool fueRetardo;
  final DateTime? horaMarcacion;
  final int toleranciaMin;

  const ResultadoAsistencia({
    required this.exito,
    required this.mensaje,
    this.fueRetardo = false,
    this.horaMarcacion,
    this.toleranciaMin = 15,
  });
}

class ServicioAsistencia {
  // Coordenadas centrales Campus Porvenir - Universidad de la Amazonia (Florencia)
  static const double _latitudCampus = 1.6202;
  static const double _longitudCampus = -75.6062;
  static const double _radioMaximoMetros = 180.0;

  static String _normalizarCodigo(String valor) {
    return valor.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
  }

  /// Valida sesión en vivo, código QR/Token, perímetro GPS y duplicados,
  /// registrando el documento en cursos/{cursoId}/sesiones/{sesionId}/asistencias/{documento}.
  static Future<ResultadoAsistencia> registrarAsistencia({
    required String cursoId,
    required String sesionId,
    required String codigoIngresado,
    required String metodo, // 'qr' o 'token'
  }) async {
    final User? usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) {
      return const ResultadoAsistencia(
        exito: false,
        mensaje: 'No se encontró una sesión de usuario activa.',
      );
    }

    try {
      // 1. Obtener perfil real del estudiante (documento como llave única)
      final DocumentSnapshot perfilSnap = await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(usuario.uid)
          .get();

      if (!perfilSnap.exists) {
        return const ResultadoAsistencia(
          exito: false,
          mensaje:
              'No se encontró tu perfil de estudiante en la base de datos.',
        );
      }

      final Map<String, dynamic> datosPerfil =
          perfilSnap.data() as Map<String, dynamic>;
      final String documento = (datosPerfil['documento'] ?? '')
          .toString()
          .trim();
      final String nombre =
          (datosPerfil['nombre'] ?? usuario.displayName ?? 'Estudiante')
              .toString()
              .trim();
      final String correo = (datosPerfil['correo'] ?? usuario.email ?? '')
          .toString()
          .trim()
          .toLowerCase();

      if (documento.isEmpty) {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'Tu cuenta no tiene número de documento configurado.',
        );
      }

      // 2. Verificar configuración del curso (requiereGPS)
      final DocumentReference cursoRef = FirebaseFirestore.instance
          .collection('cursos')
          .doc(cursoId);
      final DocumentSnapshot cursoSnap = await cursoRef.get();
      final Map<String, dynamic> datosCurso = cursoSnap.exists
          ? (cursoSnap.data() as Map<String, dynamic>)
          : {};
      final bool requiereGPS = datosCurso['requiereGPS'] is bool
          ? datosCurso['requiereGPS'] as bool
          : true;

      Map<String, dynamic> infoGPS = {
        'requerido': requiereGPS,
        'verificado': !requiereGPS,
      };

      if (requiereGPS) {
        final ResultadoAsistencia? errorGPS = await _validarPerimetroGPS(
          infoGPS,
        );
        if (errorGPS != null) return errorGPS;
      }

      // 3. Consultar estado en vivo de la sesión (evita códigos rotados o clases cerradas)
      final DocumentReference sesionRef = cursoRef
          .collection('sesiones')
          .doc(sesionId);
      final DocumentSnapshot sesionSnap = await sesionRef.get();

      if (!sesionSnap.exists) {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'La sesión de clase ya no está disponible.',
        );
      }

      final Map<String, dynamic> datosSesion =
          sesionSnap.data() as Map<String, dynamic>;
      final String estadoSesion = (datosSesion['estado'] ?? '')
          .toString()
          .toLowerCase();

      if (estadoSesion == 'pausado') {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'El docente pausó temporalmente el registro. Espera a que lo reanude.',
        );
      }

      if (estadoSesion != 'activa' && estadoSesion != 'abierta') {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'Esta sesión ya fue finalizada por el docente.',
        );
      }

      // 4. Validar coincidencia exacta normalizada entre QR y Token de 6 dígitos
      final String codigoReal = _normalizarCodigo(
        (datosSesion['codigoQR'] ?? '').toString(),
      );
      final String codigoRecibido = _normalizarCodigo(codigoIngresado);

      if (codigoReal.isEmpty || codigoRecibido != codigoReal) {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'Código inválido o expirado por rotación. Verifica el proyectado en aula.',
        );
      }

      // 5. Bloquear duplicados usando el documento del estudiante como ID
      final DocumentReference asistenciaRef = sesionRef
          .collection('asistencias')
          .doc(documento);
      final DocumentSnapshot asistenciaPrevia = await asistenciaRef.get();

      if (asistenciaPrevia.exists) {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'Ya registraste tu asistencia en esta sesión.',
        );
      }

      // 6. Calcular puntualidad ('presente' vs 'retardo') según tolerancia
      final DateTime ahora = DateTime.now();
      final int toleranciaMin = (datosSesion['tolerancia'] is num)
          ? (datosSesion['tolerancia'] as num).toInt()
          : 15;
      bool fueRetardo = false;

      if (datosSesion['horaInicioRegistro'] is Timestamp) {
        final DateTime inicio = (datosSesion['horaInicioRegistro'] as Timestamp)
            .toDate();
        final DateTime limite = inicio.add(Duration(minutes: toleranciaMin));
        fueRetardo = ahora.isAfter(limite);
      }

      final String estadoFinal = fueRetardo ? 'retardo' : 'presente';

      // 7. Guardar registro compatible con el monitoreo en vivo del Docente
      await asistenciaRef.set({
        'uid': usuario.uid,
        'documento': documento,
        'nombre': nombre,
        'correo': correo,
        'codigo': documento,
        'estado': estadoFinal,
        'metodo': metodo,
        'horaRegistro': FieldValue.serverTimestamp(),
        'horaMarcacion': FieldValue.serverTimestamp(),
        'validacionGPS': infoGPS,
      });

      return ResultadoAsistencia(
        exito: true,
        mensaje: fueRetardo
            ? 'Asistencia registrada con retardo.'
            : '¡Asistencia registrada a tiempo!',
        fueRetardo: fueRetardo,
        horaMarcacion: ahora,
        toleranciaMin: toleranciaMin,
      );
    } on FirebaseException catch (e) {
      return ResultadoAsistencia(
        exito: false,
        mensaje: 'Error de Firestore (${e.code}) al registrar asistencia.',
      );
    } catch (_) {
      return const ResultadoAsistencia(
        exito: false,
        mensaje: 'Ocurrió un error inesperado al validar la asistencia.',
      );
    }
  }

  static Future<ResultadoAsistencia?> _validarPerimetroGPS(
    Map<String, dynamic> infoGPS,
  ) async {
    try {
      final bool servicioActivo = await Geolocator.isLocationServiceEnabled();
      if (!servicioActivo) {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'Activa el GPS de tu dispositivo para registrar asistencia.',
        );
      }

      LocationPermission permiso = await Geolocator.checkPermission();
      if (permiso == LocationPermission.denied) {
        permiso = await Geolocator.requestPermission();
      }

      if (permiso == LocationPermission.denied ||
          permiso == LocationPermission.deniedForever) {
        return const ResultadoAsistencia(
          exito: false,
          mensaje: 'Permiso de ubicación denegado. Habilítalo para validar asistencia en campus.',
        );
      }

      final Position posicion = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );

      final double distancia = Geolocator.distanceBetween(
        posicion.latitude,
        posicion.longitude,
        _latitudCampus,
        _longitudCampus,
      );

      if (distancia > _radioMaximoMetros) {
        return ResultadoAsistencia(
          exito: false,
          mensaje:
              'Estás a ${distancia.round()}m del Campus Florencia (máximo permitido: 150m).',
        );
      }

      infoGPS['verificado'] = true;
      infoGPS['distanciaMetros'] = double.parse(distancia.toStringAsFixed(1));
      return null;
    } catch (_) {
      return const ResultadoAsistencia(
        exito: false,
        mensaje: 'No se pudo obtener tu ubicación GPS. Intenta nuevamente o usa el respaldo.',
      );
    }
  }
}
