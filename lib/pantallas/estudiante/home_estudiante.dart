// Pantalla principal del estudiante: muestra su tarjeta de perfil, detecta si tiene
// alguna clase en curso o con registro abierto para marcar asistencia y lista todos
// sus cursos inscritos junto con el progreso de horas y riesgo por inasistencias.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'detalle_curso_estudiante.dart';
import 'escaner_qr_estudiante.dart';

class HomeEstudiante extends StatefulWidget {
  const HomeEstudiante({super.key});

  @override
  State<HomeEstudiante> createState() => _EstadoHomeEstudiante();
}

class _EstadoHomeEstudiante extends State<HomeEstudiante> {
  static const Color _colorEstudiante = Color(0xFFB02A37);
  static const Color _colorFondo = Color(0xFFF8F9FA);

  // Datos básicos del estudiante autenticado y temporizador para actualizar tiempos en pantalla
  final User? _usuarioActual = FirebaseAuth.instance.currentUser;

  String _nombreEstudiante = 'Cargando...';
  String _documentoEstudiante = '';
  String _programaEstudiante = 'Ingeniería de Sistemas';
  bool _cargando = true;
  Timer? _relojTimer;

  // Carga los datos del perfil al abrir la vista y programa un refresco cada 15 segundos
  @override
  void initState() {
    super.initState();
    _obtenerDatosEstudiante();
    _relojTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _relojTimer?.cancel();
    super.dispose();
  }

