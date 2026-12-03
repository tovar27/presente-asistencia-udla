// Pantalla de reporte semestral de un curso: calcula las horas asistidas e inasistencias
// de cada estudiante sobre las sesiones ya finalizadas, evalúa la regla del 80% de permanencia
// (Cumple, Riesgo o Reprobada) y permite exportar el listado completo a un archivo Excel (.xlsx).
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' hide TextSpan, Border;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

typedef JsonMap = Map<String, dynamic>;

class ReporteCursoScreen extends StatefulWidget {
  final String cursoId;
  final String nombreAsignatura;

  const ReporteCursoScreen({
    super.key,
    required this.cursoId,
    required this.nombreAsignatura,
  });

  @override
  State<ReporteCursoScreen> createState() => _ReporteCursoScreenState();
}

class _ReporteCursoScreenState extends State<ReporteCursoScreen> {
  final TextEditingController _controladorBusqueda = TextEditingController();

  List<JsonMap> _todosLosEstudiantes = [];
  List<JsonMap> _estudiantesFiltrados = [];

  // Variables con los totales y promedios generales del curso
  bool _cargando = true;
  int _totalHorasCurso = 36;
  int _totalMatriculados = 0;
  double _promedioGeneral = 0.0;
  int _cumplen = 0;
  int _enRiesgo = 0;
  int _reprobados = 0;

  @override
  void initState() {
    super.initState();
    _cargarDatosDesdeFirebase();
  }

  @override
  void dispose() {
    _controladorBusqueda.dispose();
    super.dispose();
  }

  // Limpia espacios y quita decimales ".0" para comparar documentos e identificadores sin fallos
  String _normalizarId(dynamic valor) {
    final String limpio = (valor ?? '').toString().trim();
    if (limpio.isEmpty) return '';
    return limpio.replaceAll(RegExp(r'\.0+$'), '');
  }

  // Determina cuántas horas dura cada clase del curso (desde el campo guardado o desde el texto del horario)
  int _obtenerHorasPorSesionCurso(JsonMap? cursoData) {
    if (cursoData == null) return 2;
    final dynamic horasRaw = cursoData['horasPorSesion'];
    if (horasRaw is num && horasRaw > 0) {
      return horasRaw.toInt();
    }
    if (horasRaw is String) {
      final int? parsed = int.tryParse(horasRaw.trim());
      if (parsed != null && parsed > 0) return parsed;
    }
    final String horario = (cursoData['horario'] ?? '')
        .toString()
        .toLowerCase();
    final RegExpMatch? match = RegExp(r'\((\d+)\s*h').firstMatch(horario);
    if (match != null) {
      final int? horasHorario = int.tryParse(match.group(1) ?? '');
      if (horasHorario != null && horasHorario > 0) return horasHorario;
    }
    return 2;
  }

