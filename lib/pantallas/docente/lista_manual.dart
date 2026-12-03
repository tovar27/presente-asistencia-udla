// Pantalla de llamado a lista manual con tarjetas deslizables: carga los estudiantes
// del curso, descuenta quienes ya registraron asistencia por QR o PIN en la sesión actual,
// calcula su porcentaje histórico en clases previas y permite evaluar los pendientes.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_card_swiper/flutter_card_swiper.dart';

import 'resumen_asistencia.dart';

typedef RegistroEstudiante = Map<String, dynamic>;

class ListaManual extends StatefulWidget {
  final String cursoId;
  final String nombreAsignatura;
  final String salon;
  final String sesionId;

  const ListaManual({
    super.key,
    required this.cursoId,
    required this.nombreAsignatura,
    required this.salon,
    required this.sesionId,
  });

  @override
  State<ListaManual> createState() => _ListaManualState();
}

class _ListaManualState extends State<ListaManual> {
  // Controlador para deslizar tarjetas desde los botones o deshacer el último turno
  final CardSwiperController _swiperController = CardSwiperController();

  // Listas con todos los matriculados y con los que aún faltan por evaluar manualmente
  final List<RegistroEstudiante> _estudiantesTotal = [];
  final List<RegistroEstudiante> _estudiantesPendientes = [];

  // Contadores de asistencia de la sesión y cantidad de alumnos ya registrados antes de abrir esta vista
  int _presentes = 0;
  int _ausentes = 0;
  int _tardes = 0;
  int _tarjetasEvaluadas = 0;
  int _evaluadosPreviosSesion = 0;

