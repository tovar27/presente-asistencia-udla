// Pantalla de detalle del curso para el estudiante: muestra la información general
// de la materia, el docente asignado, un aviso si hay clase en vivo, el avance de
// horas frente al mínimo reglamentario del 80% y el acceso al historial de sesiones.
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'historial_estudiante.dart';

class DetalleCursoEstudiante extends StatefulWidget {
  final String cursoId;
  final Map<String, dynamic> datosCurso;

  const DetalleCursoEstudiante({
    super.key,
    required this.cursoId,
    required this.datosCurso,
  });

  @override
  State<DetalleCursoEstudiante> createState() => _DetalleCursoEstudianteState();
}

class _DetalleCursoEstudianteState extends State<DetalleCursoEstudiante> {
  static const Color _colorEstudiante = Color(0xFFB02A37);
  static const Color _colorFondo = Color(0xFFF8F9FA);
  static const Color _colorVerdeOscuro = Color(0xFF0F5132);
  static const Color _colorVerdeFondo = Color(0xFFD1E7DD);

  // Identificadores del estudiante (uid, documento y código) e iniciales para el avatar
  List<String> _identificadoresEstudiante = [];
  String _inicialesEstudiante = 'ES';

  @override
  void initState() {
    super.initState();
    _cargarIdentidadEstudiante();
  }

  // Obtiene la duración en horas de cada sesión según la configuración o el horario del curso
  int _obtenerHorasPorSesionCurso(Map<String, dynamic> curso) {
    if (curso['horasPorSesion'] is num &&
        (curso['horasPorSesion'] as num) > 0) {
      return (curso['horasPorSesion'] as num).toInt();
    }
    final String horario = (curso['horario'] ?? '').toString();
    if (horario.contains('(3h')) {
      return 3;
    }
    return 2;
  }

  // Consulta en Firestore los posibles identificadores y el nombre del estudiante autenticado
  Future<void> _cargarIdentidadEstudiante() async {
    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final Set<String> ids = {user.uid};
    String iniciales = 'ES';

    try {
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(user.uid)
          .get();

      if (doc.exists && doc.data() != null) {
        final Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
        final String documento = (data['documento'] ?? '').toString().trim();
        final String codigo = (data['codigo'] ?? '').toString().trim();
        final String nombre = (data['nombre'] ?? '').toString().trim();

        if (documento.isNotEmpty) ids.add(documento);
        if (codigo.isNotEmpty) ids.add(codigo);
        if (nombre.isNotEmpty) {
          iniciales = _obtenerIniciales(nombre);
        }
      }
    } catch (_) {
      // Mantiene el fallback con uid
    }

    if (mounted) {
      setState(() {
        _identificadoresEstudiante = ids.toList();
        _inicialesEstudiante = iniciales;
      });
    }
  }

