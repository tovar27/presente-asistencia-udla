// Pantalla para registrar y programar una nueva asignatura del docente: carga materias
// y salones usados anteriormente como sugerencias, calcula el mínimo del 80% de asistencia
// según la intensidad horaria y guarda el curso configurado en Firestore.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class RegistrarCurso extends StatefulWidget {
  const RegistrarCurso({super.key});

  @override
  State<RegistrarCurso> createState() => _EstadoRegistrarCurso();
}

class _EstadoRegistrarCurso extends State<RegistrarCurso> {
  final Color _colorTema = const Color(0xFF00382A);

  // Controladores de los campos de texto del formulario
  final TextEditingController _controladorNombre = TextEditingController();
  final TextEditingController _controladorGrupo = TextEditingController(
    text: 'Grupo A',
  );
  final TextEditingController _controladorIntensidad = TextEditingController(
    text: '36',
  );
  final TextEditingController _controladorSalon = TextEditingController();

  // Intensidad horaria semestral y valores rápidos más comunes
  int _intensidadHoras = 36;
  final List<int> _opcionesIntensidadRapida = [32, 36, 48, 64];

  // Listas de asignaturas y salones previos del docente para agilizar el llenado
  List<String> _asignaturasRecientes = [];
  String? _asignaturaSeleccionadaChip;
  bool _cargandoRecientes = true;

  List<String> _salonesSugeridos = [];

  // Valores seleccionados por defecto para bloque, horario y días de clase
  String _bloqueSeleccionado = 'Bloque 7';
  String _horarioSeleccionado = '08:00 AM - 10:00 AM (2h • Mañana)';

  final List<String> _etiquetasDias = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
  final List<String> _nombresDias = [
    'Lunes',
    'Martes',
    'Miércoles',
    'Jueves',
    'Viernes',
    'Sábado',
    'Domingo',
  ];
  final Set<int> _indicesDiasSeleccionados = {1, 3};

  bool _cargando = false;

  final List<String> _opcionesBloques = [
    'Bloque 1',
    'Bloque 2',
    'Bloque 3',
    'Bloque 4',
    'Bloque 5',
    'Bloque 6',
    'Bloque 7',
    'Otro',
  ];

  final List<String> _opcionesHorarios = [
    // Bloques de 2 horas
    '06:00 AM - 08:00 AM (2h • Mañana)',
    '07:00 AM - 09:00 AM (2h • Mañana)',
    '08:00 AM - 10:00 AM (2h • Mañana)',
    '10:00 AM - 12:00 PM (2h • Mañana)',
    '12:00 PM - 02:00 PM (2h • Tarde)',
    '02:00 PM - 04:00 PM (2h • Tarde)',
    '04:00 PM - 06:00 PM (2h • Tarde)',
    '06:00 PM - 08:00 PM (2h • Noche)',
    '08:00 PM - 10:00 PM (2h • Noche)',
    // Bloques de 3 horas
    '06:00 AM - 09:00 AM (3h • Mañana)',
    '09:00 AM - 12:00 PM (3h • Mañana)',
    '02:00 PM - 05:00 PM (3h • Tarde)',
    '03:00 PM - 06:00 PM (3h • Tarde)',
    '06:00 PM - 09:00 PM (3h • Noche)',
    '07:00 PM - 10:00 PM (3h • Noche)',
  ];

  @override
  void initState() {
    super.initState();
    _cargarAsignaturasRecientes();
  }

  @override
  void dispose() {
    _controladorNombre.dispose();
    _controladorGrupo.dispose();
    _controladorIntensidad.dispose();
    _controladorSalon.dispose();
    super.dispose();
  }

  // Unifica espacios y minúsculas para evitar salones repetidos en las sugerencias
  String _normalizarClaveSalon(String texto) {
    return texto.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  // Determina si cada clase dura 2 o 3 horas según la franja horaria elegida
  int _obtenerDuracionSesionHoras() {
    return _horarioSeleccionado.contains('(3h') ? 3 : 2;
  }

  // Calcula el 80% de horas mínimas requeridas por el reglamento estudiantil
  String _formatearMinimoReglamentario(int totalHoras) {
    final double minimo = totalHoras * 0.8;
    return minimo == minimo.roundToDouble()
        ? minimo.toInt().toString()
        : minimo.toStringAsFixed(1);
  }

  // Consulta los cursos anteriores del docente para sugerir nombres de materias y salones
  Future<void> _cargarAsignaturasRecientes() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) {
      if (mounted) setState(() => _cargandoRecientes = false);
      return;
    }

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('cursos')
          .where('docenteUid', isEqualTo: usuario.uid)
          .get();

