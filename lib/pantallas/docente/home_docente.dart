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

// Guarda la información que cambia en esta pantalla (qué día está tocando y las fechas de la semana)
class _EstadoHomeDocente extends State<HomeDocente> {
  int _diaSeleccionado = 0;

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

  // Apenas abre la pantalla, calcula qué semana es hoy para marcar el día actual
  @override
  void initState() {
    super.initState();
    _calcularSemanaActual();
  }

  // Busca el lunes de esta semana y selecciona el día de hoy automáticamente
  void _calcularSemanaActual() {
    final DateTime hoy = DateTime.now();
    final int diaSemana = hoy.weekday; // 1 = Lunes ... 7 = Domingo

    _fechaLunesActual = DateTime(
      hoy.year,
      hoy.month,
      hoy.day,
    ).subtract(Duration(days: diaSemana - 1));
    _diaSeleccionado = diaSemana - 1;
  }

  // Compara dos fechas para saber si caen exactamente el mismo día, mes y año
  bool _esMismaFecha(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  // Revisa si una clase guardada en la base de datos pertenece al día que el profesor está mirando
  bool _sesionCorrespondeAFecha(
    String sesionId,
    Map<String, dynamic> dataSesion,
    DateTime fechaObjetivo,
  ) {
    final List<dynamic> posiblesFechas = [
      dataSesion['horaInicioRegistro'],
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

  // Revisa el horario del curso y avisa si justo ahora el profesor está dentro de la hora de clase
  bool _estaEnClase(String horarioCurso) {
    final String rangoHorario = horarioCurso.split('(').first.trim();
    if (rangoHorario.isEmpty || !rangoHorario.contains('-')) return false;

    try {
      final DateTime ahora = DateTime.now();
      final double horaActualDecimal = ahora.hour + (ahora.minute / 60.0);

      final List<String> partes = rangoHorario.split('-');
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

  // Calcula cuántas horas dura cada clase según el horario configurado en el curso
  double _calcularDuracionHoras(Map<String, dynamic> datosCurso) {
    if (datosCurso['horasPorSesion'] is num &&
        (datosCurso['horasPorSesion'] as num) > 0) {
      return (datosCurso['horasPorSesion'] as num).toDouble();
    }

    final String horarioCurso = datosCurso['horario']?.toString() ?? '';
    final String rangoHorario = horarioCurso.split('(').first.trim();
    if (rangoHorario.isEmpty || !rangoHorario.contains('-')) return 2.0;

    try {
      final List<String> partes = rangoHorario.split('-');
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

  // Convierte horas escritas como "2:30 PM" a números para poder comparar si ya empezó o terminó la clase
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

  // lee los numeros sin que la app falle si el dato viene vacío o como texto
  int _leerEnteroSeguro(dynamic valor) {
    if (valor is num) return valor.toInt();
    if (valor is String) return int.tryParse(valor.trim()) ?? 0;
    return 0;
  }

  // Abre la pantalla de clase en vivo (con QR y código) para el curso seleccionado
  void _abrirGestionClase({
    required String cursoId,
    required Map<String, dynamic> datosCurso,
    String? sesionIdPersonalizado,
    bool esExtraordinaria = false,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ActivarClase(
          cursoId: cursoId,
          titulo: datosCurso['nombreAsignatura']?.toString() ?? 'Sin nombre',
          grupo: datosCurso['grupo']?.toString() ?? 'Grupo A',
          horario: datosCurso['horario']?.toString() ?? 'Sin horario',
          salon: datosCurso['salon']?.toString() ?? 'Sin salón',
          sesionIdPersonalizado: sesionIdPersonalizado,
          esExtraordinaria: esExtraordinaria,
        ),
      ),
    );
  }

  // Abre la pantalla para ver, agregar o quitar estudiantes de ese curso
  void _abrirGestionarEstudiantes({
    required String cursoId,
    required String titulo,
    required String grupo,
    required String salon,
    required String bloque,
    required String horario,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GestionarEstudiantes(
          cursoId: cursoId,
          nombreAsignatura: titulo,
          grupo: grupo,
          salon: salon,
          bloque: bloque,
          horario: horario,
        ),
      ),
    );
  }

  void _mostrarSelectorClaseExtraordinaria(
    List<QueryDocumentSnapshot> todosLosCursos,
  ) {
    if (todosLosCursos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No tienes asignaturas registradas todavía.'),
          backgroundColor: Color(0xFFB02A37),
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFE8F5EE),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.add_alarm_rounded,
                        color: _colorTema,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Agregar Clase Extraordinaria',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
                          ),
                          Text(
                            'Selecciona la asignatura para abrir asistencia fuera de horario',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.5,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: todosLosCursos.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final doc = todosLosCursos[index];
                      final datos = doc.data() as Map<String, dynamic>? ?? {};
                      final String nombre =
                          datos['nombreAsignatura']?.toString() ?? 'Sin nombre';
                      final String grupo =
                          datos['grupo']?.toString() ?? 'Grupo A';
                      final String salon =
                          datos['salon']?.toString() ?? 'Sin salón';
                      final String horario =
                          datos['horario']?.toString() ?? 'Sin horario';

                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          final DateTime ahora = DateTime.now();
                          final String fechaStr =
                              '${ahora.year}-${ahora.month.toString().padLeft(2, '0')}-${ahora.day.toString().padLeft(2, '0')}';
                          final String horaStr =
                              '${ahora.hour.toString().padLeft(2, '0')}${ahora.minute.toString().padLeft(2, '0')}';

                          _abrirGestionClase(
                            cursoId: doc.id,
                            datosCurso: datos,
                            sesionIdPersonalizado: '${fechaStr}_extra_$horaStr',
                            esExtraordinaria: true,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8F9FE),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      nombre,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black87,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '$grupo • $salon • $horario',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.black54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.play_circle_fill_rounded,
                                color: _colorTema,
                                size: 26,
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

  // Dibuja toda la pantalla de inicio con su barra superior, datos del profe, calendario y cursos
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: _construirAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(left: 20.0, right: 20.0, bottom: 96.0),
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
      actions: const [
        Padding(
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

  // Busca el nombre y el programa/departamento del profesor en la base de datos y los muestra arriba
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
            return _construirDiaCalendario(
              index,
              _etiquetasDias[index],
              '${fechaDia.day}',
              esHoy: esHoy,
            );
          }),
        ),
      ],
    );
  }

  // Dibuja cada cuadrito individual de día en el calendario y lo pinta de verde si está seleccionado
  Widget _construirDiaCalendario(
    int indice,
    String diaSemana,
    String numeroDia, {
    bool esHoy = false,
  }) {
    final bool estaSeleccionado = _diaSeleccionado == indice;

    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _diaSeleccionado = indice),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 2.5),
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
                  fontSize: 10,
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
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
      ),
    );
  }

  // Se conecta en vivo a los cursos del profesor y filtra cuáles tocan el día seleccionado
  Widget _construirSeccionDinamicaCursos() {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) return const Text('Sin sesión activa.');

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('cursos')
          .where('docenteUid', isEqualTo: usuario.uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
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
        final List<QueryDocumentSnapshot> cursosDelDia = todosLosCursos.where((
          doc,
        ) {
          final datos = doc.data() as Map<String, dynamic>? ?? {};
          final List<dynamic> dias = datos['diasSemana'] ?? [];
          return dias.contains(diaFiltro);
        }).toList();

        int totalEstudiantesHoy = 0;
        double totalHorasHoy = 0.0;

        for (final doc in cursosDelDia) {
          final datos = doc.data() as Map<String, dynamic>? ?? {};
          totalEstudiantesHoy += _leerEnteroSeguro(datos['totalEstudiantes']);
          totalHorasHoy += _calcularDuracionHoras(datos);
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
            _construirListaCursosDinamica(cursosDelDia),
            if (esHoyReal) ...[
              const SizedBox(height: 8),
              _construirBotonClaseExtraordinaria(todosLosCursos),
            ],
          ],
        );
      },
    );
  }

  Widget _construirBotonClaseExtraordinaria(
    List<QueryDocumentSnapshot> todosLosCursos,
  ) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () => _mostrarSelectorClaseExtraordinaria(todosLosCursos),
        icon: Icon(Icons.add_alarm_rounded, size: 18, color: _colorTema),
        label: Text(
          'Agregar Clase Extraordinaria',
          style: TextStyle(fontWeight: FontWeight.bold, color: _colorTema),
        ),
        style: OutlinedButton.styleFrom(
          backgroundColor: const Color(0xFFE8F5EE),
          side: BorderSide(color: _colorTema.withValues(alpha: 0.35)),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  //  total de estudiantes inscritos y total de horas de clase del día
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

  // Título de la sección de cursos y etiqueta que muestra cuántas sesiones hay ese día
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

  // Revisa si cada curso del día está en vivo, ya finalizó o sigue pendiente, y muestra su tarjeta correspondiente
  Widget _construirListaCursosDinamica(List<QueryDocumentSnapshot> cursos) {
    if (cursos.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        alignment: Alignment.center,
        child: const Text(
          'No tienes clases programadas para este día en la base de datos.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.black45),
        ),
      );
    }

    final DateTime fechaSeleccionada = _fechaLunesActual.add(
      Duration(days: _diaSeleccionado),
    );
    final bool esHoyReal = _esMismaFecha(fechaSeleccionada, DateTime.now());

    return Column(
      children: cursos.map((doc) {
        final datos = doc.data() as Map<String, dynamic>? ?? {};

        final String horarioText =
            datos['horario']?.toString() ?? 'Sin horario';
        final int totalEstudiantesInt = _leerEnteroSeguro(
          datos['totalEstudiantes'],
        );
        final bool claseActivaPorTiempo =
            esHoyReal && _estaEnClase(horarioText);

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('cursos')
              .doc(doc.id)
              .collection('sesiones')
              .snapshots(),
          builder: (context, snapshot) {
            bool estaFinalizadaHoy = false;
            String? sesionActivaId;
            bool sesionPausada = false;

            if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
              for (final sesionDoc in snapshot.data!.docs) {
                final dataSesion =
                    sesionDoc.data() as Map<String, dynamic>? ?? {};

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

                if (estado == 'activa' ||
                    estado == 'abierta' ||
                    estado == 'pausado') {
                  sesionActivaId = sesionDoc.id;
                  sesionPausada = estado == 'pausado';
                } else if (estado == 'finalizada') {
                  estaFinalizadaHoy = true;
                }
              }
            }

            if (sesionActivaId != null && esHoyReal) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: _construirTarjetaActiva(
                  cursoId: doc.id,
                  datosCurso: datos,
                  sesionId: sesionActivaId,
                  sesionPausada: sesionPausada,
                  grupo: datos['grupo']?.toString() ?? 'Grupo A',
                  titulo: datos['nombreAsignatura']?.toString() ?? 'Sin nombre',
                  aula: datos['salon']?.toString() ?? 'Sin salón',
                  bloque: datos['bloque']?.toString() ?? '',
                  horario: horarioText,
                  totalEstudiantes: totalEstudiantesInt,
                ),
              );
            }

            if (estaFinalizadaHoy) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: _construirTarjetaNormal(
                  cursoId: doc.id,
                  datosCurso: datos,
                  grupo: datos['grupo']?.toString() ?? 'Grupo A',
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
                  mostrarBotonActivar: false,
                ),
              );
            }

            if (claseActivaPorTiempo) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: _construirTarjetaActiva(
                  cursoId: doc.id,
                  datosCurso: datos,
                  sesionId: null,
                  sesionPausada: false,
                  grupo: datos['grupo']?.toString() ?? 'Grupo A',
                  titulo: datos['nombreAsignatura']?.toString() ?? 'Sin nombre',
                  aula: datos['salon']?.toString() ?? 'Sin salón',
                  bloque: datos['bloque']?.toString() ?? '',
                  horario: horarioText,
                  totalEstudiantes: totalEstudiantesInt,
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.only(bottom: 16.0),
              child: _construirTarjetaNormal(
                cursoId: doc.id,
                datosCurso: datos,
                grupo: datos['grupo']?.toString() ?? 'Grupo A',
                titulo: datos['nombreAsignatura']?.toString() ?? 'Sin nombre',
                iconoEstado: Icons.access_time,
                textoEstado: 'Programada',
                colorFondoEstado: const Color(0xFFEFF0FB),
                colorTextoEstado: const Color(0xFF5C5C96),
                aula: datos['salon']?.toString() ?? 'Sin salón',
                bloque: datos['bloque']?.toString() ?? '',
                horario: horarioText,
                tiempoFaltante: esHoyReal ? 'Disponible hoy' : 'Pendiente',
                estudiantes: totalEstudiantesInt.toString(),
                mostrarBotonActivar: esHoyReal,
              ),
            );
          },
        );
      }).toList(),
    );
  }

  // Cuadro gris dentro de cada tarjeta que muestra el salón, el bloque y el horario de la materia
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

  // borde verde cuando una clase está en curso o tiene asistencia abierta en vivo
  Widget _construirTarjetaActiva({
    required String cursoId,
    required Map<String, dynamic> datosCurso,
    required String? sesionId,
    required bool sesionPausada,
    required String grupo,
    required String titulo,
    required String aula,
    required String bloque,
    required String horario,
    required int totalEstudiantes,
  }) {
    final bool esExtra = sesionId != null && sesionId.contains('_extra');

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
                    esExtra ? '$grupo • EXTRAORDINARIA' : grupo,
                    style: const TextStyle(
                      fontSize: 11,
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
                      color: sesionPausada
                          ? const Color(0xFFFEF3C7)
                          : const Color(0xFFFFEAEA),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      sesionPausada ? 'Pausada' : 'En Clase',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: sesionPausada
                            ? const Color(0xFFB45309)
                            : const Color(0xFFB02A37),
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
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          totalEstudiantes == 0
                              ? Icons.warning_amber_rounded
                              : Icons.people_alt_outlined,
                          size: 15,
                          color: totalEstudiantes == 0
                              ? const Color(0xFFB45309)
                              : Colors.black54,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            totalEstudiantes == 0
                                ? 'Sin estudiantes matriculados'
                                : '$totalEstudiantes estudiantes matriculados',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: totalEstudiantes == 0
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: totalEstudiantes == 0
                                  ? const Color(0xFFB45309)
                                  : Colors.black54,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _abrirGestionarEstudiantes(
                      cursoId: cursoId,
                      titulo: titulo,
                      grupo: grupo,
                      salon: aula,
                      bloque: bloque,
                      horario: horario,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Gestionar',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: _colorTema,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: _colorTema,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _abrirGestionClase(
                    cursoId: cursoId,
                    datosCurso: datosCurso,
                    sesionIdPersonalizado: sesionId,
                    esExtraordinaria: esExtra,
                  ),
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

  // Cuenta en tiempo real cuántos estudiantes ya marcaron asistencia en la sesión activa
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

  // Dibuja la barra verde de progreso y el porcentaje de estudiantes que ya asistieron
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
    required Map<String, dynamic> datosCurso,
    required String grupo,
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
    required bool mostrarBotonActivar,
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
                grupo,
                style: const TextStyle(
                  fontSize: 11,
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
                onTap: () => _abrirGestionarEstudiantes(
                  cursoId: cursoId,
                  titulo: titulo,
                  grupo: grupo,
                  salon: aula,
                  bloque: bloque,
                  horario: horario,
                ),
                child: const Row(
                  children: [
                    Text(
                      'Gestionar',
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
          if (mostrarBotonActivar) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _abrirGestionClase(
                  cursoId: cursoId,
                  datosCurso: datosCurso,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text(
                  'Activar Clase',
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
