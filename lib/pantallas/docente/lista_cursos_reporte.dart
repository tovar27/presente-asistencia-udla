// Pantalla de consulta de reportes y excusas por curso: muestra los cursos del docente
// en tiempo real, permite buscar por materia o grupo, contabiliza las justificaciones pendientes
// en cada sesión y da acceso directo al reporte semestral o a la revisión de excusas.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'reporte_curso.dart';
import 'revisar_justificaciones.dart';

typedef JsonMap = Map<String, dynamic>;

class ListaCursosReporte extends StatefulWidget {
  const ListaCursosReporte({super.key});

  @override
  State<ListaCursosReporte> createState() => _ListaCursosReporteState();
}

class _ListaCursosReporteState extends State<ListaCursosReporte> {
  final TextEditingController _controladorBusqueda = TextEditingController();
  String _textoBusqueda = "";

  final Color _colorPrimario = const Color(0xFF00382A);
  final Color _colorFondo = const Color(0xFFF9F9FF);
  final Color _colorTarjetaClara = const Color(0xFFEEF0FF);

  // Flujo en tiempo real con los cursos asignados al docente autenticado
  Stream<QuerySnapshot<JsonMap>>? _streamCursos;

  @override
  void initState() {
    super.initState();
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario != null) {
      _streamCursos = FirebaseFirestore.instance
          .collection('cursos')
          .where('docenteUid', isEqualTo: usuario.uid)
          .snapshots();
    }
  }

  @override
  void dispose() {
    _controladorBusqueda.dispose();
    super.dispose();
  }

  // Dibuja la lista de cursos filtrada por búsqueda y muestra un aviso si no hay resultados
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colorFondo,
      appBar: _construirAppBar(),
      body: _streamCursos == null
          ? const Center(child: Text('Sin sesión activa'))
          : StreamBuilder<QuerySnapshot<JsonMap>>(
              stream: _streamCursos,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: CircularProgressIndicator(color: _colorPrimario),
                  );
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(
                    child: Text(
                      'No hay cursos registrados.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  );
                }

                final todosLosCursos = snapshot.data!.docs;

                final cursosFiltrados = todosLosCursos.where((doc) {
                  final JsonMap data = doc.data();
                  final nombre = (data['nombreAsignatura'] ?? '')
                      .toString()
                      .toLowerCase();
                  final grupo = (data['grupo'] ?? '').toString().toLowerCase();
                  final busqueda = _textoBusqueda.toLowerCase();

                  return nombre.contains(busqueda) || grupo.contains(busqueda);
                }).toList();

                return ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  children: [
                    _construirCabecera(todosLosCursos.length),
                    const SizedBox(height: 20),
                    _construirBarraBusqueda(),
                    const SizedBox(height: 24),
                    if (cursosFiltrados.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 40),
                        child: Center(
                          child: Text(
                            'No se encontraron cursos',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                      )
                    else
                      ...cursosFiltrados.map(
                        (curso) => _TarjetaCursoReporteItem(
                          key: ValueKey(curso.id),
                          doc: curso,
                          colorPrimario: _colorPrimario,
                          colorTarjetaClara: _colorTarjetaClara,
                        ),
                      ),
                    const SizedBox(height: 40),
                  ],
                );
              },
            ),
    );
  }

  PreferredSizeWidget _construirAppBar() {
    return AppBar(
      backgroundColor: _colorFondo,
      elevation: 0,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _colorPrimario,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.hourglass_top,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'UNIAMAZONIA',
                style: TextStyle(
                  color: Colors.black54,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                  letterSpacing: 0.5,
                ),
              ),
              Text(
                'Reportes y Excusas',
                style: TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ],
          ),
        ],
      ),
      actions: const [
        Padding(
          padding: EdgeInsets.only(right: 16.0),
          child: CircleAvatar(
            backgroundColor: Colors.transparent,
            backgroundImage: AssetImage('recursos/imagenes/logo_presente.png'),
            radius: 18,
          ),
        ),
      ],
    );
  }

  // Encabezado con el botón de retroceso y la tarjeta de resumen de cursos registrados
  Widget _construirCabecera(int totalCursos) {
    final bool puedeVolver = Navigator.canPop(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (puedeVolver) ...[
              InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(20),
                child: const Padding(
                  padding: EdgeInsets.all(4.0),
                  child: Icon(
                    Icons.arrow_back,
                    color: Colors.black87,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            const Text(
              'Mis Cursos',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.only(left: puedeVolver ? 36.0 : 0.0, top: 4),
          child: const Text(
            'Consulta reportes de asistencia o revisa justificaciones pendientes',
            style: TextStyle(color: Colors.black54, fontSize: 13),
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _colorTarjetaClara,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _colorPrimario,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.bar_chart, color: Colors.white),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'RESUMEN SEMESTRAL',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF5C5C96),
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$totalCursos Cursos registrados',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _construirBarraBusqueda() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: _controladorBusqueda,
        onChanged: (valor) {
          setState(() {
            _textoBusqueda = valor;
          });
        },
        decoration: InputDecoration(
          hintText: 'Buscar por materia o grupo...',
          hintStyle: const TextStyle(color: Colors.black38, fontSize: 14),
          prefixIcon: const Icon(Icons.search, color: Colors.black45),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 16),
        ),
      ),
    );
  }
}

