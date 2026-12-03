// Servicio centralizado de notificaciones locales y Firebase Cloud Messaging (FCM):
// gestiona permisos, tokens del dispositivo, avisos en tiempo real cuando un docente
// inicia una clase y recordatorios automáticos para docentes según su horario.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class ServicioNotificaciones {
  ServicioNotificaciones._();
  static final ServicioNotificaciones instancia = ServicioNotificaciones._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  // Canal de notificaciones en Android para alertas de clases activas
  static const AndroidNotificationChannel _canalClases =
      AndroidNotificationChannel(
        'presente_clases_activas',
        'Clases y Asistencia',
        description:
            'Avisos de inicio de clase y activación de asistencia en vivo.',
        importance: Importance.high,
      );

  bool _inicializado = false;
  bool _inicializando = false;
  void Function(Map<String, dynamic> data)? _alAbrirNotificacion;

  // Suscripciones en tiempo real para el módulo de estudiante
  StreamSubscription<DocumentSnapshot>? _subUsuarioEstudiante;
  StreamSubscription<QuerySnapshot>? _subInscripciones;
  final Map<String, StreamSubscription<QuerySnapshot>> _subsSesiones = {};
  final Set<String> _sesionesNotificadas = {};

  // Suscripciones y temporizador para el módulo de docente
  StreamSubscription<DocumentSnapshot>? _subUsuarioDocente;
  StreamSubscription<QuerySnapshot>? _subCursosDocente;
  Timer? _timerHorarioDocente;
  final Map<String, Map<String, dynamic>> _cursosDocenteCache = {};
  final Set<String> _recordatoriosClaseEnviados = {};
  bool _docenteAlertasClase = true;

  // Configura los canales locales, solicita permisos y registra los manejadores de mensajes
  Future<void> inicializar({
    void Function(Map<String, dynamic> data)? alAbrirNotificacion,
  }) async {
    if (kIsWeb) return;

    if (alAbrirNotificacion != null) {
      _alAbrirNotificacion = alAbrirNotificacion;
    }

    if (_inicializado) {
      unawaited(_sincronizarTokenUsuarioActual());
      return;
    }
    if (_inicializando) return;
    _inicializando = true;

    try {
      const AndroidInitializationSettings initAndroid =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const DarwinInitializationSettings initIOS = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      await _localNotifications.initialize(
        const InitializationSettings(android: initAndroid, iOS: initIOS),
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          if (response.payload != null && response.payload!.isNotEmpty) {
            _alAbrirNotificacion?.call(_parsearPayload(response.payload!));
          }
        },
      );

      final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
          _localNotifications
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();

      await androidPlugin?.createNotificationChannel(_canalClases);
      await androidPlugin?.requestNotificationsPermission();

      await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      _messaging.onTokenRefresh.listen(_guardarTokenEnFirestore);

      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final String titulo =
            message.notification?.title ??
            message.data['titulo']?.toString() ??
            'Aviso en Presente';
        final String cuerpo =
            message.notification?.body ??
            message.data['cuerpo']?.toString() ??
            'Tienes una nueva actualización de asistencia.';
        mostrarNotificacion(titulo: titulo, cuerpo: cuerpo, data: message.data);
      });

      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _alAbrirNotificacion?.call(message.data);
      });

      final RemoteMessage? mensajeInicial = await _messaging
          .getInitialMessage();
      if (mensajeInicial != null) {
        _alAbrirNotificacion?.call(mensajeInicial.data);
      }

      _inicializado = true;
      unawaited(_sincronizarTokenUsuarioActual());
    } catch (e) {
      debugPrint('Error inicializando notificaciones: $e');
    } finally {
      _inicializando = false;
    }
  }

  // Escucha en tiempo real para avisar al estudiante cuando se activa una sesión

  // Verifica las preferencias del estudiante y comienza a observar sus cursos inscritos
  void iniciarEscuchaEstudiante() {
    if (kIsWeb) return;
    detenerEscuchaEstudiante();

    final User? usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    _subUsuarioEstudiante = FirebaseFirestore.instance
        .collection('usuarios')
        .doc(usuario.uid)
        .snapshots()
        .listen((docSnap) {
          if (!docSnap.exists || docSnap.data() == null) return;
          final Map<String, dynamic> data =
              docSnap.data() as Map<String, dynamic>;

          final bool alertasActivas = data['alertasClases'] is bool
              ? data['alertasClases'] as bool
              : true;
          final String documento = (data['documento'] ?? '').toString().trim();

          if (!alertasActivas || documento.isEmpty) {
            _limpiarSuscripcionesCursosEstudiante();
            return;
          }

          _escucharCursosInscritos(documento);
        }, onError: (e) => debugPrint('Error escucha usuario estudiante: $e'));
  }

  // Observa las materias del estudiante para suscribirse a las sesiones de cada curso
  void _escucharCursosInscritos(String documento) {
    _subInscripciones?.cancel();
    _subInscripciones = FirebaseFirestore.instance
        .collectionGroup('estudiantes')
        .where('documento', isEqualTo: documento)
        .snapshots()
        .listen((inscSnap) {
          final Set<String> cursosActuales = {};

          for (final doc in inscSnap.docs) {
            final DocumentReference? refCurso = doc.reference.parent.parent;
            if (refCurso == null) continue;
            cursosActuales.add(refCurso.id);

            if (!_subsSesiones.containsKey(refCurso.id)) {
              _suscribirSesionesCurso(refCurso);
            }
          }

          final List<String> cursosEliminados = _subsSesiones.keys
              .where((id) => !cursosActuales.contains(id))
              .toList();
          for (final id in cursosEliminados) {
            _subsSesiones[id]?.cancel();
            _subsSesiones.remove(id);
          }
        }, onError: (e) => debugPrint('Error escucha inscripciones: $e'));
  }

  // Detecta nuevas sesiones activas en un curso y lanza una notificación local
  void _suscribirSesionesCurso(DocumentReference refCurso) {
    bool primeraCarga = true;

    _subsSesiones[refCurso.id] = refCurso
        .collection('sesiones')
        .where('estado', whereIn: ['activa', 'abierta'])
        .snapshots()
        .listen((sesionesSnap) async {
          if (primeraCarga) {
            primeraCarga = false;
            for (final doc in sesionesSnap.docs) {
              _sesionesNotificadas.add('${refCurso.id}_${doc.id}');
            }
            return;
          }

          for (final change in sesionesSnap.docChanges) {
            if (change.type == DocumentChangeType.removed) continue;

            final String sesionId = change.doc.id;
            final String claveUnica = '${refCurso.id}_$sesionId';
            if (_sesionesNotificadas.contains(claveUnica)) continue;

            _sesionesNotificadas.add(claveUnica);

            String nombreAsignatura = 'Clase iniciada';
            String detalleSalon = '';
            try {
              final DocumentSnapshot cursoSnap = await refCurso.get();
              if (cursoSnap.exists && cursoSnap.data() != null) {
                final Map<String, dynamic> cData =
                    cursoSnap.data() as Map<String, dynamic>;
                nombreAsignatura =
                    (cData['nombreAsignatura'] ?? 'Clase iniciada').toString();
                final String salon = (cData['salon'] ?? '').toString().trim();
                if (salon.isNotEmpty) {
                  detalleSalon = ' • $salon';
                }
              }
            } catch (_) {}

            await mostrarNotificacion(
              titulo: '$nombreAsignatura ha iniciado',
              cuerpo:
                  'El docente activó la clase$detalleSalon. Ya puedes registrar tu asistencia.',
              data: {
                'tipo': 'clase_activa',
                'cursoId': refCurso.id,
                'sesionId': sesionId,
              },
            );
          }
        }, onError: (e) => debugPrint('Error escucha sesiones curso: $e'));
  }

  // Cancela las suscripciones activas del estudiante al cerrar sesión o desactivar alertas
  void _limpiarSuscripcionesCursosEstudiante() {
    _subInscripciones?.cancel();
    _subInscripciones = null;
    for (final sub in _subsSesiones.values) {
      sub.cancel();
    }
    _subsSesiones.clear();
  }

  void detenerEscuchaEstudiante() {
    _subUsuarioEstudiante?.cancel();
    _subUsuarioEstudiante = null;
    _limpiarSuscripcionesCursosEstudiante();
    _sesionesNotificadas.clear();
  }

  // Escucha en tiempo real para recordar al docente el inicio de sus clases programadas

  // Activa la vigilancia de horarios si el docente tiene habilitadas las alertas de clase
  void iniciarEscuchaDocente() {
    if (kIsWeb) return;
    detenerEscuchaDocente();

    final User? usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    _subUsuarioDocente = FirebaseFirestore.instance
        .collection('usuarios')
        .doc(usuario.uid)
        .snapshots()
        .listen((docSnap) {
          final Map<String, dynamic> data =
              (docSnap.exists && docSnap.data() != null)
              ? (docSnap.data() as Map<String, dynamic>)
              : {};

          _docenteAlertasClase = data['alertasClase'] is bool
              ? data['alertasClase'] as bool
              : true;

          if (!_docenteAlertasClase) {
            _limpiarRecursosDocente();
            return;
          }

          _asegurarEscuchaCursosDocente(usuario.uid);
          _iniciarTemporizadorHorarioDocente();
        }, onError: (e) => debugPrint('Error escucha usuario docente: $e'));
  }

  // Mantiene en memoria los cursos asignados al docente actual
  void _asegurarEscuchaCursosDocente(String docenteUid) {
    if (_subCursosDocente != null) return;

    _subCursosDocente = FirebaseFirestore.instance
        .collection('cursos')
        .where('docenteUid', isEqualTo: docenteUid)
        .snapshots()
        .listen((cursosSnap) {
          _cursosDocenteCache.clear();
          for (final doc in cursosSnap.docs) {
            _cursosDocenteCache[doc.id] = doc.data();
          }
        }, onError: (e) => debugPrint('Error escucha cursos docente: $e'));
  }

  // Revisa cada minuto si alguna clase del docente ya comenzó sin abrir registro
  void _iniciarTemporizadorHorarioDocente() {
    if (_timerHorarioDocente != null && _timerHorarioDocente!.isActive) return;

    Future.delayed(const Duration(seconds: 4), () {
      if (_docenteAlertasClase) {
        _verificarClasesSinIniciarDocente();
      }
    });

    _timerHorarioDocente = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _verificarClasesSinIniciarDocente(),
    );
  }

  // Comprueba si toca clase hoy y envía un recordatorio si aún no se ha abierto sesión
  Future<void> _verificarClasesSinIniciarDocente() async {
    if (!_docenteAlertasClase || _cursosDocenteCache.isEmpty) return;

    final DateTime ahora = DateTime.now();
    final String fechaHoyStr =
        '${ahora.year}-${ahora.month.toString().padLeft(2, '0')}-${ahora.day.toString().padLeft(2, '0')}';

    final Map<String, Map<String, dynamic>> copiaCursos = Map.of(
      _cursosDocenteCache,
    );

    for (final entry in copiaCursos.entries) {
      final String cursoId = entry.key;
      final Map<String, dynamic> cursoData = entry.value;

      final DateTime? horaInicioHoy = _obtenerHoraInicioHoy(cursoData, ahora);
      if (horaInicioHoy == null) continue;

      final int minutosTranscurridos = ahora
          .difference(horaInicioHoy)
          .inMinutes;
      if (minutosTranscurridos < 0 || minutosTranscurridos > 60) continue;

      final String claveAviso = '${cursoId}_$fechaHoyStr';
      if (_recordatoriosClaseEnviados.contains(claveAviso)) continue;

      try {
        final QuerySnapshot sesionesSnap = await FirebaseFirestore.instance
            .collection('cursos')
            .doc(cursoId)
            .collection('sesiones')
            .get();

        bool yaGestionoHoy = false;
        for (final sesionDoc in sesionesSnap.docs) {
          final Map<String, dynamic> sData =
              sesionDoc.data() as Map<String, dynamic>;
          final String estado = (sData['estado'] ?? '')
              .toString()
              .toLowerCase();

          if (estado == 'activa' ||
              estado == 'abierta' ||
              estado == 'pausado' ||
              sesionDoc.id.startsWith(fechaHoyStr)) {
            yaGestionoHoy = true;
            break;
          }

          DateTime? fechaSesion;
          if (sData['horaInicioRegistro'] is Timestamp) {
            fechaSesion = (sData['horaInicioRegistro'] as Timestamp).toDate();
          } else if (sData['fecha'] is Timestamp) {
            fechaSesion = (sData['fecha'] as Timestamp).toDate();
          }

          if (fechaSesion != null &&
              fechaSesion.year == ahora.year &&
              fechaSesion.month == ahora.month &&
              fechaSesion.day == ahora.day) {
            yaGestionoHoy = true;
            break;
          }
        }

        _recordatoriosClaseEnviados.add(claveAviso);

        if (!yaGestionoHoy) {
          final String nombreAsignatura =
              (cursoData['nombreAsignatura'] ?? 'Tu clase').toString();
          final String salon = (cursoData['salon'] ?? '').toString().trim();
          final String detalleSalon = salon.isNotEmpty ? ' en $salon' : '';

          await mostrarNotificacion(
            titulo: 'Hora de clase: $nombreAsignatura',
            cuerpo:
                'Ya inició el horario$detalleSalon y aún no has presionado "Gestionar asistencia en vivo".',
            data: {'tipo': 'recordatorio_clase_docente', 'cursoId': cursoId},
          );
        }
      } catch (e) {
        debugPrint('Error verificando horario de clase docente: $e');
      }
    }
  }

  // Libera el temporizador y las consultas activas del docente
  void _limpiarRecursosDocente() {
    _subCursosDocente?.cancel();
    _subCursosDocente = null;
    _timerHorarioDocente?.cancel();
    _timerHorarioDocente = null;
    _cursosDocenteCache.clear();
  }

  void detenerEscuchaDocente() {
    _subUsuarioDocente?.cancel();
    _subUsuarioDocente = null;
    _limpiarRecursosDocente();
    _recordatoriosClaseEnviados.clear();
  }

  // Utilidades para interpretar horarios, sincronizar tokens FCM y mostrar alertas

  // Busca si el curso tiene clase programada hoy y devuelve su hora de inicio
  DateTime? _obtenerHoraInicioHoy(
    Map<String, dynamic> cursoData,
    DateTime ahora,
  ) {
    final int diaHoy = ahora.weekday;

    if (cursoData['horarios'] is List) {
      for (final item in (cursoData['horarios'] as List)) {
        if (item is Map) {
          final dynamic rawDia = item['dia'] ?? item['diaSemana'] ?? '';
          if (_diaCoincideConHoy(rawDia, diaHoy)) {
            final String rawHora =
                (item['horaInicio'] ?? item['inicio'] ?? item['hora'] ?? '')
                    .toString();
            final DateTime? parsed = _parsearHoraEnFecha(rawHora, ahora);
            if (parsed != null) return parsed;
          }
        } else if (item is String && _diaCoincideConHoy(item, diaHoy)) {
          final DateTime? parsed = _parsearHoraEnFecha(item, ahora);
          if (parsed != null) return parsed;
        }
      }
    }

    if (cursoData['diasSemana'] is List) {
      final List dias = cursoData['diasSemana'] as List;
      final bool tocaHoy = dias.any((d) => _diaCoincideConHoy(d, diaHoy));
      if (tocaHoy) {
        final String rawHora =
            (cursoData['horaInicio'] ??
                    cursoData['horaClase'] ??
                    cursoData['horario'] ??
                    '')
                .toString();
        return _parsearHoraEnFecha(rawHora, ahora);
      }
    }

    return null;
  }

  // Convierte textos de días y horas en formato de 12 o 24 horas a objetos DateTime
  bool _diaCoincideConHoy(dynamic rawDia, int diaHoy) {
    if (rawDia is int) return rawDia == diaHoy;

    final String texto = rawDia
        .toString()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .trim();

    if (texto.isEmpty) return false;

    const Map<int, List<String>> mapaDias = {
      1: ['lunes', 'lun'],
      2: ['martes', 'mar'],
      3: ['miercoles', 'mie'],
      4: ['jueves', 'jue'],
      5: ['viernes', 'vie'],
      6: ['sabado', 'sab'],
      7: ['domingo', 'dom'],
    };

    final List<String> alias = mapaDias[diaHoy] ?? [];
    return alias.any((a) => texto.contains(a)) || texto == '$diaHoy';
  }

  DateTime? _parsearHoraEnFecha(String rawHora, DateTime fechaBase) {
    final RegExp regex = RegExp(
      r'(\d{1,2}):(\d{2})\s*(am|pm)?',
      caseSensitive: false,
    );
    final Match? match = regex.firstMatch(rawHora);
    if (match == null) return null;

    int hora = int.tryParse(match.group(1)!) ?? -1;
    final int minuto = int.tryParse(match.group(2)!) ?? -1;
    final String meridiano = (match.group(3) ?? '').toLowerCase();

    if (hora < 0 || hora > 23 || minuto < 0 || minuto > 59) return null;

    if (meridiano == 'pm' && hora < 12) {
      hora += 12;
    } else if (meridiano == 'am' && hora == 12) {
      hora = 0;
    }

    return DateTime(
      fechaBase.year,
      fechaBase.month,
      fechaBase.day,
      hora,
      minuto,
    );
  }

  // Obtiene el token FCM del dispositivo y lo guarda en el perfil del usuario en Firestore
  Future<void> _sincronizarTokenUsuarioActual() async {
    if (kIsWeb) return;
    final User? usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    try {
      final String? token = await _messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _guardarTokenEnFirestore(token);
      }
    } catch (e) {
      debugPrint('Error obteniendo FCM token: $e');
    }
  }

  Future<void> _guardarTokenEnFirestore(String token) async {
    if (kIsWeb) return;
    final User? usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(usuario.uid)
          .set({
            'fcmToken': token,
            'fcmTokens': FieldValue.arrayUnion([token]),
            'actualizadoTokenEn': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Error guardando FCM token en Firestore: $e');
    }
  }

  // Muestra la notificación local en el dispositivo y codifica sus datos de navegación
  Future<void> mostrarNotificacion({
    required String titulo,
    required String cuerpo,
    Map<String, dynamic> data = const {},
  }) async {
    if (kIsWeb) return;

    final String payloadSerializado = data.entries
        .map((e) => '${e.key}=${e.value}')
        .join('|');

    await _localNotifications.show(
      DateTime.now().millisecondsSinceEpoch.remainder(100000),
      titulo,
      cuerpo,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _canalClases.id,
          _canalClases.name,
          channelDescription: _canalClases.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: payloadSerializado,
    );
  }

  Map<String, dynamic> _parsearPayload(String raw) {
    final Map<String, dynamic> map = {};
    for (final par in raw.split('|')) {
      final int sep = par.indexOf('=');
      if (sep > 0) {
        map[par.substring(0, sep)] = par.substring(sep + 1);
      }
    }
    return map;
  }
}
