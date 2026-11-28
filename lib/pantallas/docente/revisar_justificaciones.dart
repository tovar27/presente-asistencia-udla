import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class RevisarJustificacionesScreen extends StatefulWidget {
  final String cursoId;
  final String nombreAsignatura;
  final String codigo;

  const RevisarJustificacionesScreen({
    super.key,
    required this.cursoId,
    required this.nombreAsignatura,
    required this.codigo,
  });

  @override
  State<RevisarJustificacionesScreen> createState() =>
      _RevisarJustificacionesScreenState();
}

class _RevisarJustificacionesScreenState
    extends State<RevisarJustificacionesScreen> {
  final TextEditingController _controladorBusqueda = TextEditingController();
  final Map _controladoresComentario = {};

  String _textoBusqueda = "";
  String _filtroActual = "Pendientes";

  final Color _colorPrimario = const Color(0xFF00382A);
  final Color _colorFondo = const Color(0xFFF9F9FF);
  final Color _colorTarjetaClara = const Color(0xFFEEF0FF);

  StreamSubscription? _subSesiones;
  final Map _subsJustificaciones = {};
  final Map _datosSesiones = {};
  final Map _justificacionesPorSesion = {};

  bool _cargando = true;
  final Set _procesandoIds = {};

  @override
  void initState() {
    super.initState();
    _escucharJustificacionesDelCurso();
  }

  @override
  void dispose() {
    _controladorBusqueda.dispose();
    for (final controller in _controladoresComentario.values) {
      (controller as TextEditingController).dispose();
    }
    _subSesiones?.cancel();
    for (final sub in _subsJustificaciones.values) {
      (sub as StreamSubscription).cancel();
    }
    super.dispose();
  }

  String _normalizarId(dynamic valor) {
    final String limpio = (valor ?? '').toString().trim();
    if (limpio.isEmpty) return '';
    return limpio.replaceAll(RegExp(r'\.0+$'), '');
  }

  void _escucharJustificacionesDelCurso() {
    _subSesiones = FirebaseFirestore.instance
        .collection('cursos')
        .doc(widget.cursoId)
        .collection('sesiones')
        .snapshots()
        .listen(
          (sesionesSnap) {
            final Set sesionesActivasIds = sesionesSnap.docs
                .map((d) => d.id)
                .toSet();

            // Cancelar listeners de sesiones eliminadas
            final List idsAEliminar = _subsJustificaciones.keys
                .where((id) => !sesionesActivasIds.contains(id))
                .map((id) => id.toString())
                .toList();
            for (final itemId in idsAEliminar) {
              final String id = itemId.toString();
              (_subsJustificaciones[id] as StreamSubscription?)?.cancel();
              _subsJustificaciones.remove(id);
              _datosSesiones.remove(id);
              _justificacionesPorSesion.remove(id);
            }

            if (sesionesSnap.docs.isEmpty && mounted) {
              setState(() => _cargando = false);
              return;
            }

            for (final sesionDoc in sesionesSnap.docs) {
              final String sesionId = sesionDoc.id;
              _datosSesiones[sesionId] =
                  sesionDoc.data() as Map<String, dynamic>;

              if (!_subsJustificaciones.containsKey(sesionId)) {
                _subsJustificaciones[sesionId] = sesionDoc.reference
                    .collection('justificaciones')
                    .snapshots()
                    .listen((justSnap) {
                      final List listaSesion = justSnap.docs
                          .map((doc) => _mapearJustificacion(sesionId, doc))
                          .toList();

                      if (mounted) {
                        setState(() {
                          _justificacionesPorSesion[sesionId] = listaSesion;
                          _cargando = false;
                        });
                      }
                    });
              }
            }

            if (mounted && _cargando) {
              setState(() => _cargando = false);
            }
          },
          onError: (_) {
            if (mounted) {
              setState(() => _cargando = false);
            }
          },
        );
  }

  Map<String, dynamic> _mapearJustificacion(
    String sesionId,
    QueryDocumentSnapshot doc,
  ) {
    final Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
    final Map<String, dynamic> sesionData =
        (_datosSesiones[sesionId] as Map<String, dynamic>?) ?? {};

    final String nombre =
        (data['nombre'] ?? data['nombreEstudiante'] ?? 'Estudiante')
            .toString()
            .trim();
    final String documento = _normalizarId(
      data['documento'] ?? data['codigo'] ?? doc.id,
    );
    final String uidEstudiante = _normalizarId(
      data['uidEstudiante'] ?? data['estudianteUid'] ?? data['uid'],
    );

    final String estadoRaw = (data['estado'] ?? 'pendiente')
        .toString()
        .toLowerCase()
        .trim();
    String estadoNormalizado = 'Pendiente';
    if (estadoRaw == 'aprobada' || estadoRaw == 'aprobado') {
      estadoNormalizado = 'Aprobada';
    } else if (estadoRaw == 'rechazada' || estadoRaw == 'rechazado') {
      estadoNormalizado = 'Rechazada';
    }

    final DateTime? fechaSesion =
        _extraerFecha(
          sesionData['horaInicioRegistro'] ??
              sesionData['fecha'] ??
              sesionData['fechaInicio'] ??
              sesionData['creadoEn'] ??
              sesionId,
        ) ??
        _extraerFecha(data['fechaSolicitud']);

    final String fechaFalla = fechaSesion != null
        ? _formatearFechaCorta(fechaSesion)
        : 'Sesión registrada';
    final String horaFalla =
        (sesionData['horario'] ??
                _formatearHora(fechaSesion) ??
                'Horario de clase')
            .toString();

    final String motivoTexto =
        (data['motivo'] ?? data['mensaje'] ?? 'Sin descripción detallada.')
            .toString()
            .trim();
    final String motivoCorto =
        (data['motivoCorto'] ?? data['tipoMotivo'] ?? 'Solicitud de excusa')
            .toString()
            .trim();

    return {
      'claveUnica': '${sesionId}_${doc.id}',
      'sesionId': sesionId,
      'justificacionId': doc.id,
      'uidEstudiante': uidEstudiante,
      'nombre': nombre.isEmpty ? 'Estudiante' : nombre,
      'documento': documento,
      'iniciales': _obtenerIniciales(nombre),
      'fechaFalla': fechaFalla,
      'horaFalla': horaFalla,
      'motivoCorto': motivoCorto,
      'mensaje': motivoTexto,
      'archivoNombre': (data['archivoNombre'] ?? '').toString().trim(),
      'archivoUrl': (data['archivoUrl'] ?? '').toString().trim(),
      'comentarioDocente': (data['comentarioDocente'] ?? '').toString().trim(),
      'estado': estadoNormalizado,
      'ordenTimestamp': fechaSesion?.millisecondsSinceEpoch ?? 0,
    };
  }

  DateTime? _extraerFecha(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }

  String _formatearFechaCorta(DateTime fecha) {
    const List meses = [
      'Ene',
      'Feb',
      'Mar',
      'Abr',
      'May',
      'Jun',
      'Jul',
      'Ago',
      'Sep',
      'Oct',
      'Nov',
      'Dic',
    ];
    return '${fecha.day.toString().padLeft(2, '0')} ${meses[fecha.month - 1]} ${fecha.year}';
  }

  String? _formatearHora(DateTime? fecha) {
    if (fecha == null) return null;
    final int h = fecha.hour;
    final String min = fecha.minute.toString().padLeft(2, '0');
    final String sufijo = h >= 12 ? 'PM' : 'AM';
    final int h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    return '${h12.toString().padLeft(2, '0')}:$min $sufijo';
  }

  String _obtenerIniciales(String nombre) {
    final List partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return 'ES';
    if (partes.length == 1) return partes.first.toString()[0].toUpperCase();
    return '${partes[0].toString()[0]}${partes[1].toString()[0]}'.toUpperCase();
  }

  List get _todasLasJustificaciones {
    final List lista = [];
    for (final item in _justificacionesPorSesion.values) {
      if (item is List) {
        for (final j in item) {
          if (j is Map<String, dynamic>) {
            lista.add(j);
          }
        }
      }
    }
    lista.sort((a, b) {
      final Map<String, dynamic> mapA = a as Map<String, dynamic>;
      final Map<String, dynamic> mapB = b as Map<String, dynamic>;
      return (mapB['ordenTimestamp'] as int).compareTo(
        mapA['ordenTimestamp'] as int,
      );
    });
    return lista;
  }

  TextEditingController _obtenerControladorComentario(String claveUnica) {
    if (!_controladoresComentario.containsKey(claveUnica)) {
      _controladoresComentario[claveUnica] = TextEditingController();
    }
    return _controladoresComentario[claveUnica] as TextEditingController;
  }

  Future _procesarJustificacion(Map<String, dynamic> just, bool aprobar) async {
    final String claveUnica = just['claveUnica'] as String;
    if (_procesandoIds.contains(claveUnica)) return;

    setState(() => _procesandoIds.add(claveUnica));

    try {
      final FirebaseFirestore firestore = FirebaseFirestore.instance;
      final String sesionId = just['sesionId'] as String;
      final String justificacionId = just['justificacionId'] as String;
      final String comentario = _obtenerControladorComentario(claveUnica).text
          .trim();

      final DocumentReference sesionRef = firestore
          .collection('cursos')
          .doc(widget.cursoId)
          .collection('sesiones')
          .doc(sesionId);

      final DocumentReference justRef = sesionRef
          .collection('justificaciones')
          .doc(justificacionId);

      // 1. Actualizar estado y comentario de la justificación
      await justRef.update({
        'estado': aprobar ? 'aprobada' : 'rechazada',
        'comentarioDocente': comentario,
        'fechaRespuesta': FieldValue.serverTimestamp(),
        'docenteRevisorUid': FirebaseAuth.instance.currentUser?.uid,
      });

      // 2. Si se aprueba, actualizar asistencia a 'justificada'
      if (aprobar) {
        final String docJustNorm = _normalizarId(just['documento']);
        final String uidJustNorm = _normalizarId(just['uidEstudiante']);
        final String idJustNorm = _normalizarId(justificacionId);

        final Set candidatosId = {};
        for (final posible in [
          justificacionId.trim(),
          idJustNorm,
          docJustNorm,
          uidJustNorm,
        ]) {
          if (posible.isNotEmpty) candidatosId.add(posible);
        }

        final QuerySnapshot estudiantesCurso = await firestore
            .collection('cursos')
            .doc(widget.cursoId)
            .collection('estudiantes')
            .get();

        for (final estDoc in estudiantesCurso.docs) {
          final Map<String, dynamic> estData =
              estDoc.data() as Map<String, dynamic>;
          final String docIdNorm = _normalizarId(estDoc.id);
          final String docEst = _normalizarId(estData['documento']);
          final String codEst = _normalizarId(estData['codigo']);
          final String uidEst = _normalizarId(estData['uid'] ?? estDoc.id);

          if (candidatosId.contains(estDoc.id.trim()) ||
              candidatosId.contains(docIdNorm) ||
              candidatosId.contains(docEst) ||
              candidatosId.contains(codEst) ||
              candidatosId.contains(uidEst)) {
            candidatosId.add(estDoc.id.trim());
            if (docIdNorm.isNotEmpty) candidatosId.add(docIdNorm);
            if (docEst.isNotEmpty) candidatosId.add(docEst);
            if (codEst.isNotEmpty) candidatosId.add(codEst);
            if (uidEst.isNotEmpty) candidatosId.add(uidEst);
          }
        }

        bool encontroDocAsistencia = false;
        for (final itemId in candidatosId) {
          final String id = itemId.toString();
          final DocumentReference asistRef = sesionRef
              .collection('asistencias')
              .doc(id);
          final DocumentSnapshot asistSnap = await asistRef.get();
          if (asistSnap.exists) {
            await asistRef.set({
              'estado': 'justificada',
              'metodo': 'Justificación aprobada',
              'justificacionId': justificacionId,
              'actualizadoEn': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            encontroDocAsistencia = true;
          }
        }

        if (!encontroDocAsistencia) {
          final String docDestino = docJustNorm.isNotEmpty
              ? docJustNorm
              : (uidJustNorm.isNotEmpty ? uidJustNorm : justificacionId);
          await sesionRef.collection('asistencias').doc(docDestino).set({
            'estado': 'justificada',
            'metodo': 'Justificación aprobada',
            'nombre': just['nombre'],
            'documento': docJustNorm,
            'codigo': docJustNorm,
            if (uidJustNorm.isNotEmpty) 'uid': uidJustNorm,
            if (uidJustNorm.isNotEmpty) 'uidEstudiante': uidJustNorm,
            'justificacionId': justificacionId,
            'horaRegistro': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }

        final DocumentSnapshot sesionSnap = await sesionRef.get();
        if (sesionSnap.exists) {
          final Map<String, dynamic> sData =
              sesionSnap.data() as Map<String, dynamic>;
          final Map<String, dynamic> registros = Map<String, dynamic>.from(
            sData['registrosAsistencia'] ?? {},
          );

          bool actualizoMapa = false;
          for (final itemId in candidatosId) {
            final String id = itemId.toString();
            if (registros.containsKey(id)) {
              registros[id] = 'Justificada';
              actualizoMapa = true;
            }
          }
          if (!actualizoMapa) {
            final String claveMapa = docJustNorm.isNotEmpty
                ? docJustNorm
                : justificacionId;
            registros[claveMapa] = 'Justificada';
          }

          await sesionRef.update({'registrosAsistencia': registros});
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              aprobar
                  ? 'Justificación aprobada y asistencia actualizada.'
                  : 'Justificación rechazada.',
            ),
            backgroundColor: aprobar ? _colorPrimario : const Color(0xFFCC0000),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al procesar la solicitud: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _procesandoIds.remove(claveUnica));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final List todas = _todasLasJustificaciones;

    final List justificacionesFiltradas = todas.where((item) {
      final Map<String, dynamic> just = item as Map<String, dynamic>;
      final String busqueda = _textoBusqueda.toLowerCase();
      final bool coincideBusqueda =
          just['nombre'].toString().toLowerCase().contains(busqueda) ||
          just['documento'].toString().toLowerCase().contains(busqueda);

      final bool coincideFiltro =
          _filtroActual == 'Todos' ||
          (_filtroActual == 'Pendientes' && just['estado'] == 'Pendiente') ||
          (_filtroActual == 'Aprobadas' && just['estado'] == 'Aprobada') ||
          (_filtroActual == 'Rechazadas' && just['estado'] == 'Rechazada');

      return coincideBusqueda && coincideFiltro;
    }).toList();

    final int pendientes = todas
        .where((j) => (j as Map<String, dynamic>)['estado'] == 'Pendiente')
        .length;
    final int aprobadas = todas
        .where((j) => (j as Map<String, dynamic>)['estado'] == 'Aprobada')
        .length;
    final int rechazadas = todas
        .where((j) => (j as Map<String, dynamic>)['estado'] == 'Rechazada')
        .length;

    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: _construirAppBar(),
      body: _cargando
          ? Center(child: CircularProgressIndicator(color: _colorPrimario))
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              children: [
                _construirCabeceraCurso(),
                const SizedBox(height: 20),
                _construirContadores(pendientes, aprobadas, rechazadas),
                const SizedBox(height: 20),
                _construirBarraBusqueda(),
                const SizedBox(height: 16),
                _construirFiltros(),
                const SizedBox(height: 20),
                if (justificacionesFiltradas.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        todas.isEmpty
                            ? 'Aún no hay solicitudes de justificación en este curso.'
                            : 'No hay justificaciones en esta categoría.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ),
                  )
                else
                  ...justificacionesFiltradas.map(
                    (just) => _construirTarjetaJustificacion(
                      just as Map<String, dynamic>,
                    ),
                  ),
                const SizedBox(height: 16),
                _construirBannerReglamento(),
                const SizedBox(height: 40),
              ],
            ),
    );
  }

  PreferredSizeWidget _construirAppBar() {
    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.black87),
        onPressed: () => Navigator.pop(context),
      ),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Justificaciones',
            style: TextStyle(
              color: Colors.black87,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          Text(
            'UNIVERSIDAD DE LA AMAZONIA',
            style: TextStyle(
              color: Colors.black54,
              fontSize: 10,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16.0),
          child: CircleAvatar(
            backgroundColor: _colorTarjetaClara,
            child: const Icon(Icons.school, color: Color(0xFF00382A), size: 20),
          ),
        ),
      ],
    );
  }

  Widget _construirCabeceraCurso() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withOpacity(0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.library_books_outlined,
                    size: 16,
                    color: Colors.black54,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'GESTIÓN DE AUSENCIAS',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey[600],
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _colorTarjetaClara,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Período Activo',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF3B3B6D),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            widget.nombreAsignatura,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Código: ${widget.codigo}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _construirContadores(int pendientes, int aprobadas, int rechazadas) {
    return Row(
      children: [
        Expanded(
          child: _cuadroContador(
            'Pendientes',
            pendientes.toString(),
            const Color(0xFFFFF4E5),
            const Color(0xFFE68A00),
            Icons.pending_actions,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _cuadroContador(
            'Aprobadas',
            aprobadas.toString(),
            const Color(0xFFE8F5EE),
            const Color(0xFF008040),
            Icons.check_circle_outline,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _cuadroContador(
            'Rechazadas',
            rechazadas.toString(),
            const Color(0xFFFFEAEA),
            const Color(0xFFCC0000),
            Icons.cancel_outlined,
          ),
        ),
      ],
    );
  }

  Widget _cuadroContador(
    String titulo,
    String valor,
    Color bgColor,
    Color textColor,
    IconData icono,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                titulo,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              Icon(icono, size: 14, color: textColor),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            valor,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirBarraBusqueda() {
    return TextField(
      controller: _controladorBusqueda,
      onChanged: (v) => setState(() => _textoBusqueda = v),
      decoration: InputDecoration(
        hintText: 'Buscar por estudiante o documento...',
        hintStyle: const TextStyle(color: Colors.black38, fontSize: 13),
        prefixIcon: const Icon(Icons.search, color: Colors.black45),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(30),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 0),
      ),
    );
  }

  Widget _construirFiltros() {
    const List opciones = ['Todos', 'Pendientes', 'Aprobadas', 'Rechazadas'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: opciones.map((itemOpcion) {
          final String opcion = itemOpcion.toString();
          final bool activo = _filtroActual == opcion;
          return Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: GestureDetector(
              onTap: () => setState(() => _filtroActual = opcion),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: activo ? _colorPrimario : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: activo
                      ? null
                      : Border.all(color: Colors.grey.shade300),
                ),
                child: Text(
                  opcion,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: activo ? Colors.white : Colors.black54,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _construirTarjetaJustificacion(Map<String, dynamic> just) {
    final String claveUnica = just['claveUnica'] as String;
    final bool esPendiente = just['estado'] == 'Pendiente';
    final bool estaProcesando = _procesandoIds.contains(claveUnica);
    final String archivoNombre = just['archivoNombre'] as String;
    final String comentarioDocente = just['comentarioDocente'] as String;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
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
              Expanded(
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: _colorPrimario,
                      radius: 18,
                      child: Text(
                        just['iniciales'],
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            just['nombre'],
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Doc: ${just['documento']}',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: esPendiente
                      ? const Color(0xFFFFF4E5)
                      : (just['estado'] == 'Aprobada'
                            ? const Color(0xFFE8F5EE)
                            : const Color(0xFFFFEAEA)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  just['estado'],
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: esPendiente
                        ? const Color(0xFFE68A00)
                        : (just['estado'] == 'Aprobada'
                              ? const Color(0xFF008040)
                              : const Color(0xFFCC0000)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _colorTarjetaClara,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_today,
                      size: 14,
                      color: Color(0xFF3B3B6D),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${just['fechaFalla']} • Inasistencia',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF3B3B6D),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      just['horaFalla'],
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 14,
                      color: Color(0xFF3B3B6D),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Motivo: ${just['motivoCorto']}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF3B3B6D),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'MENSAJE ENVIADO POR EL ESTUDIANTE:',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: Colors.black45,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '"${just['mensaje']}"',
            style: const TextStyle(
              fontSize: 13,
              color: Colors.black87,
              fontStyle: FontStyle.italic,
            ),
          ),
          if (archivoNombre.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.picture_as_pdf, color: Colors.red, size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          archivoNombre,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const Text(
                          'Soporte adjunto por el estudiante',
                          style: TextStyle(fontSize: 10, color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (esPendiente) ...[
            const SizedBox(height: 16),
            const Text(
              'COMENTARIOS PARA EL ESTUDIANTE (OPCIONAL)',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.bold,
                color: Colors.black45,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _obtenerControladorComentario(claveUnica),
              decoration: InputDecoration(
                hintText: 'Ej: Excusa válida según soporte presentado...',
                hintStyle: const TextStyle(fontSize: 12, color: Colors.black38),
                filled: true,
                fillColor: _colorFondo,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.all(12),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  flex: 1,
                  child: OutlinedButton.icon(
                    onPressed: estaProcesando
                        ? null
                        : () => _procesarJustificacion(just, false),
                    icon: const Icon(
                      Icons.close,
                      size: 16,
                      color: Color(0xFFCC0000),
                    ),
                    label: const Text(
                      'Rechazar',
                      style: TextStyle(color: Color(0xFFCC0000)),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFCC0000)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: estaProcesando
                        ? null
                        : () => _procesarJustificacion(just, true),
                    icon: estaProcesando
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_outline, size: 16),
                    label: Text(
                      estaProcesando
                          ? 'Procesando...'
                          : 'Aprobar Justificación',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _colorPrimario,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: just['estado'] == 'Aprobada'
                    ? const Color(0xFFE8F5EE)
                    : const Color(0xFFFFEAEA),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        just['estado'] == 'Aprobada'
                            ? Icons.check_circle
                            : Icons.cancel,
                        color: just['estado'] == 'Aprobada'
                            ? const Color(0xFF008040)
                            : const Color(0xFFCC0000),
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Justificación ${just['estado'].toString().toLowerCase()} por el docente.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: just['estado'] == 'Aprobada'
                                ? const Color(0xFF008040)
                                : const Color(0xFFCC0000),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (comentarioDocente.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Observación: $comentarioDocente',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black87,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _construirBannerReglamento() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5EE),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.gavel_rounded, color: Color(0xFF00382A), size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Reglamento Estudiantil • Acuerdo 025',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF00382A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Las justificaciones deben ser presentadas dentro de los 5 días hábiles posteriores a la inasistencia. Si un estudiante acumula el 20% de fallas, reprueba por inasistencia.',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.green.shade900,
                    height: 1.4,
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