  // Extrae las dos primeras iniciales del nombre para mostrarlas en el avatar circular
  String _obtenerIniciales(String nombre) {
    final List<String> partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty || nombre == 'Cargando...') return 'ES';
    if (partes.length == 1) {
      return partes[0]
          .substring(0, partes[0].length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${partes[0][0]}${partes[1][0]}'.toUpperCase();
  }

  // Da formato legible al nombre del programa académico dejando en minúscula los conectores
  String _formatearPrograma(String raw) {
    if (raw.isEmpty) return 'Ingeniería de Sistemas';
    final List<String> conectores = [
      'de',
      'del',
      'la',
      'las',
      'los',
      'y',
      'en',
    ];
    return raw
        .toLowerCase()
        .split(' ')
        .where((p) => p.isNotEmpty)
        .toList()
        .asMap()
        .entries
        .map((entry) {
          final palabra = entry.value;
          if (entry.key > 0 && conectores.contains(palabra)) return palabra;
          return '${palabra[0].toUpperCase()}${palabra.substring(1)}';
        })
        .join(' ');
  }

  // Consulta en Firestore el nombre, documento de identidad y carrera del estudiante
  Future<void> _obtenerDatosEstudiante() async {
    if (_usuarioActual != null) {
      try {
        final DocumentSnapshot doc = await FirebaseFirestore.instance
            .collection('usuarios')
            .doc(_usuarioActual.uid)
            .get();

        if (doc.exists && mounted) {
          final Map<String, dynamic>? datos =
              doc.data() as Map<String, dynamic>?;
          final String programaRaw = (datos?['programa'] ?? '')
              .toString()
              .trim();
          setState(() {
            _nombreEstudiante = (datos?['nombre'] ?? 'Estudiante')
                .toString()
                .trim();
            _documentoEstudiante = (datos?['documento'] ?? '')
                .toString()
                .trim();
            if (programaRaw.isNotEmpty) {
              _programaEstudiante = _formatearPrograma(programaRaw);
            }

            _cargando = false;
          });
        } else if (mounted) {
          setState(() => _cargando = false);
        }
      } catch (e) {
        debugPrint('Error al obtener datos del estudiante: $e');
        if (mounted) setState(() => _cargando = false);
      }
    } else {
      setState(() => _cargando = false);
    }
  }

  // Calcula cuántas horas dura cada clase según el rango horario configurado en el curso
  int _calcularHorasPorSesion(Map<String, dynamic> datosCurso) {
    final String horarioRaw = (datosCurso['horario'] ?? '').toString();
    final String rangoLimpio = horarioRaw.split('(').first.trim();
    final List<String> partes = rangoLimpio.split('-');
    if (partes.length == 2) {
      final int? inicioMin = _parsearMinutosDelDia(partes[0]);
      final int? finMin = _parsearMinutosDelDia(partes[1]);
      if (inicioMin != null && finMin != null && finMin > inicioMin) {
        final int horas = ((finMin - inicioMin) / 60).round();
        if (horas > 0) return horas;
      }
    }
    return 2;
  }

  // Suma las horas asistidas, dictadas y pendientes revisando asistencias y excusas aprobadas
  Future<_ResumenProgresoCurso> _calcularProgresoCurso({
    required DocumentReference refCurso,
    required List<QueryDocumentSnapshot> sesionesDocs,
    required int intensidadHoras,
  }) async {
    if (_documentoEstudiante.isEmpty || sesionesDocs.isEmpty) {
      return _ResumenProgresoCurso(
        horasAsistidas: 0,
        horasDictadas: 0,
        horasRestantes: intensidadHoras,
      );
    }

    int sesionesDictadas = 0;
    int sesionesAsistidas = 0;

    final List<Future<void>> tareas = sesionesDocs.map((sesionDoc) async {
      final Map<String, dynamic> dataSesion =
          sesionDoc.data() as Map<String, dynamic>;
      final String estadoSesion = (dataSesion['estado'] ?? '')
          .toString()
          .toLowerCase();
      final bool esActiva =
          estadoSesion == 'activa' ||
          estadoSesion == 'abierta' ||
          estadoSesion == 'pausado';

      final DocumentSnapshot asistSnap = await sesionDoc.reference
          .collection('asistencias')
          .doc(_documentoEstudiante)
          .get();

      String estadoEstudiante = '';
      if (asistSnap.exists) {
        final Map<String, dynamic> aData =
            asistSnap.data() as Map<String, dynamic>;
        estadoEstudiante = (aData['estado'] ?? 'presente')
            .toString()
            .toLowerCase();
      } else if (dataSesion['registrosAsistencia'] is Map) {
        final Map<dynamic, dynamic> manualMap =
            dataSesion['registrosAsistencia'] as Map<dynamic, dynamic>;
        if (manualMap.containsKey(_documentoEstudiante)) {
          final dynamic val = manualMap[_documentoEstudiante];
          if (val is Map) {
            estadoEstudiante = (val['estado'] ?? '').toString().toLowerCase();
          } else if (val is String) {
            estadoEstudiante = val.toLowerCase();
          }
        }
      }

      if (estadoEstudiante.isEmpty || estadoEstudiante == 'ausente') {
        final DocumentSnapshot justSnap = await sesionDoc.reference
            .collection('justificaciones')
            .doc(_documentoEstudiante)
            .get();
        if (justSnap.exists) {
          final Map<String, dynamic> jData =
              justSnap.data() as Map<String, dynamic>;
          if ((jData['estado'] ?? '').toString().toLowerCase() == 'aprobada') {
            estadoEstudiante = 'justificada';
          }
        }
      }

      final bool asistio =
          estadoEstudiante == 'presente' ||
          estadoEstudiante == 'retardo' ||
          estadoEstudiante == 'tardanza' ||
          estadoEstudiante == 'justificada' ||
          estadoEstudiante == 'asistio';

      if (!esActiva || asistio) {
        sesionesDictadas++;
      }
      if (asistio) {
        sesionesAsistidas++;
      }
    }).toList();

    await Future.wait(tareas);

    final DocumentSnapshot cursoSnap = await refCurso.get();
    final Map<String, dynamic> datosCurso = cursoSnap.exists
        ? (cursoSnap.data() as Map<String, dynamic>)
        : {};
    final int horasPorSesion = _calcularHorasPorSesion(datosCurso);

    final int horasDictadas = (sesionesDictadas * horasPorSesion).clamp(
      0,
      intensidadHoras,
    );
    final int horasAsistidas = (sesionesAsistidas * horasPorSesion).clamp(
      0,
      intensidadHoras,
    );
    final int horasRestantes = (intensidadHoras - horasDictadas).clamp(
      0,
      intensidadHoras,
    );

    return _ResumenProgresoCurso(
      horasAsistidas: horasAsistidas,
      horasDictadas: horasDictadas,
      horasRestantes: horasRestantes,
    );
  }

  // Arma la estructura principal con la barra superior, tarjeta de perfil y listado de cursos
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: _construirAppBar(),
      body: SafeArea(
        child: _cargando
            ? const Center(
                child: CircularProgressIndicator(color: _colorEstudiante),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _construirTarjetaPerfil(),
                    const SizedBox(height: 16),
                    _construirContenidoCursosYSesiones(),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
      ),
    );
  }

