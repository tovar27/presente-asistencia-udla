import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'gestionar_estudiantes.dart';
import 'activar_clase.dart';

class HomeDocente extends StatefulWidget {
  const HomeDocente({super.key});

  @override
  State<HomeDocente> createState() => _EstadoHomeDocente();
}

class _EstadoHomeDocente extends State<HomeDocente> {
  int _diaSeleccionado = 0; // 0 = Lunes ... 6 = Domingo
  final Color _colorTema = const Color(0xFF00382A);

  late DateTime _fechaLunesActual;
  final List<String> _nombresDiasBD = [
    'Lunes',
    'Martes',
    'Miércoles',
    'Jueves',
    'Viernes',
    'Sábado',
    'Domingo',
  ];
  final List<String> _etiquetasDias = [
    'LUN',
    'MAR',
    'MIÉ',
    'JUE',
    'VIE',
    'SÁB',
    'DOM',
  ];
  final List<String> _meses = [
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

  @override
  void initState() {
    super.initState();
    _calcularSemanaActual();
  }

  void _calcularSemanaActual() {
    final DateTime hoy = DateTime.now();
    _fechaLunesActual = DateTime(
      hoy.year,
      hoy.month,
      hoy.day,
    ).subtract(Duration(days: hoy.weekday - 1));
    _diaSeleccionado = hoy.weekday - 1;
  }

  bool _esMismaFecha(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool _sesionCorrespondeAFecha(
    String sesionId,
    Map<String, dynamic> dataSesion,
    DateTime fechaObjetivo,
  ) {
    final List<dynamic> posiblesFechas = [
      dataSesion['fecha'],
      dataSesion['fechaInicio'],
      dataSesion['creadoEn'],
      dataSesion['fechaCreacion'],
      dataSesion['timestamp'],
    ];

    for (final valor in posiblesFechas) {
      if (valor is Timestamp) {
        if (_esMismaFecha(valor.toDate(), fechaObjetivo)) return true;
      } else if (valor is String && valor.trim().isNotEmpty) {
        final String limpio = valor.trim();
        final DateTime? parseada = DateTime.tryParse(limpio);
        if (parseada != null && _esMismaFecha(parseada, fechaObjetivo)) {
          return true;
        }
        final List<String> partesSlash = limpio.split('/');
        if (partesSlash.length == 3) {
          final int? d = int.tryParse(partesSlash[0]);
          final int? m = int.tryParse(partesSlash[1]);
          final int? y = int.tryParse(partesSlash[2]);
          if (d != null && m != null && y != null) {
            if (_esMismaFecha(DateTime(y, m, d), fechaObjetivo)) return true;
          }
        }
      }
    }

    final String yyyy = fechaObjetivo.year.toString().padLeft(4, '0');
    final String mm = fechaObjetivo.month.toString().padLeft(2, '0');
    final String dd = fechaObjetivo.day.toString().padLeft(2, '0');
    final String isoFecha = '$yyyy-$mm-$dd';
    if (sesionId.contains(isoFecha)) return true;

    return false;
  }

  bool _estaEnClase(String horarioCurso) {
    if (horarioCurso.isEmpty || !horarioCurso.contains('-')) return false;

    try {
      final DateTime ahora = DateTime.now();
      final double horaActualDecimal = ahora.hour + (ahora.minute / 60.0);

      final List<String> partes = horarioCurso.split('-');
      final double inicioDec = _convertirHoraADecimal(partes[0]);
      double finDec = _convertirHoraADecimal(partes[1]);

      if (inicioDec > finDec && finDec < 12) {
        finDec += 12;
      }

      return horaActualDecimal >= inicioDec && horaActualDecimal <= finDec;
    } catch (e) {
      return false;
    }
  }

  double _calcularDuracionHoras(String horarioCurso) {
    if (horarioCurso.isEmpty || !horarioCurso.contains('-')) return 2.0;
    try {
      final List<String> partes = horarioCurso.split('-');
      final double inicioDec = _convertirHoraADecimal(partes[0]);
      double finDec = _convertirHoraADecimal(partes[1]);
      if (inicioDec > finDec && finDec < 12) {
        finDec += 12;
      }
      final double diff = finDec - inicioDec;
      return diff > 0 ? diff : 2.0;
    } catch (_) {
      return 2.0;
    }
  }

  double _convertirHoraADecimal(String horaStr) {
    final String textoLimpio = horaStr.trim().toUpperCase();
    final bool esPM = textoLimpio.contains('PM');
    final bool esAM = textoLimpio.contains('AM');

    final String soloNumeros = textoLimpio.replaceAll(RegExp(r'[^0-9:]'), '');
    final List<String> partes = soloNumeros.split(':');

    if (partes.isEmpty || partes[0].isEmpty) return 0.0;

    int hora = int.parse(partes[0]);
    final int minutos = partes.length > 1 ? int.parse(partes[1]) : 0;

    if (esPM && hora != 12) {
      hora += 12;
    } else if (esAM && hora == 12) {
      hora = 0;
    } else if (!esPM && !esAM) {
      if (hora >= 1 && hora <= 6) hora += 12;
    }

    return hora + (minutos / 60.0);
  }

  int _leerEnteroSeguro(dynamic valor) {
    if (valor is num) return valor.toInt();
    if (valor is String) return int.tryParse(valor.trim()) ?? 0;
    return 0;
  }

  void _abrirSelectorSesionExtraordinaria(
    List<QueryDocumentSnapshot> todosLosCursos,
  ) {
    if (todosLosCursos.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Aún no tienes asignaturas registradas.'),
          ),
        );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: _colorTema, size: 22),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Citar Sesión Extraordinaria',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Selecciona la asignatura para abrir el registro de asistencia hoy:',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: todosLosCursos.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final doc = todosLosCursos[index];
                      final datos = doc.data() as Map<String, dynamic>? ?? {};
                      final String titulo =
                          datos['nombreAsignatura']?.toString() ?? 'Sin nombre';
                      final String grupo = datos['grupo']?.toString() ?? 'N/A';
                      final String codigo =
                          datos['codigo']?.toString() ?? 'N/A';
                      final String salon =
                          datos['salon']?.toString() ?? 'Sin salón';
                      final String horario =
                          datos['horario']?.toString() ??
                          'Sesión extraordinaria';

                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ActivarClase(
                                cursoId: doc.id,
                                titulo: titulo,
                                grupo: grupo,
                                horario: horario,
                                salon: salon,
                              ),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF4F6F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8F5EE),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.qr_code_2_rounded,
                                  color: _colorTema,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      titulo,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black87,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$grupo • $codigo • $salon',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.black54,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 14,
                                color: _colorTema,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_fechaLunesActual.weekday != DateTime.monday) {
      _calcularSemanaActual();
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: _construirAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(left: 20.0, right: 20.0, bottom: 80.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _construirInfoDocente(),
              const SizedBox(height: 24),
              _construirCalendarioSemanal(),
              const SizedBox(height: 24),
              _construirSeccionDinamicaCursos(),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _construirAppBar() {
    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      title: Row(
        children: [
          Image.asset(
            'recursos/imagenes/logo_presente.png',
            height: 24,
            errorBuilder: (c, e, s) =>
                const Icon(Icons.hourglass_bottom, color: Color(0xFF00382A)),
          ),
          const SizedBox(width: 8),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Presente',
                style: TextStyle(
                  color: Color(0xFF00382A),
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              Text(
                'Universidad de la Amazonia',
                style: TextStyle(color: Colors.black54, fontSize: 10),
              ),
            ],
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.notifications_none, color: Colors.black87),
          onPressed: () {},
        ),
        const Padding(
          padding: EdgeInsets.only(right: 16.0),
          child: CircleAvatar(
            radius: 16,
            backgroundColor: Color(0xFF00382A),
            child: Icon(Icons.person, color: Colors.white, size: 18),
          ),
        ),
      ],
    );
  }

  Widget _construirInfoDocente() {
    final usuarioActivo = FirebaseAuth.instance.currentUser;
    if (usuarioActivo == null) return const SizedBox.shrink();

    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance
          .collection('usuarios')
          .doc(usuarioActivo.uid)
          .get(),
      builder: (context, snapshot) {
        String nombreDocente = 'Cargando...';
        String detallesDocente = 'Cargando...';

        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasData && snapshot.data!.exists) {
            final datos = snapshot.data!.data() as Map<String, dynamic>? ?? {};
            String nombreReal =
                datos['nombre']?.toString() ??
                usuarioActivo.displayName ??
                'Docente';
            if (nombreReal.isNotEmpty) {
              nombreReal =
                  nombreReal[0].toUpperCase() + nombreReal.substring(1);
            }
            nombreDocente = 'Prof. $nombreReal';

            String rol = datos['rol']?.toString() ?? 'Docente Planta';
            if (rol.isNotEmpty) rol = rol[0].toUpperCase() + rol.substring(1);

            final String departamento =
                datos['departamento']?.toString() ?? 'Ingeniería de Sistemas';
            detallesDocente = '$rol • $departamento';
          } else {
            nombreDocente = 'Prof. ${usuarioActivo.displayName ?? 'Docente'}';
            detallesDocente = 'Docente Planta • Universidad de la Amazonia';
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              nombreDocente,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.school_outlined,
                  size: 14,
                  color: Colors.black54,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    detallesDocente,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _construirCalendarioSemanal() {
    final DateTime fechaActiva = _fechaLunesActual.add(
      Duration(days: _diaSeleccionado),
    );
    final String mesActual =
        '${_meses[fechaActiva.month - 1]} ${fechaActiva.year}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Calendario Semanal',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            Text(
              mesActual,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _colorTema,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: List.generate(7, (index) {
            final DateTime fechaDia = _fechaLunesActual.add(
              Duration(days: index),
            );
            final bool esHoy = _esMismaFecha(fechaDia, DateTime.now());
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  left: index == 0 ? 0 : 2.5,
                  right: index == 6 ? 0 : 2.5,
                ),
                child: _construirDiaCalendario(
                  index,
                  _etiquetasDias[index],
                  '${fechaDia.day}',
                  esHoy: esHoy,
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _construirDiaCalendario(
    int indice,
    String diaSemana,
    String numeroDia, {
    bool esHoy = false,
  }) {
    final bool estaSeleccionado = _diaSeleccionado == indice;

    return GestureDetector(
      onTap: () => setState(() => _diaSeleccionado = indice),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: estaSeleccionado ? _colorTema : const Color(0xFFF4F6F9),
          borderRadius: BorderRadius.circular(14),
          boxShadow: estaSeleccionado
              ? [
                  BoxShadow(
                    color: _colorTema.withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Column(
          children: [
            Text(
              diaSemana,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.bold,
                color: estaSeleccionado ? Colors.white70 : Colors.black54,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              numeroDia,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: estaSeleccionado ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 4),
            if (esHoy && estaSeleccionado)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'Hoy',
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              )
            else if (!estaSeleccionado)
              const Icon(Icons.circle, size: 4, color: Colors.black26)
            else
              const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }

  Widget _construirSeccionDinamicaCursos() {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return const Text('Sin sesión activa.');

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('cursos')
          .where('docenteUid', isEqualTo: usuario.uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(40),
              child: CircularProgressIndicator(),
            ),
          );
        }

        final String diaFiltro = _nombresDiasBD[_diaSeleccionado];
        final List<QueryDocumentSnapshot> todosLosCursos =
            snapshot.data?.docs ?? [];
        final List<QueryDocumentSnapshot> cursosDelDia = [];
        final List<QueryDocumentSnapshot> cursosOtrosDias = [];

        for (final doc in todosLosCursos) {
          final datos = doc.data() as Map<String, dynamic>? ?? {};
          final List<dynamic> dias = datos['diasSemana'] ?? [];
          if (dias.contains(diaFiltro)) {
            cursosDelDia.add(doc);
          } else {
            cursosOtrosDias.add(doc);
          }
        }

        int totalEstudiantesHoy = 0;
        double totalHorasHoy = 0.0;

        for (final doc in cursosDelDia) {
          final datos = doc.data() as Map<String, dynamic>? ?? {};
          totalEstudiantesHoy += _leerEnteroSeguro(datos['totalEstudiantes']);
          totalHorasHoy += _calcularDuracionHoras(
            datos['horario']?.toString() ?? '',
          );
        }

        final String textoHoras = totalHorasHoy % 1 == 0
            ? '${totalHorasHoy.toInt()}h'
            : '${totalHorasHoy.toStringAsFixed(1)}h';

        final DateTime fechaSeleccionada = _fechaLunesActual.add(
          Duration(days: _diaSeleccionado),
        );
        final bool esHoyReal = _esMismaFecha(fechaSeleccionada, DateTime.now());

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _construirTarjetasResumen(
              totalEstudiantesHoy.toString(),
              textoHoras,
            ),
            const SizedBox(height: 24),
            _construirEncabezadoCursos(cursosDelDia.length),
            const SizedBox(height: 16),
            _construirListaCursosDinamica(
              cursosDelDia,
              cursosOtrosDias: cursosOtrosDias,
            ),
            if (esHoyReal && todosLosCursos.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () =>
                      _abrirSelectorSesionExtraordinaria(todosLosCursos),
                  icon: const Icon(Icons.bolt_rounded, size: 18),
                  label: const Text(
                    'Citar Sesión Extraordinaria Hoy',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _colorTema,
                    side: BorderSide(color: _colorTema, width: 1.4),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _construirTarjetasResumen(String estudiantes, String horas) {
    final DateTime fechaSeleccionada = _fechaLunesActual.add(
      Duration(days: _diaSeleccionado),
    );
    final bool esHoy = _esMismaFecha(fechaSeleccionada, DateTime.now());

    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F5EE),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB4E3C9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.people_alt_outlined,
                    color: Color(0xFF00382A),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        esHoy ? 'Estudiantes Hoy' : 'Estudiantes del Día',
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '$estudiantes inscritos',
                        style: const TextStyle(
                          fontSize: 14,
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
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F4FA),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD6E4F5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.access_time,
                    color: Color(0xFF2B5B84),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Horas Cátedra',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '$horas totales',
                        style: const TextStyle(
                          fontSize: 14,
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
        ),
      ],
    );
  }

  Widget _construirEncabezadoCursos(int cantidadCursos) {
    final DateTime fechaSeleccionada = _fechaLunesActual.add(
      Duration(days: _diaSeleccionado),
    );
    final bool esHoy = _esMismaFecha(fechaSeleccionada, DateTime.now());
    final String titulo = esHoy ? 'Cursos Activos (Hoy)' : 'Cursos Programados';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: 18,
              color: Color(0xFF00382A),
            ),
            const SizedBox(width: 8),
            Text(
              titulo,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ],
        ),
        if (cantidadCursos > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF0FB),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$cantidadCursos Sesiones',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Color(0xFF5C5C96),
              ),
            ),
          ),
      ],
    );
  }

  Widget _construirItemCursoConSesiones(
    QueryDocumentSnapshot doc, {
    required DateTime fechaSeleccionada,
    required bool esHoyReal,
    required bool esCursoProgramadoDelDia,
  }) {
    final datos = doc.data() as Map<String, dynamic>? ?? {};
    final String horarioText = datos['horario']?.toString() ?? 'Sin horario';
    final int totalEstudiantesInt = _leerEnteroSeguro(
      datos['totalEstudiantes'],
    );
    final bool claseActivaPorTiempo =
        esCursoProgramadoDelDia && esHoyReal && _estaEnClase(horarioText);

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('cursos')
          .doc(doc.id)
          .collection('sesiones')
          .snapshots(),
      builder: (context, snapshot) {
        bool estaFinalizadaHoy = false;
        String? sesionActivaId;

        if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
          for (final sesionDoc in snapshot.data!.docs) {
            final dataSesion = sesionDoc.data() as Map<String, dynamic>? ?? {};

            if (!_sesionCorrespondeAFecha(
              sesionDoc.id,
              dataSesion,
              fechaSeleccionada,
            )) {
              continue;
            }

            final String estado = (dataSesion['estado'] ?? '')
                .toString()
                .trim()
                .toLowerCase();

            if (estado == 'activa' || estado == 'pausado') {
              sesionActivaId = sesionDoc.id;
            } else if (estado == 'finalizada') {
              estaFinalizadaHoy = true;
            }
          }
        }

        if (!esCursoProgramadoDelDia &&
            sesionActivaId == null &&
            !estaFinalizadaHoy) {
          return const SizedBox.shrink();
        }

        if (sesionActivaId != null && esHoyReal) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16.0),
            child: _construirTarjetaActiva(
              cursoId: doc.id,
              sesionId: sesionActivaId,
              grupo: datos['grupo']?.toString() ?? 'N/A',
              codigo: datos['codigo']?.toString() ?? 'N/A',
              titulo: datos['nombreAsignatura']?.toString() ?? 'Sin nombre',
              aula: datos['salon']?.toString() ?? 'Sin salón',
              bloque: datos['bloque']?.toString() ?? '',
              horario: horarioText,
              totalEstudiantes: totalEstudiantesInt,
            ),
          );
        } else if (estaFinalizadaHoy) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16.0),
            child: _construirTarjetaNormal(
              cursoId: doc.id,
              grupo: datos['grupo']?.toString() ?? 'N/A',
              codigo: datos['codigo']?.toString() ?? 'N/A',
              titulo: datos['nombreAsignatura']?.toString() ?? 'Sin nombre',
              iconoEstado: Icons.check_circle_outline,
              textoEstado: 'Finalizada',
              colorFondoEstado: const Color(0xFFE8F5EE),
              colorTextoEstado: const Color(0xFF00382A),
              aula: datos['salon']?.toString() ?? 'Sin salón',
              bloque: datos['bloque']?.toString() ?? '',
              horario: horarioText,
              tiempoFaltante: 'Clase completada',
              estudiantes: totalEstudiantesInt.toString(),
              permitirActivarHoy: false,
            ),
          );
        } else if (claseActivaPorTiempo) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16.0),
            child: _construirTarjetaActiva(
              cursoId: doc.id,
              sesionId: null,
              grupo: datos['grupo']?.toString() ?? 'N/A',
              codigo: datos['codigo']?.toString() ?? 'N/A',
              titulo: datos['nombreAsignatura']?.toString() ?? 'Sin nombre',
              aula: datos['salon']?.toString() ?? 'Sin salón',
              bloque: datos['bloque']?.toString() ?? '',
              horario: horarioText,
              totalEstudiantes: totalEstudiantesInt,
            ),
          );
        } else {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16.0),
            child: _construirTarjetaNormal(
              cursoId: doc.id,
              grupo: datos['grupo']?.toString() ?? 'N/A',
              codigo: datos['codigo']?.toString() ?? 'N/A',
              titulo: datos['nombreAsignatura']?.toString() ?? 'Sin nombre',
              iconoEstado: Icons.access_time,
              textoEstado: 'Programada',
              colorFondoEstado: const Color(0xFFEFF0FB),
              colorTextoEstado: const Color(0xFF5C5C96),
              aula: datos['salon']?.toString() ?? 'Sin salón',
              bloque: datos['bloque']?.toString() ?? '',
              horario: horarioText,
              tiempoFaltante: 'Pendiente',
              estudiantes: totalEstudiantesInt.toString(),
              permitirActivarHoy: esHoyReal,
            ),
          );
        }
      },
    );
  }

  Widget _construirListaCursosDinamica(
    List<QueryDocumentSnapshot> cursosDelDia, {
    required List<QueryDocumentSnapshot> cursosOtrosDias,
  }) {
    final DateTime fechaSeleccionada = _fechaLunesActual.add(
      Duration(days: _diaSeleccionado),
    );
    final bool esHoyReal = _esMismaFecha(fechaSeleccionada, DateTime.now());

    return Column(
      children: [
        ...cursosOtrosDias.map(
          (doc) => _construirItemCursoConSesiones(
            doc,
            fechaSeleccionada: fechaSeleccionada,
            esHoyReal: esHoyReal,
            esCursoProgramadoDelDia: false,
          ),
        ),
        if (cursosDelDia.isEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: Text(
              esHoyReal
                  ? 'No tienes clases regulares programadas para hoy. Si deseas llamar a clase, usa "Citar Sesión Extraordinaria Hoy".'
                  : 'No tienes clases programadas para este día en la base de datos.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.black54,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          )
        else
          ...cursosDelDia.map(
            (doc) => _construirItemCursoConSesiones(
              doc,
              fechaSeleccionada: fechaSeleccionada,
              esHoyReal: esHoyReal,
              esCursoProgramadoDelDia: true,
            ),
          ),
      ],
    );
  }

  Widget _construirCuadroInfo({
    required IconData icono1,
    required String label1,
    required String titulo1,
    required String subtitulo1,
    required IconData icono2,
    required String label2,
    required String titulo2,
    required String subtitulo2,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F6F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icono1, size: 16, color: Colors.black54),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label1,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        titulo1,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        subtitulo1,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icono2, size: 16, color: Colors.black54),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label2,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        titulo2,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        subtitulo2,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                        overflow: TextOverflow.ellipsis,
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

  Widget _construirTarjetaActiva({
    required String cursoId,
    required String? sesionId,
    required String grupo,
    required String codigo,
    required String titulo,
    required String aula,
    required String bloque,
    required String horario,
    required int totalEstudiantes,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: const BoxDecoration(
            border: Border(
              left: BorderSide(color: Color(0xFF00382A), width: 6),
            ),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$grupo • Código: $codigo',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Colors.black54,
                      letterSpacing: 0.5,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEAEA),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'En Clase',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFB02A37),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                titulo,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 16),
              _construirCuadroInfo(
                icono1: Icons.door_front_door_outlined,
                label1: 'Ubicación',
                titulo1: aula,
                subtitulo1: bloque,
                icono2: Icons.access_time,
                label2: 'Horario',
                titulo2: horario,
                subtitulo2: sesionId != null
                    ? 'Sesión Activa'
                    : 'Lista para activar',
              ),
              const SizedBox(height: 16),
              _construirProgresoAsistenciaVivo(
                cursoId: cursoId,
                sesionId: sesionId,
                totalEstudiantes: totalEstudiantes,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => ActivarClase(
                          cursoId: cursoId,
                          titulo: titulo,
                          grupo: grupo,
                          horario: horario,
                          salon: aula,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.check_box_outlined, size: 18),
                  label: const Text(
                    'Gestionar Asistencia en Vivo',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _colorTema,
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
        ),
      ),
    );
  }

  Widget _construirProgresoAsistenciaVivo({
    required String cursoId,
    required String? sesionId,
    required int totalEstudiantes,
  }) {
    if (sesionId == null) {
      return _construirBarraAsistencia(
        presentes: 0,
        totalEstudiantes: totalEstudiantes,
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('cursos')
          .doc(cursoId)
          .collection('sesiones')
          .doc(sesionId)
          .collection('asistencias')
          .snapshots(),
      builder: (context, snapshot) {
        int presentes = 0;

        if (snapshot.hasData) {
          for (final doc in snapshot.data!.docs) {
            final data = doc.data() as Map<String, dynamic>? ?? {};
            final String estado = (data['estado'] ?? '')
                .toString()
                .trim()
                .toLowerCase();
            if (estado != 'ausente' && estado != 'falla') {
              presentes++;
            }
          }
        }

        return _construirBarraAsistencia(
          presentes: presentes,
          totalEstudiantes: totalEstudiantes,
        );
      },
    );
  }

  Widget _construirBarraAsistencia({
    required int presentes,
    required int totalEstudiantes,
  }) {
    final double ratio = totalEstudiantes > 0
        ? (presentes / totalEstudiantes).clamp(0.0, 1.0)
        : 0.0;
    final int porcentaje = (ratio * 100).round();

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.fact_check_outlined,
                  size: 14,
                  color: Colors.black54,
                ),
                SizedBox(width: 4),
                Text(
                  'Asistencia en Vivo',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$presentes/$totalEstudiantes estudiantes ',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  TextSpan(
                    text: '($porcentaje%)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF00382A),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio,
            backgroundColor: const Color(0xFFE2E8F0),
            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF00382A)),
            minHeight: 6,
          ),
        ),
      ],
    );
  }

  Widget _construirTarjetaNormal({
    required String cursoId,
    required String grupo,
    required String codigo,
    required String titulo,
    required IconData iconoEstado,
    required String textoEstado,
    required Color colorFondoEstado,
    required Color colorTextoEstado,
    required String aula,
    required String bloque,
    required String horario,
    required String tiempoFaltante,
    required String estudiantes,
    bool permitirActivarHoy = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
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
              Text(
                '$grupo • Código: $codigo',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.black54,
                  letterSpacing: 0.5,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colorFondoEstado,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(iconoEstado, size: 12, color: colorTextoEstado),
                    const SizedBox(width: 4),
                    Text(
                      textoEstado,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: colorTextoEstado,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            titulo,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 16),
          _construirCuadroInfo(
            icono1: Icons.location_on_outlined,
            label1: 'Aula',
            titulo1: aula,
            subtitulo1: bloque,
            icono2: Icons.access_time,
            label2: 'Horario',
            titulo2: horario,
            subtitulo2: tiempoFaltante,
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.people_alt_outlined,
                    size: 14,
                    color: Colors.black54,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$estudiantes estudiantes matriculados',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
              InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => GestionarEstudiantes(
                        cursoId: cursoId,
                        nombreAsignatura: titulo,
                        grupo: grupo,
                        salon: aula,
                        bloque: bloque,
                        horario: horario,
                      ),
                    ),
                  );
                },
                child: const Row(
                  children: [
                    Text(
                      'Detalles',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF00382A),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: Color(0xFF00382A),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (permitirActivarHoy) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ActivarClase(
                        cursoId: cursoId,
                        titulo: titulo,
                        grupo: grupo,
                        horario: horario,
                        salon: aula,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: const Text(
                  'Activar Clase Ahora',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _colorTema,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
