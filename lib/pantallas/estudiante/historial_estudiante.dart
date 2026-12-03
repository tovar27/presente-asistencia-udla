// Pantalla de historial de asistencia para el estudiante: muestra el resumen porcentual
// por asignatura, permite alternar entre el calendario mensual y la lista de sesiones,
// y habilita el envío de solicitudes de justificación cuando existe una inasistencia.
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class HistorialEstudiante extends StatefulWidget {
  final String? cursoIdInicial;

  const HistorialEstudiante({super.key, this.cursoIdInicial});

  @override
  State<HistorialEstudiante> createState() => _EstadoHistorialEstudiante();
}

class _EstadoHistorialEstudiante extends State<HistorialEstudiante> {
  static const Color _colorEstudiante = Color(0xFFB02A37);
  static const Color _colorFondo = Color(0xFFF8F9FA);
  static const Color _colorVerdeOscuro = Color(0xFF0F5132);
  static const Color _colorVerdeSuave = Color(0xFFD1E7DD);
  static const Color _colorAmbar = Color(0xFFD97706);
  static const Color _colorJustificada = Color(0xFF3949AB);

  static const List<String> _meses = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  // Usuario autenticado, documento del estudiante y estado visual de los filtros
  final User? _usuarioActual = FirebaseAuth.instance.currentUser;