      final Set<String> nombresUnicos = {};
      final Map<String, String> salonesUnicos = {};

      for (var doc in snapshot.docs) {
        final data = doc.data();
        if (data.containsKey('nombreAsignatura') &&
            data['nombreAsignatura'] != null) {
          nombresUnicos.add(data['nombreAsignatura'].toString());
        }
        if (data.containsKey('salon') && data['salon'] != null) {
          final String salonOriginal = data['salon']
              .toString()
              .trim()
              .replaceAll(RegExp(r'\s+'), ' ');
          if (salonOriginal.isNotEmpty) {
            salonesUnicos.putIfAbsent(
              _normalizarClaveSalon(salonOriginal),
              () => salonOriginal,
            );
          }
        }
      }

      if (mounted) {
        setState(() {
          _salonesSugeridos = salonesUnicos.values.toList();
          _asignaturasRecientes = nombresUnicos.toList();
          if (_asignaturasRecientes.isNotEmpty) {
            _asignaturaSeleccionadaChip = _asignaturasRecientes.first;
            _controladorNombre.text = _asignaturasRecientes.first;
          } else {
            _asignaturasRecientes = [
              'Estructura de Datos II',
              'Lógica y Algoritmos II',
            ];
            _asignaturaSeleccionadaChip = 'Estructura de Datos II';
            _controladorNombre.text = 'Estructura de Datos II';
          }
          _cargandoRecientes = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _asignaturasRecientes = [
            'Estructura de Datos II',
            'Lógica y Algoritmos II',
          ];
          _asignaturaSeleccionadaChip = 'Estructura de Datos II';
          _controladorNombre.text = 'Estructura de Datos II';
          _cargandoRecientes = false;
        });
      }
    }
  }

  // Valida que no falten datos obligatorios y registra el nuevo curso en Firestore
  Future<void> _guardarCursoEnFirestore() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) {
      _mostrarMensaje(
        'Sesión no encontrada. Inicia sesión nuevamente.',
        esError: true,
      );
      return;
    }

    final String salonLimpio = _controladorSalon.text.trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );

    if (_controladorNombre.text.trim().isEmpty ||
        _controladorGrupo.text.trim().isEmpty ||
        salonLimpio.isEmpty ||
        _indicesDiasSeleccionados.isEmpty) {
      _mostrarMensaje(
        'Por favor completa todos los campos obligatorios, incluyendo el salón.',
        esError: true,
      );
      return;
    }

    if (_intensidadHoras <= 0) {
      _mostrarMensaje(
        'Ingresa una intensidad horaria semestral válida (mayor a 0).',
        esError: true,
      );
      return;
    }

    setState(() => _cargando = true);

    try {
      List<String> diasFinales = _indicesDiasSeleccionados
          .map((index) => _nombresDias[index])
          .toList();

      await FirebaseFirestore.instance.collection('cursos').add({
        'docenteUid': usuario.uid,
        'nombreAsignatura': _controladorNombre.text.trim(),
        'grupo': _controladorGrupo.text.trim(),
        'intensidadHoras': _intensidadHoras,
        'horasPorSesion': _obtenerDuracionSesionHoras(),
        'bloque': _bloqueSeleccionado,
        'salon': salonLimpio,
        'diasSemana': diasFinales,
        'horario': _horarioSeleccionado,
        'creadoEn': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      _mostrarMensaje('¡Asignatura guardada y programada con éxito!');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      _mostrarMensaje('Error al conectar con Firestore.', esError: true);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  // Muestra un aviso inferior de confirmación o error
  void _mostrarMensaje(String texto, {bool esError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(texto),
        backgroundColor: esError ? const Color(0xFFB3261E) : _colorTema,
      ),
    );
  }

  // Estructura general del formulario dividido en datos curriculares, ubicación y horario
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFF),
      appBar: _construirAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _construirSeccionCurricular(),
              const SizedBox(height: 24),
              _construirSeccionUbicacion(),
              const SizedBox(height: 24),
              _construirSeccionHorario(),
              const SizedBox(height: 32),
              _construirBotonGuardar(),
              const SizedBox(height: 24),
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
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.black87),
        onPressed: () => Navigator.pop(context),
      ),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Detalle Asignatura',
            style: TextStyle(
              color: Colors.black87,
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
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16.0),
          child: Image.asset('recursos/imagenes/logo_presente.png', height: 28),
        ),
      ],
    );
  }

  // Tarjeta de datos curriculares: chips de materias recientes, nombre, grupo e intensidad horaria
  Widget _construirSeccionCurricular() {
    final String horasMinimasTexto = _formatearMinimoReglamentario(
      _intensidadHoras,
    );

    return Container(
      padding: const EdgeInsets.all(16),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.school_outlined,
                size: 18,
                color: Color(0xFF00382A),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Datos Curriculares',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5EE),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Ingeniería de Sistemas',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF00382A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Tus Asignaturas Recientes',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 8),
          if (_cargandoRecientes)
            const SizedBox(
              height: 36,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_asignaturasRecientes.isEmpty)
            const Text(
              'Aún no tienes asignaturas registradas.',
              style: TextStyle(fontSize: 11, color: Colors.black38),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _asignaturasRecientes.map((nombre) {
                  bool seleccionada = _asignaturaSeleccionadaChip == nombre;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _asignaturaSeleccionadaChip = nombre;
                          _controladorNombre.text = nombre;
                        });
                      },
                      child: _construirChipAsignatura(
                        nombre,
                        seleccionada: seleccionada,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controladorNombre,
                  onChanged: (val) {
                    if (_asignaturaSeleccionadaChip != val) {
                      setState(() => _asignaturaSeleccionadaChip = null);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'Escribe el nombre de una asignatura...',
                    prefixIcon: const Icon(
                      Icons.short_text,
                      color: Colors.black45,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF4F6F9),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: () {
                  final texto = _controladorNombre.text.trim();
                  if (texto.isNotEmpty &&
                      !_asignaturasRecientes.contains(texto)) {
                    setState(() {
                      _asignaturasRecientes.add(texto);
                      _asignaturaSeleccionadaChip = texto;
                    });
                  }
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text(
                  'Agregar',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _colorTema,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Grupo Asignado',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _controladorGrupo,
            decoration: InputDecoration(
              prefixIcon: const Icon(
                Icons.groups_outlined,
                color: Colors.black45,
              ),
              filled: true,
              fillColor: const Color(0xFFF4F6F9),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Selector de intensidad horaria semestral (botones rápidos o número manual)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Intensidad Semestral',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _colorTema,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$_intensidadHoras horas',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _opcionesIntensidadRapida.map((horas) {
                          final bool activa = _intensidadHoras == horas;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _intensidadHoras = horas;
                                _controladorIntensidad.text = horas.toString();
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: activa ? _colorTema : Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: activa
                                      ? _colorTema
                                      : const Color(0xFFD1D5DB),
                                ),
                              ),
                              child: Text(
                                '${horas}h',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: activa ? Colors.white : Colors.black87,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 76,
                      height: 36,
                      child: TextField(
                        controller: _controladorIntensidad,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(3),
                        ],
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Hrs',
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: EdgeInsets.zero,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Color(0xFFD1D5DB),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                              color: Color(0xFFD1D5DB),
                            ),
                          ),
                        ),
                        onChanged: (val) {
                          final int? parsed = int.tryParse(val);
                          if (parsed != null && parsed > 0) {
                            setState(() => _intensidadHoras = parsed);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 14,
                      color: Colors.black54,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Reglamento estudiantil: requiere mínimo 80% ($horasMinimasTexto horas) de asistencia presencial para derecho a examen final.',
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.black54,
                          height: 1.3,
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
    );
  }

  Widget _construirChipAsignatura(String texto, {required bool seleccionada}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: seleccionada ? _colorTema : const Color(0xFFF4F6F9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            seleccionada ? Icons.check_circle : Icons.school_outlined,
            size: 14,
            color: seleccionada ? Colors.white : Colors.black54,
          ),
          const SizedBox(width: 6),
          Text(
            texto,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: seleccionada ? Colors.white : Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  // Tarjeta de ubicación: bloque académico y salón con autocompletado de aulas usadas antes
  Widget _construirSeccionUbicacion() {
    return Container(
      padding: const EdgeInsets.all(16),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 18,
                color: Color(0xFF00382A),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Aula y Bloque Académico',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Bloque Institucional',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _bloqueSeleccionado,
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFFF4F6F9),
              prefixIcon: const Icon(Icons.apartment, color: Colors.black54),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            items: _opcionesBloques
                .map(
                  (b) => DropdownMenuItem(
                    value: b,
                    child: Text(
                      b,
                      style: const TextStyle(fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (val) => setState(() => _bloqueSeleccionado = val!),
          ),
          const SizedBox(height: 16),
          const Text(
            'Espacio Académico (Salón)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 6),
          Autocomplete<String>(
            optionsBuilder: (TextEditingValue textEditingValue) {
              final String consulta = _normalizarClaveSalon(
                textEditingValue.text,
              );
              if (consulta.isEmpty) {
                return _salonesSugeridos;
              }
              return _salonesSugeridos.where(
                (salon) => _normalizarClaveSalon(salon).contains(consulta),
              );
            },
            onSelected: (String seleccion) {
              _controladorSalon.text = seleccion;
            },
            fieldViewBuilder:
                (context, textController, focusNode, onFieldSubmitted) {
                  if (textController.text != _controladorSalon.text) {
                    textController.text = _controladorSalon.text;
                  }
                  return TextField(
                    controller: textController,
                    focusNode: focusNode,
                    onChanged: (valor) {
                      _controladorSalon.text = valor;
                    },
                    decoration: InputDecoration(
                      hintText: 'Ej: 202, Lab Redes, Aula 7001...',
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        color: Colors.black38,
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF4F6F9),
                      prefixIcon: const Icon(
                        Icons.meeting_room_outlined,
                        color: Colors.black54,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  );
                },
            optionsViewBuilder: (context, onSelected, options) {
              return Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(12),
                  color: Colors.white,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxHeight: 180,
                      maxWidth: 320,
                    ),
                    child: ListView.builder(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      itemCount: options.length,
                      itemBuilder: (context, index) {
                        final String opcion = options.elementAt(index);
                        return ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.history,
                            size: 16,
                            color: Color(0xFF00382A),
                          ),
                          title: Text(
                            opcion,
                            style: const TextStyle(fontSize: 13),
                          ),
                          onTap: () => onSelected(opcion),
                        );
                      },
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // Tarjeta de programación semanal: selección de días de clase y franja horaria
  Widget _construirSeccionHorario() {
    final int duracionHoras = _obtenerDuracionSesionHoras();

    return Container(
      padding: const EdgeInsets.all(16),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.calendar_month_outlined,
                size: 18,
                color: Color(0xFF00382A),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Frecuencia y Horario Semanal',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '$duracionHoras hrs / sesión',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Colors.black54,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Días de Cátedra',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(_etiquetasDias.length, (index) {
              bool seleccionado = _indicesDiasSeleccionados.contains(index);
              return GestureDetector(
                onTap: () {
                  setState(() {
                    if (seleccionado) {
                      _indicesDiasSeleccionados.remove(index);
                    } else {
                      _indicesDiasSeleccionados.add(index);
                    }
                  });
                },
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: seleccionado
                      ? _colorTema
                      : const Color(0xFFF4F6F9),
                  child: Text(
                    _etiquetasDias[index],
                    style: TextStyle(
                      color: seleccionado ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          const Text(
            'Franja Horaria',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _horarioSeleccionado,
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFFF4F6F9),
              suffixIcon: const Icon(Icons.access_time, color: Colors.black54),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            items: _opcionesHorarios
                .map(
                  (h) => DropdownMenuItem(
                    value: h,
                    child: Text(
                      h,
                      style: const TextStyle(fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (val) => setState(() => _horarioSeleccionado = val!),
          ),
        ],
      ),
    );
  }

  // Botón principal para guardar y programar la asignatura
  Widget _construirBotonGuardar() {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton.icon(
        onPressed: _cargando ? null : _guardarCursoEnFirestore,
        style: ElevatedButton.styleFrom(
          backgroundColor: _colorTema,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        icon: _cargando
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : const Icon(Icons.calendar_today_outlined, size: 18),
        label: Text(
          _cargando ? 'Guardando...' : 'Guardar y Programar Asignatura',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
