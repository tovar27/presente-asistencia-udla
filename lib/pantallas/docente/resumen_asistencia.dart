import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

typedef EstudianteResumen = Map<String, dynamic>;

class ResumenAsistenciaScreen extends StatefulWidget {
  final String cursoId;
  final String nombreAsignatura;
  final String salon;
  final List<EstudianteResumen> estudiantes;
  final Map<String, String> registroPrevio;
  final String sesionId;

  const ResumenAsistenciaScreen({
    super.key,
    required this.cursoId,
    required this.nombreAsignatura,
    required this.salon,
    required this.estudiantes,
    required this.registroPrevio,
    required this.sesionId,
  });

  @override
  State<ResumenAsistenciaScreen> createState() =>
      _ResumenAsistenciaScreenState();
}

class _ResumenAsistenciaScreenState extends State<ResumenAsistenciaScreen> {
  late Map<String, String> _estadoAsistencia;
  bool _isSaving = false;
  String _filtroActual = 'Todos';

  @override
  void initState() {
    super.initState();
    _estadoAsistencia = {};

    widget.registroPrevio.forEach((key, value) {
      if (value == 'Justificado') {
        _estadoAsistencia[key] = 'Excusa';
      } else {
        _estadoAsistencia[key] = value;
      }
    });

    for (final est in widget.estudiantes) {
      final String id = est['id_firebase'].toString();
      if (!_estadoAsistencia.containsKey(id)) {
        _estadoAsistencia[id] = 'Pendiente';
      }
    }
  }

  void _toqueCorto(String id) {
    setState(() {
      if (_estadoAsistencia[id] == 'Presente') {
        _estadoAsistencia[id] = 'Ausente';
      } else {
        _estadoAsistencia[id] = 'Presente';
      }
    });
  }