  // Mapa que guarda el estado final de cada estudiante (por su ID de Firestore)
  final Map<String, String> _registroAsistencia = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _cargarEstudiantes();
  }

  // Limpia espacios y decimales ".0" para cruzar identificadores sin fallos
  String _normalizarId(dynamic valor) {
    if (valor == null) return '';
    return valor.toString().trim().replaceAll(RegExp(r'\.0+$'), '');
  }

  // Convierte el estado guardado en Firestore al formato visual usado en las tarjetas
  String _normalizarEstadoTitulo(String estadoRaw) {
    final String limpio = estadoRaw.trim().toLowerCase();
    if (limpio == 'presente') return 'Presente';
    if (limpio == 'tarde' || limpio == 'retardo') return 'Tarde';
    if (limpio == 'justificado') return 'Justificado';
    return 'Ausente';
  }

  // Consulta matriculados, asistencias de hoy e historial previo para armar el mazo de pendientes
  Future<void> _cargarEstudiantes() async {
    try {
      final firestore = FirebaseFirestore.instance;
      final cursoRef = firestore.collection('cursos').doc(widget.cursoId);

      final estudiantesSnap = await cursoRef.collection('estudiantes').get();
      final asistenciasHoySnap = await cursoRef
          .collection('sesiones')
          .doc(widget.sesionId)
          .collection('asistencias')
          .get();
      final sesionesSnap = await cursoRef.collection('sesiones').get();

      // 1. Indexar asistencias ya registradas en la sesión actual (QR / PIN / manual)
      final Map<String, String> estadosHoyPorId = {};
      for (final doc in asistenciasHoySnap.docs) {
        final data = doc.data();
        final String estado = _normalizarEstadoTitulo(
          (data['estado'] ?? 'presente').toString(),
        );
        final String idDoc = _normalizarId(doc.id);
        final String documento = _normalizarId(data['documento']);
        final String codigo = _normalizarId(data['codigo']);

        if (idDoc.isNotEmpty) estadosHoyPorId[idDoc] = estado;
        if (documento.isNotEmpty) estadosHoyPorId[documento] = estado;
        if (codigo.isNotEmpty) estadosHoyPorId[codigo] = estado;
      }

      // 2. Calcular historial real en sesiones finalizadas previas
      final List<String> sesionesFinalizadasIds = [];
      for (final sDoc in sesionesSnap.docs) {
        if (sDoc.id == widget.sesionId) continue;
        final sData = sDoc.data();
        final String estadoSesion = (sData['estado'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        if (estadoSesion == 'finalizada') {
          sesionesFinalizadasIds.add(sDoc.id);
        }
      }

      final Map<String, int> asistenciasHistoricas = {};
      for (final sesId in sesionesFinalizadasIds) {
        final aSnap = await cursoRef
            .collection('sesiones')
            .doc(sesId)
            .collection('asistencias')
            .get();
        for (final aDoc in aSnap.docs) {
          final aData = aDoc.data();
          final String est = (aData['estado'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
          if (est == 'presente' ||
              est == 'tarde' ||
              est == 'retardo' ||
              est == 'justificado') {
            final String idKey = _normalizarId(aDoc.id);
            final String docKey = _normalizarId(aData['documento']);
            final String codKey = _normalizarId(aData['codigo']);

            if (idKey.isNotEmpty) {
              asistenciasHistoricas[idKey] =
                  (asistenciasHistoricas[idKey] ?? 0) + 1;
            }
            if (docKey.isNotEmpty && docKey != idKey) {
              asistenciasHistoricas[docKey] =
                  (asistenciasHistoricas[docKey] ?? 0) + 1;
            }
            if (codKey.isNotEmpty && codKey != idKey && codKey != docKey) {
              asistenciasHistoricas[codKey] =
                  (asistenciasHistoricas[codKey] ?? 0) + 1;
            }
          }
        }
      }

      // 3. Armar el perfil y porcentaje de asistencia de cada estudiante matriculado
      final List<RegistroEstudiante> listaCompleta = [];
      for (final doc in estudiantesSnap.docs) {
        final data = doc.data();
        final String idFirebase = _normalizarId(doc.id);
        final String documento = _normalizarId(data['documento']);
        final String codigo = _normalizarId(data['codigo']);
        final String nombre =
            data['nombreCompleto']?.toString().trim() ?? 'Sin nombre';

        final int totalSesionesPrevias = sesionesFinalizadasIds.length;
        int asistidas = asistenciasHistoricas[idFirebase] ?? 0;
        if (asistidas == 0 && documento.isNotEmpty) {
          asistidas = asistenciasHistoricas[documento] ?? 0;
        }
        if (asistidas == 0 && codigo.isNotEmpty) {
          asistidas = asistenciasHistoricas[codigo] ?? 0;
        }

        final int porcentaje = totalSesionesPrevias > 0
            ? ((asistidas / totalSesionesPrevias) * 100).round().clamp(0, 100)
            : 100;

        final bool enRiesgo = totalSesionesPrevias > 0 && porcentaje < 80;

        listaCompleta.add({
          'id_firebase': idFirebase,
          'documento': documento.isNotEmpty ? documento : idFirebase,
          'nombre': nombre,
          'iniciales': _obtenerIniciales(nombre),
          'codigo': codigo.isNotEmpty ? codigo : 'Sin código',
          'semestre': data['semestre']?.toString() ?? 'Semestre N/A',
          'programa': data['programa']?.toString() ?? 'Ingeniería de Sistemas',
          'asistencia': '$porcentaje%',
          'horas': '$asistidas de $totalSesionesPrevias clases',
          'estado': totalSesionesPrevias == 0
              ? 'Sin previas'
              : (enRiesgo ? 'En alerta' : 'Al día'),
          'colorEstado': enRiesgo
              ? const Color(0xFFFFEAEA)
              : const Color(0xFFE8F5EE),
          'colorTextoEstado': enRiesgo
              ? const Color(0xFFB02A37)
              : const Color(0xFF00382A),
        });
      }

      // Ordena alfabéticamente por nombre antes de separar pendientes
      listaCompleta.sort(
        (a, b) => a['nombre'].toString().toLowerCase().compareTo(
          b['nombre'].toString().toLowerCase(),
        ),
      );

      // 4. Separar a quienes ya registraron asistencia hoy de los que faltan por llamar
      final List<RegistroEstudiante> pendientes = [];
      int presentesInit = 0;
      int tardesInit = 0;
      int ausentesInit = 0;
      final Map<String, String> registroInit = {};

      for (final est in listaCompleta) {
        final String idEst = est['id_firebase'].toString();
        final String docEst = est['documento'].toString();
        final String codEst = est['codigo'].toString();

        final String? estadoPrevio =
            estadosHoyPorId[idEst] ??
            estadosHoyPorId[docEst] ??
            estadosHoyPorId[codEst];

        if (estadoPrevio != null) {
          registroInit[idEst] = estadoPrevio;
          if (estadoPrevio == 'Presente' || estadoPrevio == 'Justificado') {
            presentesInit++;
          } else if (estadoPrevio == 'Tarde') {
            tardesInit++;
          } else {
            ausentesInit++;
          }
        } else {
          pendientes.add(est);
        }
      }

      if (!mounted) return;
      setState(() {
        _estudiantesTotal
          ..clear()
          ..addAll(listaCompleta);
        _estudiantesPendientes
          ..clear()
          ..addAll(pendientes);
        _registroAsistencia
          ..clear()
          ..addAll(registroInit);
        _presentes = presentesInit;
        _tardes = tardesInit;
        _ausentes = ausentesInit;
        _evaluadosPreviosSesion = registroInit.length;
        _tarjetasEvaluadas = registroInit.length;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error cargando estudiantes: $e');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  // Extrae las dos primeras iniciales del nombre para mostrarlas en el avatar
  String _obtenerIniciales(String nombre) {
    final List<String> partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return 'SN';
    if (partes.length == 1) return partes[0].substring(0, 1).toUpperCase();
    return (partes[0].substring(0, 1) + partes[1].substring(0, 1))
        .toUpperCase();
  }

  // Navega a la pantalla de resumen enviando tanto los registros por QR como los manuales
  void _abrirResumenAsistencia() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ResumenAsistenciaScreen(
          cursoId: widget.cursoId,
          nombreAsignatura: widget.nombreAsignatura,
          salon: widget.salon,
          sesionId: widget.sesionId,
          estudiantes: List<RegistroEstudiante>.from(_estudiantesTotal),
          registroPrevio: Map<String, String>.from(_registroAsistencia),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _swiperController.dispose();
    super.dispose();
  }

  // Dibuja el progreso general, los contadores, las tarjetas pendientes y los controles inferiores
  @override
  Widget build(BuildContext context) {
    final bool quedanTarjetas =
        !_isLoading &&
        _estudiantesPendientes.isNotEmpty &&
        _tarjetasEvaluadas < _estudiantesTotal.length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black87),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Docente – Lista Manual (Tarjetas)',
              style: TextStyle(
                color: Colors.black87,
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
        actions: [
          IconButton(
            icon: const Icon(Icons.more_vert, color: Colors.black87),
            onPressed: () {},
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Cabecera con barra de progreso, insignia de evaluados por QR y contadores
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 24.0,
                vertical: 10.0,
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'PROGRESO DE LISTA',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Colors.black54,
                        ),
                      ),
                      InkWell(
                        onTap: _estudiantesTotal.isEmpty
                            ? null
                            : _abrirResumenAsistencia,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F6F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.grid_view,
                                size: 12,
                                color: Color(0xFF2B5B84),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Ver resumen',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF2B5B84),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        '$_tarjetasEvaluadas',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        ' de ${_estudiantesTotal.length} estudiantes',
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.black54,
                        ),
                      ),
                      if (_evaluadosPreviosSesion > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5EE),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$_evaluadosPreviosSesion por QR',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF00382A),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: _estudiantesTotal.isEmpty
                        ? 0
                        : (_tarjetasEvaluadas / _estudiantesTotal.length).clamp(
                            0.0,
                            1.0,
                          ),
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: const Color(0xFF00382A),
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 16),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _construirChipContador(
                          'Presentes: $_presentes',
                          const Color(0xFFE8F5EE),
                          const Color(0xFF00382A),
                        ),
                        const SizedBox(width: 8),
                        _construirChipContador(
                          'Ausentes: $_ausentes',
                          const Color(0xFFFFEAEA),
                          const Color(0xFFB02A37),
                        ),
                        const SizedBox(width: 8),
                        _construirChipContador(
                          'Tardes: $_tardes',
                          const Color(0xFFEFF0FB),
                          const Color(0xFF5C5C96),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Mazo de tarjetas pendientes con aviso de lista terminada en el fondo
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF00382A),
                      ),
                    )
                  : _estudiantesTotal.isEmpty
                  ? const Center(
                      child: Text(
                        'No hay estudiantes matriculados en este curso',
                        style: TextStyle(color: Colors.black54),
                      ),
                    )
                  : Stack(
                      children: [
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24.0,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.check_circle_outline,
                                  size: 80,
                                  color: Colors.grey.shade300,
                                ),
                                const SizedBox(height: 16),
                                const Text(
                                  '¡Lista terminada!',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.black54,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Presiona "Finalizar y Ver Resumen" para guardar.\nSi te equivocaste, puedes presionar "Deshacer".',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.black45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_estudiantesPendientes.isNotEmpty)
                          CardSwiper(
                            controller: _swiperController,
                            isLoop: false,
                            cardsCount: _estudiantesPendientes.length,
                            numberOfCardsDisplayed:
                                _estudiantesPendientes.length == 1 ? 1 : 2,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24.0,
                              vertical: 10.0,
                            ),
                            // Guarda el estado según la dirección deslizada y bloquea deslizar hacia abajo
                            onSwipe: (previousIndex, currentIndex, direction) {
                              if (direction == CardSwiperDirection.bottom) {
                                Future.delayed(
                                  const Duration(milliseconds: 150),
                                  () {
                                    _swiperController.undo();
                                  },
                                );
                                return true;
                              }

                              if (previousIndex < 0 ||
                                  previousIndex >=
                                      _estudiantesPendientes.length) {
                                return false;
                              }

                              setState(() {
                                _tarjetasEvaluadas++;
                                final String idEstudiante =
                                    _estudiantesPendientes[previousIndex]['id_firebase']
                                        .toString();

                                if (direction == CardSwiperDirection.right) {
                                  _presentes++;
                                  _registroAsistencia[idEstudiante] =
                                      'Presente';
                                } else if (direction ==
                                    CardSwiperDirection.left) {
                                  _ausentes++;
                                  _registroAsistencia[idEstudiante] = 'Ausente';
                                } else if (direction ==
                                    CardSwiperDirection.top) {
                                  _tardes++;
                                  _registroAsistencia[idEstudiante] = 'Tarde';
                                }
                              });

                              return true;
                            },
                            // Revierte el último conteo manual sin afectar los registros previos por QR
                            onUndo: (previousIndex, currentIndex, direction) {
                              if (currentIndex < 0 ||
                                  currentIndex >=
                                      _estudiantesPendientes.length) {
                                return false;
                              }

                              setState(() {
                                final String idEstudiante =
                                    _estudiantesPendientes[currentIndex]['id_firebase']
                                        .toString();

                                if (!_registroAsistencia.containsKey(
                                  idEstudiante,
                                )) {
                                  return;
                                }

                                _tarjetasEvaluadas--;
                                _registroAsistencia.remove(idEstudiante);

                                if (direction == CardSwiperDirection.right) {
                                  _presentes--;
                                } else if (direction ==
                                    CardSwiperDirection.left) {
                                  _ausentes--;
                                } else if (direction ==
                                    CardSwiperDirection.top) {
                                  _tardes--;
                                }
                              });
                              return true;
                            },
                            cardBuilder:
                                (
                                  context,
                                  index,
                                  horizontalOffsetPercentage,
                                  verticalOffsetPercentage,
                                ) {
                                  return _construirTarjetaEstudiante(
                                    _estudiantesPendientes[index],
                                    _evaluadosPreviosSesion + index + 1,
                                  );
                                },
                          ),
                      ],
                    ),
            ),
            // Botones inferiores para marcar asistencia, deshacer turnos manuales o abrir el resumen
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 24.0,
                vertical: 10.0,
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _construirBotonAccion(
                        Icons.close,
                        const Color(0xFFB02A37),
                        'Ausente',
                        quedanTarjetas
                            ? () => _swiperController.swipe(
                                CardSwiperDirection.left,
                              )
                            : null,
                      ),
                      _construirBotonAccion(
                        Icons.access_time,
                        const Color(0xFF5C5C96),
                        'Tarde',
                        quedanTarjetas
                            ? () => _swiperController.swipe(
                                CardSwiperDirection.top,
                              )
                            : null,
                      ),
                      _construirBotonAccion(
                        Icons.check,
                        const Color(0xFF00382A),
                        'Presente',
                        quedanTarjetas
                            ? () => _swiperController.swipe(
                                CardSwiperDirection.right,
                              )
                            : null,
                        esPrincipal: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        flex: 1,
                        child: OutlinedButton.icon(
                          onPressed:
                              _tarjetasEvaluadas > _evaluadosPreviosSesion
                              ? () => _swiperController.undo()
                              : null,
                          icon: const Icon(Icons.undo, size: 16),
                          label: const Text(
                            'Deshacer',
                            style: TextStyle(fontSize: 12),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.black87,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: _estudiantesTotal.isEmpty
                              ? null
                              : _abrirResumenAsistencia,
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 18,
                          ),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Finalizar y Ver Resumen',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF00382A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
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
    );
  }

  // Tarjeta individual del estudiante con turno, datos académicos, historial real y guías de gesto
  Widget _construirTarjetaEstudiante(
    RegistroEstudiante estudiante,
    int numeroTurno,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            spreadRadius: 2,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F6F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.circle, size: 6, color: Color(0xFF2B5B84)),
                    SizedBox(width: 4),
                    Text(
                      'U. de la Amazonia',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2B5B84),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '#$numeroTurno en turno',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.black54,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Stack(
            alignment: Alignment.bottomRight,
            children: [
              CircleAvatar(
                radius: 38,
                backgroundColor: const Color(0xFF00382A),
                child: Text(
                  estudiante['iniciales'].toString(),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.school,
                  size: 14,
                  color: Color(0xFF00382A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            estudiante['nombre'].toString(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Cód. ${estudiante['codigo']}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          Text(
            estudiante['programa'].toString(),
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6F9),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.pie_chart_outline,
                  color: Color(0xFF00382A),
                  size: 24,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${estudiante['asistencia']} asistencia',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      Text(
                        estudiante['horas'].toString(),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: estudiante['colorEstado'] as Color,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    estudiante['estado'].toString(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: estudiante['colorTextoEstado'] as Color,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.arrow_back, size: 14, color: Colors.black45),
                  SizedBox(width: 4),
                  Text(
                    'Izquierda:\nAusente',
                    style: TextStyle(fontSize: 10, color: Colors.black45),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    'Derecha:\nPresente',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 10, color: Colors.black45),
                  ),
                  SizedBox(width: 4),
                  Icon(Icons.arrow_forward, size: 14, color: Colors.black45),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _construirChipContador(
    String texto,
    Color colorFondo,
    Color colorTexto,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colorFondo,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(Icons.circle, size: 8, color: colorTexto),
          const SizedBox(width: 6),
          Text(
            texto,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: colorTexto,
            ),
          ),
        ],
      ),
    );
  }

  // Botón circular de acción que se atenúa automáticamente cuando ya no quedan tarjetas
  Widget _construirBotonAccion(
    IconData icono,
    Color color,
    String etiqueta,
    VoidCallback? accion, {
    bool esPrincipal = false,
  }) {
    final bool habilitado = accion != null;
    final Color colorEfectivo = habilitado ? color : Colors.grey.shade400;

    return Column(
      children: [
        Container(
          width: esPrincipal ? 65 : 55,
          height: esPrincipal ? 65 : 55,
          decoration: BoxDecoration(
            color: esPrincipal ? colorEfectivo : Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                spreadRadius: 1,
                offset: const Offset(0, 4),
              ),
            ],
            border: esPrincipal
                ? null
                : Border.all(color: Colors.grey.shade200),
          ),
          child: IconButton(
            icon: Icon(
              icono,
              color: esPrincipal ? Colors.white : colorEfectivo,
              size: esPrincipal ? 30 : 24,
            ),
            onPressed: accion,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          etiqueta,
          style: TextStyle(
            fontSize: 11,
            color: esPrincipal ? colorEfectivo : Colors.black54,
            fontWeight: esPrincipal ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ],
    );
  }
}