// Tarjeta de cada curso que escucha en tiempo real las excusas pendientes en todas sus sesiones
class _TarjetaCursoReporteItem extends StatefulWidget {
  final DocumentSnapshot<JsonMap> doc;
  final Color colorPrimario;
  final Color colorTarjetaClara;

  const _TarjetaCursoReporteItem({
    super.key,
    required this.doc,
    required this.colorPrimario,
    required this.colorTarjetaClara,
  });

  @override
  State<_TarjetaCursoReporteItem> createState() =>
      _TarjetaCursoReporteItemState();
}

class _TarjetaCursoReporteItemState extends State<_TarjetaCursoReporteItem> {
  StreamSubscription<QuerySnapshot<JsonMap>>? _subSesiones;
  final Map<String, StreamSubscription<QuerySnapshot<JsonMap>>>
  _subsJustificaciones = {};
  final Map<String, int> _pendientesPorSesion = {};

  int get _totalPendientes =>
      _pendientesPorSesion.values.fold(0, (acc, item) => acc + item);

  @override
  void initState() {
    super.initState();
    _escucharPendientes();
  }

  // Si cambia el curso asignado a la tarjeta, reinicia los oyentes de sesiones y excusas
  @override
  void didUpdateWidget(covariant _TarjetaCursoReporteItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.doc.id != widget.doc.id) {
      _cancelarSuscripciones();
      _pendientesPorSesion.clear();
      _escucharPendientes();
    }
  }

  @override
  void dispose() {
    _cancelarSuscripciones();
    super.dispose();
  }

  void _cancelarSuscripciones() {
    _subSesiones?.cancel();
    for (final sub in _subsJustificaciones.values) {
      sub.cancel();
    }
    _subsJustificaciones.clear();
  }

  // Vigila las sesiones del curso y cuenta cuántas justificaciones están en estado 'pendiente'
  void _escucharPendientes() {
    _subSesiones = FirebaseFirestore.instance
        .collection('cursos')
        .doc(widget.doc.id)
        .collection('sesiones')
        .snapshots()
        .listen((sesionesSnap) {
          final Set<String> idsActivos = sesionesSnap.docs
              .map((d) => d.id)
              .toSet();

          final List<String> idsObsoletos = _subsJustificaciones.keys
              .where((id) => !idsActivos.contains(id))
              .toList();
          for (final id in idsObsoletos) {
            _subsJustificaciones[id]?.cancel();
            _subsJustificaciones.remove(id);
            _pendientesPorSesion.remove(id);
          }

          for (final sesionDoc in sesionesSnap.docs) {
            final String sesionId = sesionDoc.id;
            if (!_subsJustificaciones.containsKey(sesionId)) {
              _subsJustificaciones[sesionId] = sesionDoc.reference
                  .collection('justificaciones')
                  .snapshots()
                  .listen((justSnap) {
                    int contPendientes = 0;
                    for (final jDoc in justSnap.docs) {
                      final JsonMap jData = jDoc.data();
                      final String estado = (jData['estado'] ?? 'pendiente')
                          .toString()
                          .toLowerCase()
                          .trim();
                      if (estado == 'pendiente') {
                        contPendientes++;
                      }
                    }

                    if (mounted) {
                      setState(() {
                        _pendientesPorSesion[sesionId] = contPendientes;
                      });
                    }
                  });
            }
          }

          if (mounted) {
            setState(() {});
          }
        });
  }

  // Dibuja la información del curso, la insignia de excusas pendientes y los botones para abrir reporte o excusas
  @override
  Widget build(BuildContext context) {
    final JsonMap data = widget.doc.data() ?? {};
    final cursoId = widget.doc.id;
    final titulo = (data['nombreAsignatura'] ?? 'Asignatura').toString();
    final grupo = (data['grupo'] ?? 'Grupo A').toString();
    final aula = (data['salon'] ?? 'Sin asignar').toString();
    final horario = (data['horario'] ?? 'Sin horario').toString();
    final int pendientes = _totalPendientes;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 15,
            offset: const Offset(0, 5),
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
                child: Text(
                  grupo,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.black54,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (pendientes > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF4E5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.pending_actions,
                        size: 12,
                        color: Color(0xFFE68A00),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        pendientes == 1 ? '1 excusa' : '$pendientes excusas',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFE68A00),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            titulo,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.door_front_door_outlined,
                size: 16,
                color: Colors.black54,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  aula,
                  style: const TextStyle(fontSize: 13, color: Colors.black54),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(
                Icons.access_time_outlined,
                size: 16,
                color: Colors.black54,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  horario,
                  style: const TextStyle(fontSize: 13, color: Colors.black54),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => ReporteCursoScreen(
                          cursoId: cursoId,
                          nombreAsignatura: titulo,
                        ),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: widget.colorTarjetaClara,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.insights_outlined,
                          size: 16,
                          color: Color(0xFF3B3B6D),
                        ),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Ver reporte',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF3B3B6D),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => RevisarJustificacionesScreen(
                          cursoId: cursoId,
                          nombreAsignatura: titulo,
                          codigo: (data['codigo'] ?? '').toString(),
                        ),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5EE),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.fact_check_outlined,
                          size: 16,
                          color: widget.colorPrimario,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            pendientes > 0
                                ? 'Excusas ($pendientes)'
                                : 'Excusas',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: widget.colorPrimario,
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
        ],
      ),
    );
  }
}