  // Escucha los datos del curso y sus sesiones en tiempo real para construir toda la vista
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: _construirAppBar(context),
      body: SafeArea(
        child: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance
              .collection('cursos')
              .doc(widget.cursoId)
              .snapshots(),
          builder: (context, cursoSnapshot) {
            final Map<String, dynamic> cursoActual =
                (cursoSnapshot.hasData && cursoSnapshot.data!.exists)
                ? (cursoSnapshot.data!.data() as Map<String, dynamic>)
                : widget.datosCurso;

            final int horasPorSesionCurso = _obtenerHorasPorSesionCurso(
              cursoActual,
            );

            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('cursos')
                  .doc(widget.cursoId)
                  .collection('sesiones')
                  .snapshots(),
              builder: (context, sesionesSnapshot) {
                final List<QueryDocumentSnapshot> sesionesDocs =
                    sesionesSnapshot.hasData ? sesionesSnapshot.data!.docs : [];

                return FutureBuilder<_ResumenAsistenciaCurso>(
                  future: _calcularResumenAsistencia(
                    sesionesDocs,
                    horasPorSesionPorDefecto: horasPorSesionCurso,
                  ),
                  builder: (context, resumenSnapshot) {
                    final _ResumenAsistenciaCurso resumen =
                        resumenSnapshot.data ??
                        const _ResumenAsistenciaCurso.vacio();

                    return SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _construirTarjetaInfoCurso(cursoActual),
                          if (resumen.hayClaseActiva) ...[
                            const SizedBox(height: 16),
                            _construirBannerClaseEnCurso(
                              context,
                              yaMarco: resumen.yaMarcoClaseActiva,
                            ),
                          ],
                          const SizedBox(height: 16),
                          _construirTarjetaAvanceAsistencia(
                            cursoActual,
                            resumen,
                          ),
                          const SizedBox(height: 16),
                          _construirBotonHistorial(
                            context,
                            totalSesiones: sesionesDocs.length,
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  // Recorre las sesiones del curso para sumar horas asistidas, faltas y detectar clase activa
  Future<_ResumenAsistenciaCurso> _calcularResumenAsistencia(
    List<QueryDocumentSnapshot> sesionesDocs, {
    required int horasPorSesionPorDefecto,
  }) async {
    if (sesionesDocs.isEmpty) {
      return const _ResumenAsistenciaCurso.vacio();
    }

    final List<String> ids = _identificadoresEstudiante.isNotEmpty
        ? _identificadoresEstudiante
        : [
            if (FirebaseAuth.instance.currentUser != null)
              FirebaseAuth.instance.currentUser!.uid,
          ];

    int horasAsistidas = 0;
    int horasDictadas = 0;
    int asistidas = 0;
    int tardanzas = 0;
    int faltas = 0;
    int justificadas = 0;
    bool hayClaseActiva = false;
    bool yaMarcoClaseActiva = false;

    for (final QueryDocumentSnapshot sesionDoc in sesionesDocs) {
      final Map<String, dynamic> sesionData =
          sesionDoc.data() as Map<String, dynamic>;
      final String estadoSesion = (sesionData['estado'] ?? '')
          .toString()
          .toLowerCase()
          .trim();
      final bool esActiva =
          estadoSesion == 'activa' ||
          estadoSesion == 'en_curso' ||
          sesionData['activa'] == true;

      final int duracionHoras =
          (sesionData['duracionHoras'] is num &&
              (sesionData['duracionHoras'] as num) > 0)
          ? (sesionData['duracionHoras'] as num).toInt()
          : horasPorSesionPorDefecto;

      String? estadoAsistencia;

      for (final String id in ids) {
        final DocumentSnapshot asistDoc = await sesionDoc.reference
            .collection('asistencias')
            .doc(id)
            .get();
        if (asistDoc.exists && asistDoc.data() != null) {
          final Map<String, dynamic> asistData =
              asistDoc.data() as Map<String, dynamic>;
          estadoAsistencia = (asistData['estado'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          break;
        }
      }

      if (estadoAsistencia == null || estadoAsistencia.isEmpty) {
        final dynamic rawRegistros = sesionData['registrosAsistencia'];
        if (rawRegistros is Map) {
          for (final String id in ids) {
            if (rawRegistros.containsKey(id)) {
              estadoAsistencia = (rawRegistros[id] ?? '')
                  .toString()
                  .toLowerCase()
                  .trim();
              break;
            }
          }
        }
      }

      if (esActiva) {
        hayClaseActiva = true;
        if (estadoAsistencia == 'presente' ||
            estadoAsistencia == 'asistio' ||
            estadoAsistencia == 'tardanza' ||
            estadoAsistencia == 'tarde' ||
            estadoAsistencia == 'retardo' ||
            estadoAsistencia == 'justificada' ||
            estadoAsistencia == 'excusa') {
          yaMarcoClaseActiva = true;
        }
      }

      if (estadoAsistencia == 'presente' || estadoAsistencia == 'asistio') {
        asistidas++;
        horasAsistidas += duracionHoras;
        horasDictadas += duracionHoras;
      } else if (estadoAsistencia == 'tardanza' ||
          estadoAsistencia == 'tarde' ||
          estadoAsistencia == 'retardo') {
        tardanzas++;
        horasAsistidas += duracionHoras;
        horasDictadas += duracionHoras;
      } else if (estadoAsistencia == 'justificada' ||
          estadoAsistencia == 'excusa') {
        justificadas++;
        horasAsistidas += duracionHoras;
        horasDictadas += duracionHoras;
      } else if (!esActiva) {
        faltas++;
        horasDictadas += duracionHoras;
      }
    }

    return _ResumenAsistenciaCurso(
      horasAsistidas: horasAsistidas,
      horasDictadas: horasDictadas,
      asistidas: asistidas,
      tardanzas: tardanzas,
      faltas: faltas,
      justificadas: justificadas,
      hayClaseActiva: hayClaseActiva,
      yaMarcoClaseActiva: yaMarcoClaseActiva,
    );
  }

  PreferredSizeWidget _construirAppBar(BuildContext context) {
    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      titleSpacing: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.black87),
        onPressed: () => Navigator.pop(context),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Flexible(
                child: Text(
                  'Detalle del Curso',
                  style: TextStyle(
                    color: Colors.black87,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    height: 1.1,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDECEE),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Estudiante',
                  style: TextStyle(
                    color: _colorEstudiante,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          const Text(
            'Presente • Uniamazonia',
            style: TextStyle(
              color: Colors.black54,
              fontWeight: FontWeight.w600,
              fontSize: 11,
              height: 1.1,
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.info_outline, color: Colors.black87, size: 22),
          onPressed: () => _mostrarInfoReglamento(context),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 16, left: 4),
          child: CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFFDECEE),
            child: Text(
              _inicialesEstudiante,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: _colorEstudiante,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // Muestra una ventana informativa sobre el mínimo del 80% de asistencia exigido por reglamento
  void _mostrarInfoReglamento(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Control de Asistencia',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'De acuerdo con el Reglamento Estudiantil de la Universidad de la Amazonia, debes mantener al menos el 80% de asistencia sobre las horas dictadas para presentar la evaluación final.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Entendido',
              style: TextStyle(
                color: _colorEstudiante,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Utilidades para dar formato legible a los días de clase, salón, bloque e iniciales
  String _formatearDiasYHorario(Map<String, dynamic> curso) {
    final dynamic rawDias = curso['diasSemana'];
    final String horarioRaw = (curso['horario'] ?? 'Horario por definir')
        .toString();
    final String horarioLimpio = horarioRaw.split('(').first.trim();
    final int horasPorSesion = _obtenerHorasPorSesionCurso(curso);

    if (rawDias is List && rawDias.isNotEmpty) {
      final List<String> dias = rawDias.map((d) => d.toString()).toList();
      final String textoDias = dias.length == 1
          ? dias.first
          : '${dias.sublist(0, dias.length - 1).join(', ')} y ${dias.last}';
      final int horasSemanales = dias.length * horasPorSesion;
      return '$textoDias • $horarioLimpio ($horasSemanales hrs/sem)';
    }

    return horarioLimpio;
  }

  String _formatearUbicacion(Map<String, dynamic> curso) {
    final String salon = (curso['salon'] ?? 'Salón por definir')
        .toString()
        .trim();
    final String bloque = (curso['bloque'] ?? '').toString().trim();

    if (bloque.isNotEmpty) {
      return '$salon • $bloque (Campus Florencia)';
    }
    return '$salon (Campus Florencia)';
  }

  String _obtenerIniciales(String nombre) {
    final List<String> partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return 'DC';
    if (partes.length == 1) return partes.first[0].toUpperCase();
    return '${partes[0][0]}${partes[1][0]}'.toUpperCase();
  }

  // Tarjeta principal con los datos de la asignatura, horario, ubicación y docente
  Widget _construirTarjetaInfoCurso(Map<String, dynamic> curso) {
    final String grupo = (curso['grupo'] ?? 'Grupo A').toString().trim();
    final String nombreAsignatura =
        (curso['nombreAsignatura'] ?? 'Asignatura sin nombre').toString();
    final String docenteUid = (curso['docenteUid'] ?? '').toString().trim();
    final String textoHorario = _formatearDiasYHorario(curso);
    final String textoUbicacion = _formatearUbicacion(curso);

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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        grupo,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.black54,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      nombreAsignatura,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Ingeniería de Sistemas • Uniamazonia',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDECEE),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.account_tree_outlined,
                  color: _colorEstudiante,
                  size: 24,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.access_time,
                  size: 16,
                  color: _colorEstudiante,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    textoHorario,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.business_outlined,
                  size: 16,
                  color: _colorEstudiante,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    textoUbicacion,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: Color(0xFFEEEEEE)),
          const SizedBox(height: 14),
          FutureBuilder<DocumentSnapshot>(
            future: docenteUid.isNotEmpty
                ? FirebaseFirestore.instance
                      .collection('usuarios')
                      .doc(docenteUid)
                      .get()
                : null,
            builder: (context, docSnap) {
              String nombreDocente = 'Docente asignado';
              String correoDocente = 'docente@udla.edu.co';
              String iniciales = 'DC';

              if (docSnap.hasData &&
                  docSnap.data != null &&
                  docSnap.data!.exists) {
                final Map<String, dynamic>? data =
                    docSnap.data!.data() as Map<String, dynamic>?;
                final String rawNombre = (data?['nombre'] ?? '')
                    .toString()
                    .trim();
                final String rawCorreo =
                    (data?['correo'] ?? data?['email'] ?? '').toString().trim();

                if (rawNombre.isNotEmpty) {
                  nombreDocente = 'Prof. $rawNombre';
                  iniciales = _obtenerIniciales(rawNombre);
                }
                if (rawCorreo.isNotEmpty) {
                  correoDocente = rawCorreo;
                }
              }

              return Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: _colorEstudiante,
                    child: Text(
                      iniciales,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nombreDocente,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          correoDocente,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black54,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // Banner informativo que aparece cuando el docente tiene una sesión abierta en ese momento
  Widget _construirBannerClaseEnCurso(
    BuildContext context, {
    required bool yaMarco,
  }) {
    final Color fondoBanner = yaMarco
        ? const Color(0xFFE8F5EE)
        : const Color(0xFFEEF0F8);
    final Color colorPunto = yaMarco ? _colorVerdeOscuro : _colorEstudiante;
    final Color fondoPunto = yaMarco
        ? _colorVerdeFondo
        : const Color(0xFFFDECEE);

    return GestureDetector(
      onTap: () => Navigator.pop(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: fondoBanner,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: fondoPunto,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.circle, size: 10, color: colorPunto),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    yaMarco
                        ? 'Asistencia confirmada en vivo'
                        : 'Hay una clase en curso ahora',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    yaMarco
                        ? 'Ya registraste tu presencia en esta sesión'
                        : 'Ve a Inicio para marcar tu asistencia',
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                yaMarco ? 'Marcado' : 'Sesión en vivo',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: yaMarco ? _colorVerdeOscuro : Colors.black87,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Tarjeta de resumen con barra de progreso, porcentaje y desglose de asistencias, faltas y excusas
  Widget _construirTarjetaAvanceAsistencia(
    Map<String, dynamic> curso,
    _ResumenAsistenciaCurso resumen,
  ) {
    final int intensidadHoras = (curso['intensidadHoras'] is num)
        ? (curso['intensidadHoras'] as num).toInt()
        : 36;
    final double metaMinimaHoras = intensidadHoras * 0.8;
    final String textoMeta = metaMinimaHoras % 1 == 0
        ? '${metaMinimaHoras.toInt()}h'
        : '${metaMinimaHoras.toStringAsFixed(1)}h';

    final double porcentajeSobreDictadas = resumen.horasDictadas > 0
        ? (resumen.horasAsistidas / resumen.horasDictadas) * 100
        : 100.0;

    String textoEstado = 'Al día';
    Color colorEstadoTexto = _colorVerdeOscuro;
    Color colorEstadoFondo = _colorVerdeFondo;

    if (resumen.horasDictadas == 0) {
      textoEstado = 'Sin sesiones';
      colorEstadoTexto = Colors.black54;
      colorEstadoFondo = const Color(0xFFF3F4F6);
    } else if (porcentajeSobreDictadas < 70) {
      textoEstado = 'Riesgo por fallas';
      colorEstadoTexto = _colorEstudiante;
      colorEstadoFondo = const Color(0xFFFDECEE);
    } else if (porcentajeSobreDictadas < 80) {
      textoEstado = 'En riesgo (<80%)';
      colorEstadoTexto = const Color(0xFF9A3412);
      colorEstadoFondo = const Color(0xFFFFEDD5);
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.assessment_outlined,
                      size: 18,
                      color: _colorVerdeOscuro,
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Mi Avance de Asistencia',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colorEstadoFondo,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  textoEstado,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: colorEstadoTexto,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              RichText(
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: '${resumen.horasAsistidas} ',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    TextSpan(
                      text: '/ $intensidadHoras hrs',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    resumen.horasDictadas == 0
                        ? '0.0%'
                        : '${porcentajeSobreDictadas.toStringAsFixed(1)}%',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  Text(
                    'De ${resumen.horasDictadas}h dictadas • Meta: $textoMeta',
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: intensidadHoras > 0
                  ? (resumen.horasAsistidas / intensidadHoras).clamp(0.0, 1.0)
                  : 0.0,
              minHeight: 8,
              backgroundColor: const Color(0xFFE5E7EB),
              valueColor: AlwaysStoppedAnimation<Color>(colorEstadoTexto),
            ),
          ),
          const SizedBox(height: 6),
          const Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                '80% mín',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                ),
              ),
              SizedBox(width: 24),
              Text(
                '100%',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _construirCajaMetrica(
                valor: '${resumen.asistidas}',
                etiqueta: 'Asistidas',
                colorValor: _colorVerdeOscuro,
              ),
              const SizedBox(width: 8),
              _construirCajaMetrica(
                valor: '${resumen.tardanzas}',
                etiqueta: 'Tardanza',
                colorValor: const Color(0xFFB45309),
              ),
              const SizedBox(width: 8),
              _construirCajaMetrica(
                valor: '${resumen.faltas}',
                etiqueta: 'Faltas',
                colorValor: _colorEstudiante,
              ),
              const SizedBox(width: 8),
              _construirCajaMetrica(
                valor: '${resumen.justificadas}',
                etiqueta: 'Justif.',
                colorValor: const Color(0xFF3949AB),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2F6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.balance_outlined,
                    size: 18,
                    color: Color(0xFF3949AB),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: RichText(
                    text: const TextSpan(
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.black87,
                        height: 1.4,
                      ),
                      children: [
                        TextSpan(
                          text: 'Reglamento Estudiantil Uniamazonía: ',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        TextSpan(text: 'Se exige un mínimo de '),
                        TextSpan(
                          text: '80% de presencialidad',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        TextSpan(
                          text: ' computada para tener derecho a presentar la evaluación final ordinaria.',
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

  Widget _construirCajaMetrica({
    required String valor,
    required String etiqueta,
    required Color colorValor,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(
              valor,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: colorValor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              etiqueta,
              style: const TextStyle(
                fontSize: 10,
                color: Colors.black54,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Botón inferior que abre el historial completo filtrado por esta materia
  Widget _construirBotonHistorial(
    BuildContext context, {
    required int totalSesiones,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    HistorialEstudiante(cursoIdInicial: widget.cursoId),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 16,
                  backgroundColor: Color(0xFFFDECEE),
                  child: Icon(Icons.history, size: 18, color: _colorEstudiante),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Ver Historial Completo de Sesiones',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        totalSesiones == 1
                            ? '1 sesión registrada en este curso'
                            : '$totalSesiones sesiones registradas en este curso',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.black54),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Modelo interno para agrupar el cálculo de horas y sesiones del estudiante en el curso
class _ResumenAsistenciaCurso {
  final int horasAsistidas;
  final int horasDictadas;
  final int asistidas;
  final int tardanzas;
  final int faltas;
  final int justificadas;
  final bool hayClaseActiva;
  final bool yaMarcoClaseActiva;

  const _ResumenAsistenciaCurso({
    required this.horasAsistidas,
    required this.horasDictadas,
    required this.asistidas,
    required this.tardanzas,
    required this.faltas,
    required this.justificadas,
    required this.hayClaseActiva,
    required this.yaMarcoClaseActiva,
  });

  const _ResumenAsistenciaCurso.vacio()
    : horasAsistidas = 0,
      horasDictadas = 0,
      asistidas = 0,
      tardanzas = 0,
      faltas = 0,
      justificadas = 0,
      hayClaseActiva = false,
      yaMarcoClaseActiva = false;
}