  void _mostrarMenuAvanzado(String id, String nombre) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF2B303A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (modalContext) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                nombre,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _botonOpcionMenu(
                    modalContext,
                    id,
                    'Presente',
                    Icons.check_circle,
                    Colors.green,
                  ),
                  _botonOpcionMenu(
                    modalContext,
                    id,
                    'Ausente',
                    Icons.cancel,
                    Colors.red,
                  ),
                  _botonOpcionMenu(
                    modalContext,
                    id,
                    'Tarde',
                    Icons.watch_later,
                    Colors.orange,
                  ),
                  _botonOpcionMenu(
                    modalContext,
                    id,
                    'Excusa',
                    Icons.assignment,
                    Colors.blueGrey.shade200,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _botonOpcionMenu(
    BuildContext modalContext,
    String id,
    String estado,
    IconData icono,
    Color color,
  ) {
    return GestureDetector(
      onTap: () {
        setState(() => _estadoAsistencia[id] = estado);
        Navigator.pop(modalContext);
      },
      child: Column(
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.18),
            child: Icon(icono, color: color),
          ),
          const SizedBox(height: 8),
          Text(
            estado,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  String _mapearEstadoFirestore(String estadoUi) {
    switch (estadoUi) {
      case 'Presente':
        return 'presente';
      case 'Tarde':
        return 'retardo';
      case 'Excusa':
      case 'Justificado':
        return 'justificado';
      default:
        return 'ausente';
    }
  }

  Future<void> _guardarYConsolidar() async {
    final int pendientes = _estadoAsistencia.values
        .where((e) => e == 'Pendiente')
        .length;

    if (pendientes > 0) {
      final bool? confirmar = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Estudiantes pendientes',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: Text(
            'Hay $pendientes estudiante(s) marcados como Pendiente. Al consolidar la asistencia se registrarán automáticamente como Ausente. ¿Deseas continuar?',
            style: const TextStyle(fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text(
                'Revisar',
                style: TextStyle(color: Colors.black54),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00382A),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text(
                'Consolidar',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );

      if (confirmar != true) return;
    }

    await _ejecutarConsolidacion();
  }

  Future<void> _ejecutarConsolidacion() async {
    setState(() => _isSaving = true);
    try {
      final firestore = FirebaseFirestore.instance;
      final DocumentReference sesionRef = firestore
          .collection('cursos')
          .doc(widget.cursoId)
          .collection('sesiones')
          .doc(widget.sesionId);
      final CollectionReference asistenciasRef = sesionRef.collection(
        'asistencias',
      );

      final QuerySnapshot existentesSnap = await asistenciasRef.get();
      final Map<String, Map<String, dynamic>> previosPorId = {};
      for (final doc in existentesSnap.docs) {
        previosPorId[doc.id.trim()] = doc.data() as Map<String, dynamic>? ?? {};
      }

      final WriteBatch batch = firestore.batch();
      final Map<String, String> registroConsolidado = {};

      int totalPresentes = 0;
      int totalAusentes = 0;
      int totalTardes = 0;
      int totalExcusas = 0;

      for (final est in widget.estudiantes) {
        final String idEstudiante = est['id_firebase'].toString().trim();
        final String nombre = est['nombre']?.toString() ?? 'Estudiante';
        final String codigo = est['codigo']?.toString() ?? '';
        final String documento = est['documento']?.toString() ?? idEstudiante;

        final String estadoActual =
            _estadoAsistencia[idEstudiante] ?? 'Pendiente';
        final String estadoFinalUi = estadoActual == 'Pendiente'
            ? 'Ausente'
            : estadoActual;

        registroConsolidado[idEstudiante] = estadoFinalUi;

        if (estadoFinalUi == 'Presente') {
          totalPresentes++;
        } else if (estadoFinalUi == 'Tarde') {
          totalTardes++;
        } else if (estadoFinalUi == 'Excusa') {
          totalExcusas++;
        } else {
          totalAusentes++;
        }

        final String estadoFirestore = _mapearEstadoFirestore(estadoFinalUi);
        final Map<String, dynamic>? previo = previosPorId[idEstudiante];
        final String estadoPrevioFirestore = (previo?['estado'] ?? '')
            .toString()
            .trim()
            .toLowerCase();

        final bool conservarMarcaPrevia =
            previo != null && estadoPrevioFirestore == estadoFirestore;

        final Map<String, dynamic> payloadAsistencia = {
          'nombre': nombre,
          'codigo': codigo,
          'documento': documento,
          'estado': estadoFirestore,
        };

        if (!conservarMarcaPrevia) {
          payloadAsistencia['horaRegistro'] = FieldValue.serverTimestamp();
          payloadAsistencia['metodo'] = 'lista_manual';
        }

        batch.set(
          asistenciasRef.doc(idEstudiante),
          payloadAsistencia,
          SetOptions(merge: true),
        );
      }

      batch.set(sesionRef, {
        'registrosAsistencia': registroConsolidado,
        'totalPresentes': totalPresentes,
        'totalAusentes': totalAusentes,
        'totalRetardos': totalTardes,
        'totalTardes': totalTardes,
        'totalJustificados': totalExcusas,
        'totalMatriculados': widget.estudiantes.length,
        'estado': 'finalizada',
        'horaCierreReal': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await batch.commit();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('¡Asistencia consolidada con éxito!'),
          backgroundColor: Color(0xFF00382A),
        ),
      );

      Navigator.popUntil(context, (route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al guardar: $e'),
          backgroundColor: const Color(0xFFB3261E),
        ),
      );
      setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final int presentes = _estadoAsistencia.values
        .where((e) => e == 'Presente')
        .length;
    final int ausentes = _estadoAsistencia.values
        .where((e) => e == 'Ausente')
        .length;
    final int tardes = _estadoAsistencia.values
        .where((e) => e == 'Tarde')
        .length;
    final int excusas = _estadoAsistencia.values
        .where((e) => e == 'Excusa')
        .length;
    final int pendientes = _estadoAsistencia.values
        .where((e) => e == 'Pendiente')
        .length;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Docente – Lista Manual (Resumen)',
              style: TextStyle(
                color: Colors.black,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${widget.nombreAsignatura} - ${widget.salon}',
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ),
      ),
      body: _isSaving
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF00382A)),
            )
          : Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(
                                        Icons.check_circle_outline,
                                        color: Color(0xFF00382A),
                                        size: 14,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Fase de Lista Manual',
                                        style: TextStyle(
                                          color: Color(0xFF00382A),
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  const Text(
                                    'Resumen de Asistencia',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0C1D36),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${widget.nombreAsignatura} • ${widget.salon} • ${widget.estudiantes.length} matriculados',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.black54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            const CircleAvatar(
                              radius: 20,
                              backgroundColor: Color(0xFFBCECD4),
                              child: Icon(
                                Icons.people,
                                color: Color(0xFF00382A),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            _statBox(
                              'Presentes',
                              presentes,
                              const Color(0xFFE8F5EE),
                              Colors.green,
                              Icons.check_circle_outline,
                            ),
                            const SizedBox(width: 8),
                            _statBox(
                              'Ausentes',
                              ausentes,
                              const Color(0xFFFFEAEA),
                              Colors.red,
                              Icons.cancel_outlined,
                            ),
                            const SizedBox(width: 8),
                            _statBox(
                              'Tardes',
                              tardes,
                              const Color(0xFFFFF4E5),
                              Colors.orange,
                              Icons.watch_later_outlined,
                            ),
                            const SizedBox(width: 8),
                            _statBox(
                              'Pendiente',
                              pendientes,
                              const Color(0xFFF0F0FF),
                              Colors.deepPurple,
                              Icons.info_outline,
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F4FA),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.touch_app,
                                size: 20,
                                color: Color(0xFF2B5B84),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Toque corto: Alterna P ⇄ A • Toque largo: Menú avanzado',
                                  style: TextStyle(
                                    color: Color(0xFF2B5B84),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _filtroChip(
                                'Todos',
                                widget.estudiantes.length,
                                isSelected: _filtroActual == 'Todos',
                              ),
                              const SizedBox(width: 8),
                              _filtroChip(
                                'Presentes',
                                presentes,
                                colorNumero: Colors.green,
                                isSelected: _filtroActual == 'Presentes',
                              ),
                              const SizedBox(width: 8),
                              _filtroChip(
                                'Ausentes',
                                ausentes,
                                colorNumero: Colors.red,
                                isSelected: _filtroActual == 'Ausentes',
                              ),
                              const SizedBox(width: 8),
                              _filtroChip(
                                'Tardes',
                                tardes,
                                colorNumero: Colors.orange,
                                isSelected: _filtroActual == 'Tardes',
                              ),
                              const SizedBox(width: 8),
                              _filtroChip(
                                'Excusas',
                                excusas,
                                colorNumero: Colors.blueGrey,
                                isSelected: _filtroActual == 'Excusas',
                              ),
                              const SizedBox(width: 8),
                              _filtroChip(
                                'Pendientes',
                                pendientes,
                                colorNumero: Colors.deepPurple,
                                isSelected: _filtroActual == 'Pendientes',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Distribución de Asistencia Rápida',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Builder(
                          builder: (context) {
                            final List<EstudianteResumen> estudiantesFiltrados =
                                widget.estudiantes.where((est) {
                                  if (_filtroActual == 'Todos') return true;
                                  final String estado =
                                      _estadoAsistencia[est['id_firebase']] ??
                                      'Pendiente';
                                  if (_filtroActual == 'Presentes' &&
                                      estado == 'Presente') {
                                    return true;
                                  }
                                  if (_filtroActual == 'Ausentes' &&
                                      estado == 'Ausente') {
                                    return true;
                                  }
                                  if (_filtroActual == 'Tardes' &&
                                      estado == 'Tarde') {
                                    return true;
                                  }
                                  if (_filtroActual == 'Excusas' &&
                                      estado == 'Excusa') {
                                    return true;
                                  }
                                  if (_filtroActual == 'Pendientes' &&
                                      estado == 'Pendiente') {
                                    return true;
                                  }
                                  return false;
                                }).toList();

                            if (estudiantesFiltrados.isEmpty) {
                              return const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(30.0),
                                  child: Text(
                                    'No hay estudiantes en esta categoría',
                                    style: TextStyle(color: Colors.black54),
                                  ),
                                ),
                              );
                            }

                            return GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 5,
                                    childAspectRatio: 0.75,
                                    crossAxisSpacing: 10,
                                    mainAxisSpacing: 10,
                                  ),
                              itemCount: estudiantesFiltrados.length,
                              itemBuilder: (context, index) {
                                final est = estudiantesFiltrados[index];
                                final String id = est['id_firebase'].toString();
                                final String estado =
                                    _estadoAsistencia[id] ?? 'Pendiente';

                                final String primerNombre = est['nombre']
                                    .toString()
                                    .split(' ')[0];

                                return GestureDetector(
                                  onTap: () => _toqueCorto(id),
                                  onLongPress: () => _mostrarMenuAvanzado(
                                    id,
                                    est['nombre'].toString(),
                                  ),
                                  child: Column(
                                    children: [
                                      Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          CircleAvatar(
                                            radius: 24,
                                            backgroundColor: _getColorFondo(
                                              estado,
                                            ),
                                            child: Text(
                                              est['iniciales'].toString(),
                                              style: TextStyle(
                                                color: _getColorTexto(estado),
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            bottom: -2,
                                            right: -2,
                                            child: CircleAvatar(
                                              radius: 10,
                                              backgroundColor: Colors.white,
                                              child: Icon(
                                                _getIcono(estado),
                                                size: 14,
                                                color: _getColorIcono(estado),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        primerNombre,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
                        const SizedBox(height: 36),
                        const Text(
                          'Convenciones de Asistencia',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Color(0xFF0C1D36),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F7FC),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Column(
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    color: Colors.green,
                                    size: 12,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Presente a tiempo',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF2B5B84),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.circle,
                                    color: Colors.red,
                                    size: 12,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Ausente (Falla)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF2B5B84),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    color: Colors.orange,
                                    size: 12,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Retardo / Tarde',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF2B5B84),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.circle,
                                    color: Colors.deepPurple,
                                    size: 12,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Pendiente de marcar',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF2B5B84),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 12),
                              Divider(color: Colors.black12, height: 1),
                              SizedBox(height: 12),
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 8,
                                    backgroundColor: Color(0xFF384358),
                                    child: Icon(
                                      Icons.description,
                                      color: Colors.white,
                                      size: 10,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Excusa médica / justificación aprobada',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF2B5B84),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 10,
                        offset: const Offset(0, -5),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF00382A),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _guardarYConsolidar,
                          child: const Text(
                            'Guardar y Consolidar Asistencia',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton.icon(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.style,
                          color: Colors.black54,
                          size: 18,
                        ),
                        label: const Text(
                          'Volver a modo tarjetas',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _statBox(
    String label,
    int count,
    Color bgColor,
    Color textColor,
    IconData icon,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 14, color: textColor),
                const SizedBox(width: 4),
                Text(
                  '$count',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(color: textColor, fontSize: 10)),
          ],
        ),
      ),
    );
  }

  Color _getColorFondo(String estado) {
    switch (estado) {
      case 'Presente':
        return const Color(0xFFE8F5EE);
      case 'Ausente':
        return const Color(0xFFFFEAEA);
      case 'Tarde':
        return const Color(0xFFFFF4E5);
      case 'Excusa':
        return Colors.grey.shade200;
      default:
        return const Color(0xFFF0F0FF);
    }
  }

  Color _getColorTexto(String estado) {
    switch (estado) {
      case 'Presente':
        return Colors.green;
      case 'Ausente':
        return Colors.red;
      case 'Tarde':
        return Colors.orange;
      case 'Excusa':
        return Colors.grey.shade600;
      default:
        return Colors.deepPurple;
    }
  }

  IconData _getIcono(String estado) {
    switch (estado) {
      case 'Presente':
        return Icons.check_circle;
      case 'Ausente':
        return Icons.cancel;
      case 'Tarde':
        return Icons.watch_later;
      case 'Excusa':
        return Icons.assignment;
      default:
        return Icons.help;
    }
  }

  Color _getColorIcono(String estado) {
    return _getColorTexto(estado);
  }

  Widget _filtroChip(
    String texto,
    int cantidad, {
    Color? colorNumero,
    required bool isSelected,
  }) {
    return GestureDetector(
      onTap: () {
        setState(() {
          _filtroActual = texto;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF00382A) : const Color(0xFFF0F4FA),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Text(
              texto,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.black87,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              cantidad.toString(),
              style: TextStyle(
                color: isSelected
                    ? Colors.white70
                    : (colorNumero ?? Colors.black54),
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