  String _documentoEstudiante = '';
  String _nombreEstudiante = '';
  bool _cargandoPerfil = true;
  String? _cursoSeleccionadoId;
  bool _mostrarCalendario = true;
  DateTime _mesVisible = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    _cursoSeleccionadoId = widget.cursoIdInicial;
    _cargarDocumentoEstudiante();
  }

  // Extrae las dos primeras iniciales del nombre para mostrarlas en el avatar
  String _obtenerIniciales(String nombre) {
    final List<String> partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return 'ES';
    if (partes.length == 1) {
      return partes[0]
          .substring(0, partes[0].length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${partes[0][0]}${partes[1][0]}'.toUpperCase();
  }

  // Consulta el documento de identidad y nombre del estudiante desde su perfil en Firestore
  Future<void> _cargarDocumentoEstudiante() async {
    if (_usuarioActual == null) {
      setState(() => _cargandoPerfil = false);
      return;
    }

    try {
      final DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('usuarios')
          .doc(_usuarioActual.uid)
          .get();

      if (doc.exists && mounted) {
        final Map<String, dynamic>? datos = doc.data() as Map<String, dynamic>?;
        setState(() {
          _documentoEstudiante = (datos?['documento'] ?? '').toString().trim();
          _nombreEstudiante = (datos?['nombre'] ?? 'Estudiante')
              .toString()
              .trim();
          _cargandoPerfil = false;
        });
      } else if (mounted) {
        setState(() => _cargandoPerfil = false);
      }
    } catch (e) {
      debugPrint('Error al cargar documento en historial: $e');
      if (mounted) setState(() => _cargandoPerfil = false);
    }
  }

  // Utilidades para formatear meses, horas de 12h y fechas relativas de cada sesión
  String _nombreMesAnio(DateTime fecha) {
    return '${_meses[fecha.month - 1]} ${fecha.year}';
  }

  String _formatearHora12h(DateTime fecha) {
    final int hora24 = fecha.hour;
    final String periodo = hora24 >= 12 ? 'PM' : 'AM';
    int hora12 = hora24 % 12;
    if (hora12 == 0) hora12 = 12;
    return '${hora12.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')} $periodo';
  }

  String _formatearFechaCorta(DateTime fecha) {
    final String mesAbrev = _meses[fecha.month - 1].substring(0, 3);
    final DateTime hoy = DateTime.now();
    final bool esHoy =
        fecha.year == hoy.year &&
        fecha.month == hoy.month &&
        fecha.day == hoy.day;
    final String base =
        '${fecha.day.toString().padLeft(2, '0')} $mesAbrev ${fecha.year}';
    return esHoy ? 'Hoy, $base' : base;
  }

  // Obtiene la fecha de la sesión desde los campos de Firestore o desde el identificador
  DateTime? _parsearFechaSesion(String docId, Map<String, dynamic> data) {
    if (data['horaInicioRegistro'] is Timestamp) {
      return (data['horaInicioRegistro'] as Timestamp).toDate();
    }
    if (data['fecha'] is Timestamp) {
      return (data['fecha'] as Timestamp).toDate();
    }
    final RegExp regex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})');
    final Match? match = regex.firstMatch(docId);
    if (match != null) {
      return DateTime(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        int.parse(match.group(3)!),
      );
    }
    return null;
  }

  // Revisa cada sesión del curso para determinar si asistió, llegó tarde, faltó o tiene excusa
  Future<List<_DetalleSesionHistorial>> _cargarDetallesSesiones({
    required DocumentReference refCurso,
    required List<QueryDocumentSnapshot> sesionesDocs,
  }) async {
    if (sesionesDocs.isEmpty) return [];

    final List<_DetalleSesionHistorial> lista = await Future.wait(
      sesionesDocs.map((doc) async {
        final Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
        final DateTime? fechaSesion = _parsearFechaSesion(doc.id, data);
        final String estadoSesion = (data['estado'] ?? 'finalizada')
            .toString()
            .toLowerCase();
        final bool esActiva =
            estadoSesion == 'activa' ||
            estadoSesion == 'abierta' ||
            estadoSesion == 'pausado';

        String estadoNormalizado = esActiva ? 'en_curso' : 'ausente';
        String metodoTexto = '';
        DateTime? horaMarcacion;
        String estadoJustificacion = '';

        if (_documentoEstudiante.isNotEmpty) {
          final DocumentSnapshot asistSnap = await doc.reference
              .collection('asistencias')
              .doc(_documentoEstudiante)
              .get();

          if (asistSnap.exists) {
            final Map<String, dynamic> aData =
                asistSnap.data() as Map<String, dynamic>;
            final String rawEstado = (aData['estado'] ?? 'presente')
                .toString()
                .toLowerCase();
            final String rawMetodo = (aData['metodo'] ?? '')
                .toString()
                .toLowerCase();

            if (rawMetodo == 'qr') {
              metodoTexto = 'QR';
            } else if (rawMetodo == 'token') {
              metodoTexto = 'Token';
            } else if (rawMetodo.isNotEmpty) {
              metodoTexto = 'Manual';
            }

            if (aData['horaRegistro'] is Timestamp) {
              horaMarcacion = (aData['horaRegistro'] as Timestamp).toDate();
            } else if (aData['horaMarcacion'] is Timestamp) {
              horaMarcacion = (aData['horaMarcacion'] as Timestamp).toDate();
            }

            if (rawEstado == 'presente' || rawEstado == 'asistio') {
              estadoNormalizado = 'presente';
            } else if (rawEstado == 'retardo' || rawEstado == 'tardanza') {
              estadoNormalizado = 'retardo';
            } else if (rawEstado == 'justificada' || rawEstado == 'excusa') {
              estadoNormalizado = 'justificada';
            } else {
              estadoNormalizado = 'ausente';
            }
          } else if (data['registrosAsistencia'] is Map) {
            final Map<dynamic, dynamic> manualMap =
                data['registrosAsistencia'] as Map<dynamic, dynamic>;
            if (manualMap.containsKey(_documentoEstudiante)) {
              final dynamic val = manualMap[_documentoEstudiante];
              final String rawEstado =
                  (val is Map ? (val['estado'] ?? '') : val.toString())
                      .toLowerCase();
              metodoTexto = 'Lista docente';

              if (rawEstado == 'presente' || rawEstado == 'asistio') {
                estadoNormalizado = 'presente';
              } else if (rawEstado == 'retardo' || rawEstado == 'tardanza') {
                estadoNormalizado = 'retardo';
              } else if (rawEstado == 'justificada' || rawEstado == 'excusa') {
                estadoNormalizado = 'justificada';
              }
            }
          }

          if (estadoNormalizado == 'ausente') {
            final DocumentSnapshot justSnap = await doc.reference
                .collection('justificaciones')
                .doc(_documentoEstudiante)
                .get();
            if (justSnap.exists) {
              final Map<String, dynamic> jData =
                  justSnap.data() as Map<String, dynamic>;
              final String estJust = (jData['estado'] ?? 'pendiente')
                  .toString()
                  .toLowerCase();
              if (estJust == 'aprobada') {
                estadoNormalizado = 'justificada';
                estadoJustificacion = 'aprobada';
              } else {
                estadoJustificacion = estJust;
              }
            }
          }
        }

        return _DetalleSesionHistorial(
          sesionId: doc.id,
          fechaSesion: fechaSesion,
          estado: estadoNormalizado,
          metodo: metodoTexto,
          horaMarcacion: horaMarcacion,
          estadoJustificacion: estadoJustificacion,
        );
      }),
    );

    lista.sort((a, b) {
      final DateTime fa = a.fechaSesion ?? DateTime(2000);
      final DateTime fb = b.fechaSesion ?? DateTime(2000);
      return fb.compareTo(fa);
    });

    return lista;
  }

  // Abre una ventana emergente para redactar y enviar una solicitud de justificación al docente
  void _mostrarDialogoJustificacion({
    required DocumentReference refCurso,
    required String sesionId,
    required String fechaSesionTexto,
  }) {
    final TextEditingController motivoCtrl = TextEditingController();
    bool enviando = false;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.description_outlined, color: _colorEstudiante),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Solicitar Justificación',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sesión: $fechaSesionTexto',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: motivoCtrl,
                enabled: !enviando,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: 'Describe el motivo (ej. Incapacidad médica, calamidad doméstica)...',
                  hintStyle: const TextStyle(fontSize: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: enviando ? null : () => Navigator.pop(dialogContext),
              child: const Text(
                'Cancelar',
                style: TextStyle(color: Colors.black54),
              ),
            ),
            ElevatedButton(
              onPressed: enviando
                  ? null
                  : () async {
                      final String motivo = motivoCtrl.text.trim();
                      if (motivo.isEmpty) {
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Escribe el motivo de tu inasistencia antes de enviar.',
                            ),
                            backgroundColor: _colorEstudiante,
                          ),
                        );
                        return;
                      }

                      if (_documentoEstudiante.isEmpty) return;

                      setDialogState(() => enviando = true);
                      try {
                        await refCurso
                            .collection('sesiones')
                            .doc(sesionId)
                            .collection('justificaciones')
                            .doc(_documentoEstudiante)
                            .set({
                              'uid': _usuarioActual?.uid ?? '',
                              'documento': _documentoEstudiante,
                              'nombre': _nombreEstudiante,
                              'cursoId': refCurso.id,
                              'sesionId': sesionId,
                              'motivo': motivo,
                              'estado': 'pendiente',
                              'fechaSolicitud': FieldValue.serverTimestamp(),
                            }, SetOptions(merge: true));

                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        if (!mounted) return;
                        setState(() {});
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Solicitud de justificación enviada al docente.',
                            ),
                            backgroundColor: _colorVerdeOscuro,
                          ),
                        );
                      } catch (e) {
                        setDialogState(() => enviando = false);
                        if (!mounted) return;
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text('Error al enviar solicitud: $e'),
                            backgroundColor: _colorEstudiante,
                          ),
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: _colorEstudiante,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                enviando ? 'Enviando...' : 'Enviar',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Escucha los cursos inscritos del estudiante y construye la pantalla de historial
  @override
  Widget build(BuildContext context) {
    final bool puedeVolver = Navigator.canPop(context);

    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: _construirAppBar(puedeVolver),
      body: SafeArea(
        child: _cargandoPerfil
            ? const Center(
                child: CircularProgressIndicator(color: _colorEstudiante),
              )
            : _documentoEstudiante.isEmpty
            ? const Center(
                child: Text(
                  'No se encontró el documento del estudiante.',
                  style: TextStyle(color: Colors.black54),
                ),
              )
            : StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collectionGroup('estudiantes')
                    .where('documento', isEqualTo: _documentoEstudiante)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(color: _colorEstudiante),
                    );
                  }

                  final List<QueryDocumentSnapshot> inscripciones =
                      snapshot.data?.docs ?? [];

                  if (inscripciones.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Aún no estás inscrito en ningún curso activo.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.black54),
                        ),
                      ),
                    );
                  }

                  final List<DocumentReference> refsCursos = [];
                  final Set<String> idsVistos = {};
                  for (final doc in inscripciones) {
                    final DocumentReference? ref = doc.reference.parent.parent;
                    if (ref != null && idsVistos.add(ref.id)) {
                      refsCursos.add(ref);
                    }
                  }

                  if (refsCursos.isEmpty) {
                    return const SizedBox.shrink();
                  }

                  final String idActivo =
                      (_cursoSeleccionadoId != null &&
                          refsCursos.any((r) => r.id == _cursoSeleccionadoId))
                      ? _cursoSeleccionadoId!
                      : refsCursos.first.id;

                  final DocumentReference refCursoActivo = refsCursos
                      .firstWhere((r) => r.id == idActivo);

                  return _construirContenidoHistorial(
                    refsCursos: refsCursos,
                    refCursoActivo: refCursoActivo,
                  );
                },
              ),
      ),
    );
  }

  // Barra superior con el título, etiqueta de rol, botón de ayuda e iniciales
  PreferredSizeWidget _construirAppBar(bool puedeVolver) {
    final String iniciales = _obtenerIniciales(_nombreEstudiante);

    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      automaticallyImplyLeading: false,
      titleSpacing: puedeVolver ? 0 : 16,
      leading: puedeVolver
          ? IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.black87),
              onPressed: () => Navigator.pop(context),
            )
          : null,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Flexible(
                child: Text(
                  'Historial de Asistencia',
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
          onPressed: () {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text(
                    'Puedes alternar entre la vista de lista y el calendario mensual.',
                  ),
                  backgroundColor: _colorEstudiante,
                  duration: Duration(seconds: 2),
                ),
              );
          },
        ),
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

  // Calcula las métricas globales de la materia seleccionada y organiza los bloques de vista
  Widget _construirContenidoHistorial({
    required List<DocumentReference> refsCursos,
    required DocumentReference refCursoActivo,
  }) {
    return StreamBuilder<DocumentSnapshot>(
      stream: refCursoActivo.snapshots(),
      builder: (context, cursoSnap) {
        final Map<String, dynamic> datosCurso =
            (cursoSnap.hasData && cursoSnap.data!.exists)
            ? (cursoSnap.data!.data() as Map<String, dynamic>)
            : {};

        return StreamBuilder<QuerySnapshot>(
          stream: refCursoActivo.collection('sesiones').snapshots(),
          builder: (context, sesionesSnap) {
            final List<QueryDocumentSnapshot> sesionesDocs =
                sesionesSnap.data?.docs ?? [];

            return FutureBuilder<List<_DetalleSesionHistorial>>(
              future: _cargarDetallesSesiones(
                refCurso: refCursoActivo,
                sesionesDocs: sesionesDocs,
              ),
              builder: (context, detallesSnap) {
                final List<_DetalleSesionHistorial> detalles =
                    detallesSnap.data ?? [];

                final int asistidas = detalles
                    .where((d) => d.estado == 'presente')
                    .length;
                final int tardanzas = detalles
                    .where((d) => d.estado == 'retardo')
                    .length;
                final int ausentes = detalles
                    .where((d) => d.estado == 'ausente')
                    .length;
                final int justificadas = detalles
                    .where((d) => d.estado == 'justificada')
                    .length;

                final int totalComputables =
                    asistidas + tardanzas + ausentes + justificadas;
                final int porcentajeAsistencia = totalComputables > 0
                    ? (((asistidas + tardanzas + justificadas) * 100) /
                              totalComputables)
                          .round()
                    : 0;

                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (refsCursos.length > 1) ...[
                        _construirSelectorCursos(
                          refsCursos: refsCursos,
                          cursoActivoId: refCursoActivo.id,
                        ),
                        const SizedBox(height: 12),
                      ],
                      _construirTarjetaResumenCurso(
                        datosCurso: datosCurso,
                        asistidas: asistidas,
                        tardanzas: tardanzas,
                        ausentes: ausentes,
                        justificadas: justificadas,
                        porcentajeAsistencia: porcentajeAsistencia,
                      ),
                      const SizedBox(height: 14),
                      _construirInterruptorVista(),
                      const SizedBox(height: 14),
                      if (_mostrarCalendario) ...[
                        _construirTarjetaCalendario(detalles),
                        const SizedBox(height: 18),
                      ],
                      _construirSeccionRegistroSesiones(
                        refCurso: refCursoActivo,
                        detalles: detalles,
                      ),
                      const SizedBox(height: 18),
                      _construirTarjetaDiscrepancia(),
                      const SizedBox(height: 24),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  // Fila horizontal de chips para cambiar de asignatura cuando tiene más de una inscrita
  Widget _construirSelectorCursos({
    required List<DocumentReference> refsCursos,
    required String cursoActivoId,
  }) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: refsCursos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final DocumentReference ref = refsCursos[index];
          final bool seleccionado = ref.id == cursoActivoId;

          return FutureBuilder<DocumentSnapshot>(
            future: ref.get(),
            builder: (context, snap) {
              String etiqueta = 'Curso ${index + 1}';
              if (snap.hasData && snap.data != null && snap.data!.exists) {
                final Map<String, dynamic>? d =
                    snap.data!.data() as Map<String, dynamic>?;
                etiqueta = (d?['nombreAsignatura'] ?? etiqueta).toString();
              }

              return ChoiceChip(
                label: Text(
                  etiqueta,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: seleccionado ? Colors.white : Colors.black87,
                  ),
                ),
                selected: seleccionado,
                selectedColor: _colorEstudiante,
                backgroundColor: Colors.white,
                onSelected: (_) {
                  setState(() => _cursoSeleccionadoId = ref.id);
                },
              );
            },
          );
        },
      ),
    );
  }

  // Tarjeta superior con el porcentaje de asistencia, barra proporcional y conteo por estado
  Widget _construirTarjetaResumenCurso({
    required Map<String, dynamic> datosCurso,
    required int asistidas,
    required int tardanzas,
    required int ausentes,
    required int justificadas,
    required int porcentajeAsistencia,
  }) {
    final String nombreAsignatura =
        (datosCurso['nombreAsignatura'] ?? 'Asignatura').toString();
    final String salon = (datosCurso['salon'] ?? 'Salón por definir')
        .toString()
        .trim();
    final String bloque = (datosCurso['bloque'] ?? '').toString().trim();
    final int intensidadHoras = (datosCurso['intensidadHoras'] is num)
        ? (datosCurso['intensidadHoras'] as num).toInt()
        : 36;

    final String ubicacion = bloque.isNotEmpty
        ? '$salon • $bloque • Campus Florencia'
        : '$salon • Campus Florencia';

    final int totalSegmentos = asistidas + tardanzas + ausentes + justificadas;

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
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.schedule,
                          size: 12,
                          color: Colors.black54,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '$intensidadHoras hrs semestrales',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.black54,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      nombreAsignatura,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 13,
                          color: _colorEstudiante,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            ubicacion,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.black54,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$porcentajeAsistencia%',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: (totalSegmentos == 0 || porcentajeAsistencia >= 80)
                          ? _colorVerdeOscuro
                          : _colorEstudiante,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'ASISTENCIA',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: Colors.black45,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: 6,
              width: double.infinity,
              color: const Color(0xFFE5E7EB),
              child: totalSegmentos == 0
                  ? const SizedBox.shrink()
                  : Row(
                      children: [
                        if (asistidas > 0)
                          Expanded(
                            flex: asistidas,
                            child: const ColoredBox(color: _colorVerdeOscuro),
                          ),
                        if (tardanzas > 0)
                          Expanded(
                            flex: tardanzas,
                            child: const ColoredBox(color: _colorAmbar),
                          ),
                        if (ausentes > 0)
                          Expanded(
                            flex: ausentes,
                            child: const ColoredBox(color: _colorEstudiante),
                          ),
                        if (justificadas > 0)
                          Expanded(
                            flex: justificadas,
                            child: const ColoredBox(color: _colorJustificada),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),

          Row(
            children: [
              _construirMiniCajaEstado(
                colorPunto: _colorVerdeOscuro,
                valor: '$asistidas',
                etiqueta: 'Asistidas',
              ),
              const SizedBox(width: 6),
              _construirMiniCajaEstado(
                colorPunto: _colorAmbar,
                valor: '$tardanzas',
                etiqueta: 'Tardanza',
              ),
              const SizedBox(width: 6),
              _construirMiniCajaEstado(
                colorPunto: _colorEstudiante,
                valor: '$ausentes',
                etiqueta: 'Ausente',
              ),
              const SizedBox(width: 6),
              _construirMiniCajaEstado(
                colorPunto: _colorJustificada,
                valor: '$justificadas',
                etiqueta: 'Justificada',
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Cuadro individual con el total numérico de asistidas, tardanzas, ausentes o justificadas
  Widget _construirMiniCajaEstado({
    required Color colorPunto,
    required String valor,
    required String etiqueta,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.circle, size: 7, color: colorPunto),
                const SizedBox(width: 4),
                Text(
                  valor,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              etiqueta,
              style: const TextStyle(
                fontSize: 10,
                color: Colors.black54,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  // Selector para alternar entre la lista cronológica de sesiones y el calendario mensual
  Widget _construirInterruptorVista() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFECEEF4),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _mostrarCalendario = false),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: !_mostrarCalendario
                      ? Colors.white
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.format_list_bulleted,
                      size: 16,
                      color: !_mostrarCalendario
                          ? _colorEstudiante
                          : Colors.black54,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Lista de sesiones',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: !_mostrarCalendario
                            ? _colorEstudiante
                            : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _mostrarCalendario = true),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: _mostrarCalendario ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 16,
                      color: _mostrarCalendario
                          ? _colorEstudiante
                          : Colors.black54,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _nombreMesAnio(_mesVisible),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: _mostrarCalendario
                              ? _colorEstudiante
                              : Colors.black54,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Calendario mensual interactivo que colorea cada día según el estado de asistencia
  Widget _construirTarjetaCalendario(List<_DetalleSesionHistorial> detalles) {
    final DateTime hoy = DateTime.now();
    final DateTime primerDiaMes = DateTime(
      _mesVisible.year,
      _mesVisible.month,
      1,
    );
    final int diasEnMes = DateTime(
      _mesVisible.year,
      _mesVisible.month + 1,
      0,
    ).day;
    final int offsetInicio = primerDiaMes.weekday - 1;
    final int totalCeldas = ((offsetInicio + diasEnMes) / 7).ceil() * 7;

    final Map<int, String> estadoPorDia = {};
    for (final d in detalles) {
      final DateTime? fecha = d.fechaSesion;
      if (fecha != null &&
          fecha.year == _mesVisible.year &&
          fecha.month == _mesVisible.month) {
        estadoPorDia[fecha.day] = d.estado;
      }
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
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  InkWell(
                    onTap: () {
                      setState(() {
                        _mesVisible = DateTime(
                          _mesVisible.year,
                          _mesVisible.month - 1,
                        );
                      });
                    },
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.chevron_left, size: 20),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _nombreMesAnio(_mesVisible),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () {
                      setState(() {
                        _mesVisible = DateTime(
                          _mesVisible.year,
                          _mesVisible.month + 1,
                        );
                      });
                    },
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.chevron_right, size: 20),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2F6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Semestre 2026-2',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: _colorJustificada,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          const Row(
            children: [
              _EtiquetaDiaSemana('L'),
              _EtiquetaDiaSemana('M'),
              _EtiquetaDiaSemana('M'),
              _EtiquetaDiaSemana('J'),
              _EtiquetaDiaSemana('V'),
              _EtiquetaDiaSemana('S'),
              _EtiquetaDiaSemana('D'),
            ],
          ),
          const SizedBox(height: 8),

          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: totalCeldas,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 1.05,
            ),
            itemBuilder: (context, index) {
              final int numeroDia = index - offsetInicio + 1;
              if (numeroDia < 1 || numeroDia > diasEnMes) {
                return const SizedBox.shrink();
              }

              final bool esHoy =
                  hoy.year == _mesVisible.year &&
                  hoy.month == _mesVisible.month &&
                  hoy.day == numeroDia;

              final String? estadoDia = estadoPorDia[numeroDia];

              Color fondoCelda = Colors.transparent;
              Color colorTexto = Colors.black87;

              if (estadoDia == 'presente' || estadoDia == 'en_curso') {
                fondoCelda = _colorVerdeSuave;
                colorTexto = _colorVerdeOscuro;
              } else if (estadoDia == 'retardo') {
                fondoCelda = const Color(0xFFFEF3C7);
                colorTexto = _colorAmbar;
              } else if (estadoDia == 'justificada') {
                fondoCelda = const Color(0xFFE8EAF6);
                colorTexto = _colorJustificada;
              } else if (estadoDia == 'ausente') {
                fondoCelda = const Color(0xFFFDECEE);
                colorTexto = _colorEstudiante;
              } else if (esHoy) {
                fondoCelda = _colorVerdeOscuro;
                colorTexto = Colors.white;
              }

              return Container(
                decoration: BoxDecoration(
                  color: fondoCelda,
                  borderRadius: BorderRadius.circular(10),
                  border: esHoy
                      ? Border.all(color: _colorVerdeOscuro, width: 1.5)
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$numeroDia',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: esHoy || estadoDia != null
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: colorTexto,
                      ),
                    ),
                    if (esHoy)
                      Text(
                        'HOY',
                        style: TextStyle(
                          fontSize: 7.5,
                          fontWeight: FontWeight.bold,
                          color: estadoDia == null
                              ? Colors.white
                              : _colorVerdeOscuro,
                          height: 1.1,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: Color(0xFFEEEEEE)),
          const SizedBox(height: 10),

          const Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ItemLeyendaCalendario(
                      color: _colorVerdeOscuro,
                      texto: 'Presente (verde)',
                    ),
                    SizedBox(height: 4),
                    _ItemLeyendaCalendario(
                      color: _colorEstudiante,
                      texto: 'Ausente (rojo)',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ItemLeyendaCalendario(
                      color: _colorAmbar,
                      texto: 'Tardanza (naranja)',
                    ),
                    SizedBox(height: 4),
                    _ItemLeyendaCalendario(
                      color: _colorJustificada,
                      texto: 'Justificada (morado/azul)',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Listado detallado por sesión con el método de marcaje y botón para justificar faltas
  Widget _construirSeccionRegistroSesiones({
    required DocumentReference refCurso,
    required List<_DetalleSesionHistorial> detalles,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Registro por sesión',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            Text(
              'Total: ${detalles.length} sesiones',
              style: const TextStyle(
                fontSize: 11,
                color: Colors.black54,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (detalles.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Text(
              'Aún no hay sesiones registradas en este curso. Cuando el docente inicie clase, aparecerá el historial aquí.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: detalles.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final _DetalleSesionHistorial item = detalles[index];
              final int numeroSesion = detalles.length - index;
              final String fechaTexto = item.fechaSesion != null
                  ? _formatearFechaCorta(item.fechaSesion!)
                  : item.sesionId;
              final String horaBase = item.horaMarcacion != null
                  ? _formatearHora12h(item.horaMarcacion!)
                  : (item.fechaSesion != null
                        ? _formatearHora12h(item.fechaSesion!)
                        : '--:--');

              Color colorBorde = _colorEstudiante;
              Color colorBadgeFondo = const Color(0xFFFDECEE);
              Color colorBadgeTexto = _colorEstudiante;
              IconData iconoBadge = Icons.cancel_outlined;
              String textoBadge = 'Ausente';
              String subtitulo = 'Sin registro de marcaje ($horaBase)';

              if (item.estado == 'presente') {
                colorBorde = _colorVerdeOscuro;
                colorBadgeFondo = _colorVerdeSuave;
                colorBadgeTexto = _colorVerdeOscuro;
                iconoBadge = Icons.check_circle_outline;
                textoBadge = 'Presente';
                subtitulo = item.metodo.isNotEmpty
                    ? '$horaBase • Vía ${item.metodo}'
                    : '$horaBase • Asistencia confirmada';
              } else if (item.estado == 'retardo') {
                colorBorde = _colorAmbar;
                colorBadgeFondo = const Color(0xFFFEF3C7);
                colorBadgeTexto = _colorAmbar;
                iconoBadge = Icons.schedule;
                textoBadge = 'Tardanza';
                subtitulo = item.metodo.isNotEmpty
                    ? '$horaBase • Vía ${item.metodo}'
                    : '$horaBase • Fuera de tolerancia';
              } else if (item.estado == 'justificada') {
                colorBorde = _colorJustificada;
                colorBadgeFondo = const Color(0xFFE8EAF6);
                colorBadgeTexto = _colorJustificada;
                iconoBadge = Icons.verified_outlined;
                textoBadge = 'Justificada';
                subtitulo = 'Excusa validada por el docente';
              } else if (item.estado == 'en_curso') {
                colorBorde = _colorVerdeOscuro;
                colorBadgeFondo = _colorVerdeSuave;
                colorBadgeTexto = _colorVerdeOscuro;
                iconoBadge = Icons.sensors;
                textoBadge = 'En curso';
                subtitulo = '$horaBase • Sesión abierta';
              }

              final bool tienePendiente =
                  item.estadoJustificacion == 'pendiente';
              final bool fueRechazada = item.estadoJustificacion == 'rechazada';

              return Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(width: 5, color: colorBorde),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 30,
                                      height: 30,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF4F6F9),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '$numeroSesion',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.black87,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            fechaTexto,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.black87,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            subtitulo,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.black54,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colorBadgeFondo,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            iconoBadge,
                                            size: 13,
                                            color: colorBadgeTexto,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            textoBadge,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.bold,
                                              color: colorBadgeTexto,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (item.estado == 'ausente') ...[
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Icon(
                                        tienePendiente
                                            ? Icons.hourglass_top_rounded
                                            : Icons.error_outline,
                                        size: 13,
                                        color: tienePendiente
                                            ? _colorJustificada
                                            : _colorEstudiante,
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          tienePendiente
                                              ? 'Justificación enviada • En revisión del docente'
                                              : (fueRechazada
                                                    ? 'Justificación rechazada por el docente • Puedes reenviar'
                                                    : 'Inasistencia sin justificar • Pendiente de validar'),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: tienePendiente
                                                ? _colorJustificada
                                                : _colorEstudiante,
                                            fontWeight: FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!tienePendiente) ...[
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      width: double.infinity,
                                      height: 38,
                                      child: ElevatedButton.icon(
                                        onPressed: () =>
                                            _mostrarDialogoJustificacion(
                                              refCurso: refCurso,
                                              sesionId: item.sesionId,
                                              fechaSesionTexto: fechaTexto,
                                            ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: _colorEstudiante,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          elevation: 0,
                                        ),
                                        icon: const Icon(
                                          Icons.note_add_outlined,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                        label: Text(
                                          fueRechazada
                                              ? 'Volver a Solicitar Justificación'
                                              : 'Solicitar Justificación',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  // Nota informativa sobre el plazo reglamentario de 3 días hábiles para radicar excusas
  Widget _construirTarjetaDiscrepancia() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECEE),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.help_outline_rounded,
              size: 18,
              color: _colorEstudiante,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '¿Notas alguna discrepancia?',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: _colorEstudiante,
                  ),
                ),
                const SizedBox(height: 4),
                RichText(
                  text: const TextSpan(
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.black87,
                      height: 1.4,
                    ),
                    children: [
                      TextSpan(
                        text: 'Recuerda que según el estatuto de la Uniamazonia tienes hasta ',
                      ),
                      TextSpan(
                        text: '3 días hábiles',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _colorEstudiante,
                        ),
                      ),
                      TextSpan(
                        text: ' para radicar tu excusa médica o solicitar aclaración al docente.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Modelos y componentes auxiliares para representar cada sesión y la leyenda del calendario
class _DetalleSesionHistorial {
  final String sesionId;
  final DateTime? fechaSesion;
  final String estado;
  final String metodo;
  final DateTime? horaMarcacion;
  final String estadoJustificacion;

  const _DetalleSesionHistorial({
    required this.sesionId,
    required this.fechaSesion,
    required this.estado,
    required this.metodo,
    required this.horaMarcacion,
    required this.estadoJustificacion,
  });
}

class _EtiquetaDiaSemana extends StatelessWidget {
  final String texto;
  const _EtiquetaDiaSemana(this.texto);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Center(
        child: Text(
          texto,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Colors.black45,
          ),
        ),
      ),
    );
  }
}

class _ItemLeyendaCalendario extends StatelessWidget {
  final Color color;
  final String texto;

  const _ItemLeyendaCalendario({required this.color, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.circle, size: 8, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            texto,
            style: const TextStyle(fontSize: 10.5, color: Colors.black87),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