  // Crea un archivo Excel con los resultados de todos los estudiantes y abre el menú para compartirlo
  Future<void> _exportarAExcel() async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Generando reporte Excel...'),
          backgroundColor: Color(0xFF00382A),
        ),
      );

      final excel = Excel.createExcel();
      final Sheet sheet = excel['Reporte de Asistencia'];
      excel.setDefaultSheet('Reporte de Asistencia');

      sheet.appendRow([
        TextCellValue('Nombre Completo'),
        TextCellValue('ID / Documento'),
        TextCellValue('Estado'),
        TextCellValue('Horas'),
        TextCellValue('Porcentaje'),
      ]);

      for (final JsonMap est in _todosLosEstudiantes) {
        sheet.appendRow([
          TextCellValue(est['nombre'].toString()),
          TextCellValue(est['id'].toString()),
          TextCellValue(est['estado'].toString()),
          TextCellValue(est['horas'].toString()),
          TextCellValue(est['porcentaje'].toString()),
        ]);
      }

      final fileBytes = excel.save();
      if (fileBytes == null) return;

      final directory = await getTemporaryDirectory();
      final String nombreArchivo = widget.nombreAsignatura.replaceAll(
        RegExp(r'[^a-zA-Z0-9]'),
        '_',
      );
      final filePath = '${directory.path}/Reporte_$nombreArchivo.xlsx';

      final File file = File(filePath);
      await file.writeAsBytes(fileBytes);

      if (mounted) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(filePath)],
            text:
                'Reporte Semestral de Asistencia - ${widget.nombreAsignatura}',
          ),
        );
      }
    } catch (e) {
      debugPrint('Error exportando Excel: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Hubo un error al generar el archivo.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // Consulta el curso, sus estudiantes y sus sesiones finalizadas para calcular porcentajes y estados
  Future<void> _cargarDatosDesdeFirebase() async {
    if (mounted) {
      setState(() => _cargando = true);
    }

    try {
      final firestore = FirebaseFirestore.instance;
      final cursoRef = firestore.collection('cursos').doc(widget.cursoId);

      // 1. Obtener configuración del curso (intensidad horaria y horas por sesión)
      final cursoDoc = await cursoRef.get();
      int totalHorasCurso = 36;
      final JsonMap? cursoData = cursoDoc.data();
      if (cursoDoc.exists && cursoData != null) {
        final dynamic intensidad = cursoData['intensidadHoras'];
        if (intensidad is num && intensidad > 0) {
          totalHorasCurso = intensidad.toInt();
        }
      }
      final int horasPorSesionCurso = _obtenerHorasPorSesionCurso(cursoData);

      // 2. Obtener estudiantes matriculados y sesiones del curso
      final resultadosBase = await Future.wait([
        cursoRef.collection('estudiantes').get(),
        cursoRef.collection('sesiones').get(),
      ]);

      final estudiantesSnap = resultadosBase[0];
      final sesionesSnap = resultadosBase[1];

      // 3. Filtrar únicamente sesiones ya finalizadas (excluye activas, pausadas o abiertas)
      final List<QueryDocumentSnapshot<JsonMap>> docsSesionesValidas = [];
      for (final sesionDoc in sesionesSnap.docs) {
        final JsonMap sesionData = sesionDoc.data();
        final String estadoSesion = (sesionData['estado'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final bool noFinalizada =
            estadoSesion == 'activa' ||
            estadoSesion == 'en_curso' ||
            estadoSesion == 'pausado' ||
            estadoSesion == 'abierta' ||
            sesionData['activa'] == true;

        if (!noFinalizada) {
          docsSesionesValidas.add(sesionDoc);
        }
      }

      // 4. Pre-cargar asistencias de cada sesión finalizada en paralelo
      final List<QuerySnapshot<JsonMap>> snapshotsAsistencias =
          await Future.wait(
            docsSesionesValidas.map(
              (doc) => doc.reference.collection('asistencias').get(),
            ),
          );

      final List<_InfoSesionProcesada> sesionesEvaluables = [];

      // Unifica los estados de asistencia de cada clase buscando tanto en el mapa resumen como en la subcolección
      for (int i = 0; i < docsSesionesValidas.length; i++) {
        final sesionDoc = docsSesionesValidas[i];
        final JsonMap sesionData = sesionDoc.data();
        final asistenciasSnap = snapshotsAsistencias[i];

        final int duracionHoras =
            (sesionData['duracionHoras'] is num &&
                (sesionData['duracionHoras'] as num) > 0)
            ? (sesionData['duracionHoras'] as num).toInt()
            : horasPorSesionCurso;

        final Map<String, String> estadosPorId = {};

        final dynamic rawRegistros = sesionData['registrosAsistencia'];
        if (rawRegistros is Map) {
          rawRegistros.forEach((key, value) {
            final String kRaw = key.toString().trim();
            final String kNorm = _normalizarId(key);
            final String v = (value ?? '').toString().toLowerCase().trim();
            if (v.isNotEmpty) {
              if (kRaw.isNotEmpty) estadosPorId[kRaw] = v;
              if (kNorm.isNotEmpty) estadosPorId[kNorm] = v;
            }
          });
        }

        for (final asistDoc in asistenciasSnap.docs) {
          final JsonMap aData = asistDoc.data();
          final String estadoAsist = (aData['estado'] ?? '')
              .toString()
              .toLowerCase()
              .trim();

          if (estadoAsist.isEmpty) continue;

          final List<String> claves = [
            asistDoc.id.trim(),
            _normalizarId(asistDoc.id),
            (aData['documento'] ?? '').toString().trim(),
            _normalizarId(aData['documento']),
            (aData['codigo'] ?? '').toString().trim(),
            _normalizarId(aData['codigo']),
            (aData['uidEstudiante'] ?? '').toString().trim(),
            (aData['uid'] ?? '').toString().trim(),
          ];

          for (final String k in claves) {
            if (k.isNotEmpty) {
              estadosPorId[k] = estadoAsist;
            }
          }
        }

        sesionesEvaluables.add(
          _InfoSesionProcesada(
            duracionHoras: duracionHoras,
            estadosPorId: estadosPorId,
          ),
        );
      }

      final List<JsonMap> listaTemporal = [];
      // El reglamento permite máximo el 20% de fallas sobre el total de horas del semestre
      final double maxFallasPermitidas = totalHorasCurso * 0.2;

      double sumaPorcentajes = 0.0;
      int contCumplen = 0;
      int contRiesgo = 0;
      int contReprobados = 0;

      // 5. Calcular horas y estado reglamentario de cada estudiante
      for (final estDoc in estudiantesSnap.docs) {
        final JsonMap data = estDoc.data();
        final String nombre =
            (data['nombreCompleto'] ?? data['nombre'] ?? 'Sin nombre')
                .toString()
                .trim();

        final String rawDocId = estDoc.id.trim();
        final String docIdNorm = _normalizarId(rawDocId);
        final String rawDocumento = (data['documento'] ?? '').toString().trim();
        final String documento = _normalizarId(rawDocumento);
        final String rawCodigo = (data['codigo'] ?? '').toString().trim();
        final String codigo = _normalizarId(rawCodigo);
        final String uid = _normalizarId(data['uid']);

        final String idVisible = documento.isNotEmpty
            ? documento
            : (codigo.isNotEmpty ? codigo : docIdNorm);

        final Set<String> candidatosId = {};
        for (final posible in [
          rawDocId,
          docIdNorm,
          rawDocumento,
          documento,
          rawCodigo,
          codigo,
          uid,
        ]) {
          if (posible.isNotEmpty) {
            candidatosId.add(posible);
          }
        }

        int fallasHoras = 0;

        for (final _InfoSesionProcesada sesion in sesionesEvaluables) {
          String? estadoEnClase;
          for (final String id in candidatosId) {
            if (sesion.estadosPorId.containsKey(id)) {
              estadoEnClase = sesion.estadosPorId[id];
              break;
            }
          }

          // Cuenta como asistida si estuvo presente, llegó tarde o tiene justificación aprobada
          final bool asistioOJustifico =
              estadoEnClase == 'presente' ||
              estadoEnClase == 'retardo' ||
              estadoEnClase == 'tarde' ||
              estadoEnClase == 'tardanza' ||
              estadoEnClase == 'justificada' ||
              estadoEnClase == 'justificado';

          if (!asistioOJustifico) {
            fallasHoras += sesion.duracionHoras;
          }
        }

        final int horasAsistidas = (totalHorasCurso - fallasHoras).clamp(
          0,
          totalHorasCurso,
        );
        final double porcentaje = totalHorasCurso > 0
            ? (horasAsistidas / totalHorasCurso) * 100.0
            : 100.0;
        sumaPorcentajes += porcentaje;

        String estado;
        Color colorEstado;
        String textoProgreso;

        // Clasifica al estudiante según sus horas perdidas: Reprobada (>20%), Riesgo (cerca del límite) o Cumple
        if (fallasHoras > maxFallasPermitidas) {
          estado = 'Reprobada';
          colorEstado = Colors.red;
          textoProgreso = 'Reprobada por inasistencia:';
          contReprobados++;
        } else if (fallasHoras > 0 &&
            fallasHoras >= (maxFallasPermitidas - 2)) {
          final int margenRestante = (maxFallasPermitidas.floor() - fallasHoras)
              .clamp(0, totalHorasCurso);
          estado = 'Riesgo';
          colorEstado = Colors.orange.shade700;
          textoProgreso = margenRestante == 0
              ? 'Al límite del 80%:'
              : 'Margen de $margenRestante hr para 80%:';
          contRiesgo++;
        } else {
          estado = 'Cumple';
          colorEstado = Colors.green;
          textoProgreso = 'Registro presencial:';
          contCumplen++;
        }

        listaTemporal.add({
          'nombre': nombre,
          'id': idVisible,
          'estado': estado,
          'textoProgreso': textoProgreso,
          'horas': '$horasAsistidas/$totalHorasCurso horas',
          'porcentaje': '(${porcentaje.toStringAsFixed(1)}%)',
          'colorEstado': colorEstado,
        });
      }

      if (mounted) {
        setState(() {
          _totalHorasCurso = totalHorasCurso;
          _todosLosEstudiantes = listaTemporal;
          _aplicarFiltroLocal(_controladorBusqueda.text);
          _totalMatriculados = _todosLosEstudiantes.length;
          _cumplen = contCumplen;
          _enRiesgo = contRiesgo;
          _reprobados = contReprobados;
          _promedioGeneral = _totalMatriculados > 0
              ? (sumaPorcentajes / _totalMatriculados)
              : 0.0;
          _cargando = false;
        });
      }
    } catch (e) {
      debugPrint('Error cargando datos de asistencia: $e');
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  void _aplicarFiltroLocal(String texto) {
    if (texto.trim().isEmpty) {
      _estudiantesFiltrados = List.from(_todosLosEstudiantes);
    } else {
      final busquedaLower = texto.toLowerCase();
      _estudiantesFiltrados = _todosLosEstudiantes.where((JsonMap est) {
        final nombreLower = est['nombre'].toString().toLowerCase();
        final idLower = est['id'].toString().toLowerCase();
        return nombreLower.contains(busquedaLower) ||
            idLower.contains(busquedaLower);
      }).toList();
    }
  }

  void _filtrarEstudiantes(String texto) {
    setState(() {
      _aplicarFiltroLocal(texto);
    });
  }

  // Dibuja el resumen del curso, la gráfica circular del promedio, el botón de Excel y la lista de alumnos
  @override
  Widget build(BuildContext context) {
    final int horasMinimasRequeridas = (_totalHorasCurso * 0.8).ceil();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Presente',
              style: TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            Text(
              'Universidad de la Amazonia',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.black87),
            tooltip: 'Actualizar métricas',
            onPressed: _cargarDatosDesdeFirebase,
          ),
          const Padding(
            padding: EdgeInsets.only(right: 16.0),
            child: CircleAvatar(
              backgroundColor: Colors.transparent,
              backgroundImage: AssetImage(
                'recursos/imagenes/logo_presente.png',
              ),
              radius: 18,
            ),
          ),
        ],
      ),
      body: _cargando
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF00382A)),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00382A),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'INGENIERÍA DE SISTEMAS',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.nombreAsignatura,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            const Icon(
                              Icons.access_time,
                              color: Colors.white70,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '$_totalHorasCurso horas\nsemestrales',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(width: 24),
                            const Icon(
                              Icons.people_outline,
                              color: Colors.white70,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '$_totalMatriculados estudiantes\nmatriculados',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Métricas Globales de Asistencia',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Icon(Icons.insights, color: Colors.black54),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            SizedBox(
                              width: 100,
                              height: 100,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox(
                                    width: 100,
                                    height: 100,
                                    child: CircularProgressIndicator(
                                      value: (_promedioGeneral / 100.0).clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      strokeWidth: 10,
                                      backgroundColor: Colors.grey.shade200,
                                      color: const Color(0xFF00382A),
                                    ),
                                  ),
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '${_promedioGeneral.toStringAsFixed(1)}%',
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const Text(
                                        'Promedio',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Colors.black54,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 24),
                            Expanded(
                              child: Column(
                                children: [
                                  _construirFilaLeyenda(
                                    'Cumplen regla 80%',
                                    '$_cumplen',
                                    const Color(0xFF00382A),
                                  ),
                                  const SizedBox(height: 10),
                                  _construirFilaLeyenda(
                                    'En riesgo preventivo',
                                    '$_enRiesgo',
                                    Colors.orange.shade700,
                                  ),
                                  const SizedBox(height: 10),
                                  _construirFilaLeyenda(
                                    'Reprobando por fallas',
                                    '$_reprobados',
                                    Colors.red,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F4FA),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.verified_user_outlined,
                                color: Color(0xFF2B5B84),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Requisito de permanencia',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: Color(0xFF2B5B84),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Mínimo 80% de asistencia presencial sobre $_totalHorasCurso horas totales ($horasMinimasRequeridas horas mínimas obligatorias).',
                                      style: const TextStyle(
                                        fontSize: 11,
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
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _exportarAExcel,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00382A),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(
                        Icons.download,
                        color: Colors.white,
                        size: 20,
                      ),
                      label: const Text(
                        'Exportar a Excel (.xlsx)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _controladorBusqueda,
                    onChanged: _filtrarEstudiantes,
                    decoration: InputDecoration(
                      hintText: 'Filtrar por estudiante o ID...',
                      hintStyle: const TextStyle(
                        color: Colors.grey,
                        fontSize: 14,
                      ),
                      prefixIcon: const Icon(Icons.search, color: Colors.grey),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Listado Detallado',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${_estudiantesFiltrados.length} de ${_todosLosEstudiantes.length} estudiantes',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _estudiantesFiltrados.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(40.0),
                          child: Center(
                            child: Text(
                              'No se encontraron estudiantes',
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _estudiantesFiltrados.length,
                          itemBuilder: (context, index) {
                            final JsonMap est = _estudiantesFiltrados[index];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12.0),
                              child: _construirTarjetaEstudiante(
                                nombre: est['nombre'],
                                id: est['id'],
                                estado: est['estado'],
                                textoProgreso: est['textoProgreso'],
                                horas: est['horas'],
                                porcentaje: est['porcentaje'],
                                colorEstado: est['colorEstado'],
                              ),
                            );
                          },
                        ),
                ],
              ),
            ),
    );
  }

  Widget _construirFilaLeyenda(String texto, String valor, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Row(
            children: [
              Icon(Icons.circle, size: 10, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  texto,
                  style: const TextStyle(fontSize: 12, color: Colors.black87),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          valor,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  // Tarjeta individual de cada alumno con su documento, etiqueta de estado y horas cumplidas
  Widget _construirTarjetaEstudiante({
    required String nombre,
    required String id,
    required String estado,
    required String textoProgreso,
    required String horas,
    required String porcentaje,
    required Color colorEstado,
  }) {
    Color colorFondoInferior;
    Color colorTextoInferior;

    if (estado == 'Reprobada') {
      colorFondoInferior = const Color(0xFFFFF4F4);
      colorTextoInferior = Colors.red.shade700;
    } else if (estado == 'Riesgo') {
      colorFondoInferior = const Color(0xFFFFF8EE);
      colorTextoInferior = Colors.orange.shade800;
    } else {
      colorFondoInferior = const Color(0xFFF8F9FA);
      colorTextoInferior = Colors.black54;
    }

    final Color colorHoras = estado == 'Reprobada'
        ? Colors.red
        : (estado == 'Riesgo'
              ? Colors.orange.shade700
              : const Color(0xFF00382A));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withValues(alpha: 0.04)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombre,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: Color(0xFF0C1D36),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ID: $id',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colorEstado.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 6, color: colorEstado),
                    const SizedBox(width: 4),
                    Text(
                      estado,
                      style: TextStyle(
                        color: colorEstado,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colorFondoInferior,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    textoProgreso,
                    style: TextStyle(
                      color: colorTextoInferior,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                RichText(
                  text: TextSpan(
                    style: const TextStyle(
                      color: Color(0xFF0C1D36),
                      fontSize: 12,
                    ),
                    children: [
                      TextSpan(
                        text: horas,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: colorHoras,
                        ),
                      ),
                      TextSpan(
                        text: ' $porcentaje',
                        style: const TextStyle(fontWeight: FontWeight.w500),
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

// Clase auxiliar que agrupa la duración y los registros de asistencia de una clase evaluada
class _InfoSesionProcesada {
  final int duracionHoras;
  final Map<String, String> estadosPorId;

  const _InfoSesionProcesada({
    required this.duracionHoras,
    required this.estadosPorId,
  });
}
