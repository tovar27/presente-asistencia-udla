// Servicio encargado de validar y registrar la asistencia del estudiante en clase:
// comprueba que la sesión esté activa, verifica el código QR o token de 6 dígitos,
// evita registros duplicados y determina si llegó a tiempo o con retardo.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

// Modelo con el resultado de la validación y los datos de puntualidad del registro
class ResultadoAsistencia {
  final bool exito;
  final String mensaje;
  final bool fueRetardo;
  final DateTime? horaMarcacion;
  final DateTime? horaInicioRegistro;
  final int toleranciaMin;

  const ResultadoAsistencia({
    required this.exito,
    required this.mensaje,
    this.fueRetardo = false,
    this.horaMarcacion,
    this.horaInicioRegistro,
    this.toleranciaMin = 15,
  });
}

class ServicioAsistencia {
  // Limpia espacios o símbolos del código leído o digitado para compararlo en mayúsculas
  static String _normalizarCodigo(String valor) {
    return valor.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
  }

  // Valida la sesión en vivo, el código QR o token y bloquea duplicados antes de guardar
  // la asistencia en la ruta cursos/{cursoId}/sesiones/{sesionId}/asistencias/{documento}.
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
      // Obtiene el perfil del estudiante para usar su documento de identidad como llave única
      final DocumentSnapshot perfilSnap = await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(usuario.uid)
          .get();

      if (!perfilSnap.exists || perfilSnap.data() == null) {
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

      // Consulta el estado actual de la sesión en Firestore para confirmar que esté abierta
      final DocumentReference cursoRef = FirebaseFirestore.instance
          .collection('cursos')
          .doc(cursoId);
      final DocumentReference sesionRef = cursoRef
          .collection('sesiones')
          .doc(sesionId);
      final DocumentSnapshot sesionSnap = await sesionRef.get();

      if (!sesionSnap.exists || sesionSnap.data() == null) {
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

      // Verifica que el código QR o token ingresado coincida con el proyectado por el docente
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

      // Comprueba si el estudiante ya marcó asistencia en esta sesión para evitar duplicados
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

      // Calcula si la marcación entra dentro de los minutos de tolerancia o cuenta como retardo
      final DateTime ahora = DateTime.now();
      final int toleranciaMin = (datosSesion['tolerancia'] is num)
          ? (datosSesion['tolerancia'] as num).toInt()
          : 15;
      bool fueRetardo = false;
      DateTime? horaInicio;

      if (datosSesion['horaInicioRegistro'] is Timestamp) {
        horaInicio = (datosSesion['horaInicioRegistro'] as Timestamp).toDate();
        final DateTime limite = horaInicio.add(
          Duration(minutes: toleranciaMin),
        );
        fueRetardo = ahora.isAfter(limite);
      }

      final String estadoFinal = fueRetardo ? 'retardo' : 'presente';

      // Guarda el registro de asistencia compatible con el panel en vivo del docente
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
      });

      return ResultadoAsistencia(
        exito: true,
        mensaje: fueRetardo
            ? '¡Asistencia registrada con retardo!'
            : '¡Asistencia registrada a tiempo!',
        fueRetardo: fueRetardo,
        horaMarcacion: ahora,
        horaInicioRegistro: horaInicio,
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
}