  PreferredSizeWidget _construirAppBar() {
    final String iniciales = _obtenerIniciales(_nombreEstudiante);

    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      titleSpacing: 16,
      title: const Row(
        children: [
          Icon(Icons.hourglass_top_rounded, color: _colorEstudiante, size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Presente',
                  style: TextStyle(
                    color: Colors.black87,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    height: 1.1,
                  ),
                ),
                Text(
                  'Universidad de la Amazonia',
                  style: TextStyle(
                    color: Colors.black54,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                    height: 1.1,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16, left: 4),
          child: CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFFDECEE),
            child: Text(
              iniciales,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _colorEstudiante,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // Tarjeta superior que presenta el nombre del estudiante, su programa y estado conectado
  Widget _construirTarjetaPerfil() {
    final String iniciales = _obtenerIniciales(_nombreEstudiante);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: const Color(0xFFFDECEE),
                child: Text(
                  iniciales,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: _colorEstudiante,
                  ),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: const Color(0xFF198754),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _nombreEstudiante,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  _programaEstudiante,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: Color(0xFFFDECEE),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.badge_outlined,
              color: _colorEstudiante,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  // Busca en tiempo real las materias donde está inscrito el documento del estudiante
  Widget _construirContenidoCursosYSesiones() {
    if (_documentoEstudiante.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _construirCabeceraCursos(),
          const SizedBox(height: 16),
          _construirEstadoVacioCursos(
            mensaje: 'No encontramos tu número de documento en tu perfil para vincular tus materias.',
          ),
        ],
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collectionGroup('estudiantes')
          .where('documento', isEqualTo: _documentoEstudiante)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: CircularProgressIndicator(color: _colorEstudiante),
            ),
          );
        }

        if (snapshot.hasError) {
          debugPrint('Error en StreamBuilder de cursos: ${snapshot.error}');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _construirCabeceraCursos(),
              const SizedBox(height: 16),
              _construirEstadoVacioCursos(
                mensaje: 'No se pudieron cargar los cursos en este momento.',
              ),
            ],
          );
        }

        final inscripciones = snapshot.data?.docs ?? [];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (inscripciones.isNotEmpty)
              _construirDetectorClasesEnCurso(inscripciones),
            const SizedBox(height: 8),
            _construirCabeceraCursos(),
            const SizedBox(height: 16),
            if (inscripciones.isEmpty)
              _construirEstadoVacioCursos(
                mensaje: 'Aún no estás inscrito en ningún curso activo. Cuando un docente te agregue, aparecerá aquí.',
              )
            else
              _construirListaCursos(inscripciones),
          ],
        );
      },
    );
  }

  // Utilidades para comparar días y horas y saber si una materia está en horario actual
  String _normalizarTexto(String texto) {
    return texto
        .toLowerCase()
        .trim()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');
  }

  String _nombreDiaHoyNormalizado(DateTime ahora) {
    const Map<int, String> dias = {
      DateTime.monday: 'lunes',
      DateTime.tuesday: 'martes',
      DateTime.wednesday: 'miercoles',
      DateTime.thursday: 'jueves',
      DateTime.friday: 'viernes',
      DateTime.saturday: 'sabado',
      DateTime.sunday: 'domingo',
    };
    return dias[ahora.weekday] ?? '';
  }

  int? _parsearMinutosDelDia(String horaTexto) {
    final String limpio = horaTexto.trim().toUpperCase();
    final RegExp regex = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)?$');
    final Match? match = regex.firstMatch(limpio);
    if (match == null) return null;

    int hora = int.parse(match.group(1)!);
    final int minuto = int.parse(match.group(2)!);
    final String? periodo = match.group(3);

    if (periodo == 'PM' && hora != 12) {
      hora += 12;
    } else if (periodo == 'AM' && hora == 12) {
      hora = 0;
    }

    return (hora * 60) + minuto;
  }

  bool _estaEnHorarioDeClase(Map<String, dynamic> datosCurso) {
    final DateTime ahora = DateTime.now();

    final dynamic rawDias = datosCurso['diasSemana'];
    if (rawDias is! List || rawDias.isEmpty) return false;

    final String hoyNormalizado = _nombreDiaHoyNormalizado(ahora);
    final bool coincideDia = rawDias.any(
      (dia) => _normalizarTexto(dia.toString()) == hoyNormalizado,
    );
    if (!coincideDia) return false;

    final String horarioRaw = (datosCurso['horario'] ?? '').toString();
    final String rangoLimpio = horarioRaw.split('(').first.trim();
    final List<String> partes = rangoLimpio.split('-');
    if (partes.length != 2) return false;

    final int? inicioMin = _parsearMinutosDelDia(partes[0]);
    final int? finMin = _parsearMinutosDelDia(partes[1]);
    if (inicioMin == null || finMin == null) return false;

    final int ahoraMin = (ahora.hour * 60) + ahora.minute;
    return ahoraMin >= inicioMin && ahoraMin < finMin;
  }

  // Revisa cada curso inscrito para mostrar una alerta destacada si hay clase en curso o sesión abierta
  Widget _construirDetectorClasesEnCurso(
    List<QueryDocumentSnapshot> inscripciones,
  ) {
    return Column(
      children: inscripciones.map((inscripcion) {
        final DocumentReference? refCurso = inscripcion.reference.parent.parent;
        if (refCurso == null) return const SizedBox.shrink();

        return StreamBuilder<DocumentSnapshot>(
          stream: refCurso.snapshots(),
          builder: (context, cursoSnap) {
            if (!cursoSnap.hasData || !cursoSnap.data!.exists) {
              return const SizedBox.shrink();
            }

            final Map<String, dynamic> datosCurso =
                cursoSnap.data!.data() as Map<String, dynamic>;

            return StreamBuilder<QuerySnapshot>(
              stream: refCurso
                  .collection('sesiones')
                  .where('estado', whereIn: ['activa', 'abierta', 'pausado'])
                  .limit(1)
                  .snapshots(),
              builder: (context, sesionSnap) {
                final bool enHorario = _estaEnHorarioDeClase(datosCurso);
                final bool sesionExiste =
                    sesionSnap.hasData && sesionSnap.data!.docs.isNotEmpty;

                if (!enHorario && !sesionExiste) {
                  return const SizedBox.shrink();
                }

                final DocumentSnapshot? docSesion = sesionExiste
                    ? sesionSnap.data!.docs.first
                    : null;
                final Map<String, dynamic>? datosSesion =
                    docSesion?.data() as Map<String, dynamic>?;
                final String estadoSesion = (datosSesion?['estado'] ?? '')
                    .toString()
                    .trim()
                    .toLowerCase();
                final bool sesionPausada = estadoSesion == 'pausado';
                final bool registroAbierto = sesionExiste && !sesionPausada;

                if (sesionExiste &&
                    docSesion != null &&
                    _documentoEstudiante.isNotEmpty) {
                  return StreamBuilder<DocumentSnapshot>(
                    stream: refCurso
                        .collection('sesiones')
                        .doc(docSesion.id)
                        .collection('asistencias')
                        .doc(_documentoEstudiante)
                        .snapshots(),
                    builder: (context, asistSnap) {
                      final bool yaRegistrado =
                          asistSnap.hasData && asistSnap.data!.exists;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _construirTarjetaClaseEnCurso(
                          cursoId: refCurso.id,
                          sesionId: docSesion.id,
                          datosCurso: datosCurso,
                          datosSesion: datosSesion,
                          registroAbierto: registroAbierto,
                          sesionPausada: sesionPausada,
                          yaRegistrado: yaRegistrado,
                        ),
                      );
                    },
                  );
                }

                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _construirTarjetaClaseEnCurso(
                    cursoId: refCurso.id,
                    sesionId: docSesion?.id,
                    datosCurso: datosCurso,
                    datosSesion: datosSesion,
                    registroAbierto: registroAbierto,
                    sesionPausada: sesionPausada,
                    yaRegistrado: false,
                  ),
                );
              },
            );
          },
        );
      }).toList(),
    );
  }

  // Calcula los minutos restantes antes de que la asistencia cuente como retardo
  String _calcularTextoTolerancia(Map<String, dynamic> datosSesion) {
    final dynamic rawInicio = datosSesion['horaInicioRegistro'];
    final int toleranciaMin = (datosSesion['tolerancia'] is num)
        ? (datosSesion['tolerancia'] as num).toInt()
        : 15;

    if (rawInicio is Timestamp) {
      final DateTime inicio = rawInicio.toDate();
      final DateTime limite = inicio.add(Duration(minutes: toleranciaMin));
      final int restantes = limite.difference(DateTime.now()).inMinutes;

      if (restantes > 0) {
        return 'Quedan $restantes min de tolerancia';
      } else {
        return 'Tiempo de tolerancia vencido';
      }
    }
    return 'Tolerancia: $toleranciaMin min';
  }

  // Tarjeta destacada de clase en vivo con estado del registro y acceso directo al escáner QR
  Widget _construirTarjetaClaseEnCurso({
    required String cursoId,
    required String? sesionId,
    required Map<String, dynamic> datosCurso,
    required Map<String, dynamic>? datosSesion,
    required bool registroAbierto,
    required bool sesionPausada,
    required bool yaRegistrado,
  }) {
    final String nombreAsignatura =
        datosCurso['nombreAsignatura'] ?? 'Asignatura en curso';
    final String salon = datosCurso['salon'] ?? 'Salón por definir';
    final String horarioCompleto =
        datosCurso['horario'] ?? 'En horario de clase';
    final String horarioLimpio = horarioCompleto.split('(').first.trim();
    final String docenteUid = datosCurso['docenteUid'] ?? '';
    final String textoTolerancia = yaRegistrado
        ? 'Asistencia confirmada'
        : (sesionPausada
              ? 'El docente pausó temporalmente el código'
              : ((registroAbierto && datosSesion != null)
                    ? _calcularTextoTolerancia(datosSesion)
                    : 'Esperando al docente'));

    final bool puedeMarcar =
        registroAbierto &&
        !sesionPausada &&
        !yaRegistrado &&
        sesionId != null &&
        datosSesion != null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            height: 6,
            decoration: BoxDecoration(
              color: yaRegistrado
                  ? const Color(0xFF198754)
                  : (sesionPausada
                        ? const Color(0xFFD97706)
                        : _colorEstudiante),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDECEE),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 8,
                              color: _colorEstudiante,
                            ),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Clase en curso ahora',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _colorEstudiante,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.access_time,
                            size: 14,
                            color: _colorEstudiante,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              horarioLimpio,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: _colorEstudiante,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'ASIGNATURA EN CURSO',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: _colorEstudiante,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        nombreAsignatura,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDECEE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.hub_outlined,
                        color: _colorEstudiante,
                        size: 24,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FutureBuilder<DocumentSnapshot>(
                  future: docenteUid.isNotEmpty
                      ? FirebaseFirestore.instance
                            .collection('usuarios')
                            .doc(docenteUid)
                            .get()
                      : null,
                  builder: (context, docSnap) {
                    String nombreDocente = 'Docente asignado';
                    if (docSnap.hasData &&
                        docSnap.data != null &&
                        docSnap.data!.exists) {
                      final data =
                          docSnap.data!.data() as Map<String, dynamic>?;
                      if (data?['nombre'] != null) {
                        nombreDocente = 'Prof. ${data!['nombre']}';
                      }
                    }
                    return Row(
                      children: [
                        const Icon(
                          Icons.person_outline,
                          size: 14,
                          color: Colors.black54,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            nombreDocente,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.black87,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.business_outlined,
                      size: 14,
                      color: Colors.black54,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        salon,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: yaRegistrado
                        ? const Color(0xFFD1E7DD)
                        : (sesionPausada
                              ? const Color(0xFFFEF3C7)
                              : (registroAbierto
                                    ? const Color(0xFFE8EAF6)
                                    : const Color(0xFFF3F4F6))),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        yaRegistrado
                            ? Icons.check_circle_outline
                            : (sesionPausada
                                  ? Icons.pause_circle_outline
                                  : (registroAbierto
                                        ? Icons.alarm
                                        : Icons.schedule)),
                        size: 18,
                        color: yaRegistrado
                            ? const Color(0xFF0F5132)
                            : (sesionPausada
                                  ? const Color(0xFFB45309)
                                  : (registroAbierto
                                        ? _colorEstudiante
                                        : Colors.black54)),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        yaRegistrado
                            ? 'Marcado'
                            : (sesionPausada
                                  ? 'Registro pausado'
                                  : (registroAbierto
                                        ? 'Registro abierto'
                                        : 'Clase iniciada')),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          textoTolerancia,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: yaRegistrado
                                ? const Color(0xFF0F5132)
                                : (sesionPausada
                                      ? const Color(0xFFB45309)
                                      : (registroAbierto
                                            ? _colorEstudiante
                                            : Colors.black54)),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    onPressed: puedeMarcar
                        ? () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => EscanerQrEstudiante(
                                  cursoId: cursoId,
                                  sesionId: sesionId,
                                  datosCurso: datosCurso,
                                  datosSesion: datosSesion,
                                ),
                              ),
                            );
                          }
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _colorEstudiante,
                      disabledBackgroundColor: yaRegistrado
                          ? const Color(0xFF198754)
                          : const Color(0xFFE5E7EB),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          yaRegistrado
                              ? Icons.check_circle_rounded
                              : (sesionPausada
                                    ? Icons.pause_circle_filled_rounded
                                    : (registroAbierto
                                          ? Icons.near_me_outlined
                                          : Icons.lock_clock_outlined)),
                          color: (yaRegistrado || registroAbierto)
                              ? Colors.white
                              : Colors.black45,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          yaRegistrado
                              ? 'Asistencia ya registrada'
                              : (sesionPausada
                                    ? 'Registro pausado por el docente'
                                    : (registroAbierto
                                          ? 'Marcar Asistencia Ahora'
                                          : 'Registro aún no habilitado')),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: (yaRegistrado || registroAbierto)
                                ? Colors.white
                                : Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Construye la lista vertical de cursos inscritos permitiendo abrir el detalle de cada uno
  Widget _construirListaCursos(List<QueryDocumentSnapshot> inscripciones) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: inscripciones.length,
      separatorBuilder: (_, _) => const SizedBox(height: 16),
      itemBuilder: (context, index) {
        final DocumentReference? refCurso =
            inscripciones[index].reference.parent.parent;
        if (refCurso == null) return const SizedBox.shrink();

        return StreamBuilder<DocumentSnapshot>(
          stream: refCurso.snapshots(),
          builder: (context, cursoSnap) {
            if (!cursoSnap.hasData || !cursoSnap.data!.exists) {
              return const SizedBox.shrink();
            }

            final Map<String, dynamic> datosCurso =
                cursoSnap.data!.data() as Map<String, dynamic>;

            final String nombreAsignatura =
                datosCurso['nombreAsignatura'] ?? 'Asignatura sin nombre';
            final String salon = datosCurso['salon'] ?? 'Salón por definir';
            final String grupo = datosCurso['grupo'] ?? '';
            final int intensidadHoras = (datosCurso['intensidadHoras'] is num)
                ? (datosCurso['intensidadHoras'] as num).toInt()
                : 36;

            return StreamBuilder<QuerySnapshot>(
              stream: refCurso.collection('sesiones').snapshots(),
              builder: (context, sesionesSnap) {
                final List<QueryDocumentSnapshot> sesionesDocs =
                    sesionesSnap.data?.docs ?? [];

                return FutureBuilder<_ResumenProgresoCurso>(
                  future: _calcularProgresoCurso(
                    refCurso: refCurso,
                    sesionesDocs: sesionesDocs,
                    intensidadHoras: intensidadHoras,
                  ),
                  builder: (context, progresoSnap) {
                    final _ResumenProgresoCurso progreso =
                        progresoSnap.data ??
                        _ResumenProgresoCurso(
                          horasAsistidas: 0,
                          horasDictadas: 0,
                          horasRestantes: intensidadHoras,
                        );

                    return GestureDetector(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => DetalleCursoEstudiante(
                              cursoId: refCurso.id,
                              datosCurso: datosCurso,
                            ),
                          ),
                        );
                      },
                      child: _construirTarjetaCursoDinamica(
                        nombreAsignatura: nombreAsignatura,
                        salon: salon,
                        grupo: grupo,
                        intensidadHoras: intensidadHoras,
                        progreso: progreso,
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  // Mensaje informativo cuando el estudiante todavía no aparece inscrito en cursos
  Widget _construirEstadoVacioCursos({required String mensaje}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFFDECEE),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.menu_book_outlined,
              color: _colorEstudiante,
              size: 32,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Sin cursos registrados',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            mensaje,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.black54,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  // Tarjeta individual de cada curso con barra de progreso y alerta si baja del 80% mínimo
  Widget _construirTarjetaCursoDinamica({
    required String nombreAsignatura,
    required String salon,
    required String grupo,
    required int intensidadHoras,
    required _ResumenProgresoCurso progreso,
  }) {
    final int metaMinima = (intensidadHoras * 0.8).ceil();
    final double porcentajeBarra = intensidadHoras > 0
        ? (progreso.horasAsistidas / intensidadHoras).clamp(0.0, 1.0)
        : 0.0;

    final bool enRiesgoIrreversible =
        (progreso.horasAsistidas + progreso.horasRestantes) < metaMinima;
    final bool bajoPorcentaje =
        progreso.horasDictadas > 0 &&
        (progreso.horasAsistidas / progreso.horasDictadas) < 0.8;

    String textoBadge = 'Al día / Cumple';
    Color colorBadgeFondo = const Color(0xFFD1E7DD);
    Color colorBadgeTexto = const Color(0xFF0F5132);
    Color colorBarra = const Color(0xFF198754);

    if (enRiesgoIrreversible) {
      textoBadge = 'Riesgo por fallas';
      colorBadgeFondo = const Color(0xFFFDECEE);
      colorBadgeTexto = _colorEstudiante;
      colorBarra = _colorEstudiante;
    } else if (bajoPorcentaje) {
      textoBadge = 'En riesgo (<80%)';
      colorBadgeFondo = const Color(0xFFFEF3C7);
      colorBadgeTexto = const Color(0xFFB45309);
      colorBarra = const Color(0xFFD97706);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDECEE),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.account_tree_outlined,
                  color: _colorEstudiante,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombreAsignatura,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      grupo.isNotEmpty ? '$salon • $grupo' : salon,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colorBadgeFondo,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 8, color: colorBadgeTexto),
                    const SizedBox(width: 6),
                    Text(
                      textoBadge,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: colorBadgeTexto,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Intensidad semestral',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${progreso.horasAsistidas} / $intensidadHoras hrs',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: porcentajeBarra,
            backgroundColor: const Color(0xFFE5E7EB),
            valueColor: AlwaysStoppedAnimation<Color>(colorBarra),
            minHeight: 6,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  'Meta mínima: $metaMinima hrs (80% de $intensidadHoras hrs)',
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Restan ${progreso.horasRestantes} hrs por dictar',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _construirCabeceraCursos() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sus Cursos Activos',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Aquí puede ver el progreso de sus cursos y registrar asistencia',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: const BoxDecoration(
            color: Color(0xFFE8EAF6),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.school_outlined,
            size: 18,
            color: Color(0xFF3949AB),
          ),
        ),
      ],
    );
  }
}

// Modelo interno para resumir las horas asistidas, dictadas y restantes de cada materia
class _ResumenProgresoCurso {
  final int horasAsistidas;
  final int horasDictadas;
  final int horasRestantes;

  const _ResumenProgresoCurso({
    required this.horasAsistidas,
    required this.horasDictadas,
    required this.horasRestantes,
  });
}
