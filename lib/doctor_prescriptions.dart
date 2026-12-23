import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DoctorPrescriptionsScreen extends StatefulWidget {
  const DoctorPrescriptionsScreen({super.key});

  @override
  State<DoctorPrescriptionsScreen> createState() =>
      _DoctorPrescriptionsScreenState();
}

class _DoctorPrescriptionsScreenState extends State<DoctorPrescriptionsScreen> {
  final supabase = Supabase.instance.client;
  final formKey = GlobalKey<FormState>();

  final medicineController = TextEditingController();
  final dosageController = TextEditingController();
  final frequencyController = TextEditingController();
  final durationController = TextEditingController();
  final instructionsController = TextEditingController();

  List<Map<String, dynamic>> appointments = [];
  String? selectedAppointmentId;

  bool isLoading = true;
  bool isSaving = false;
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    loadAppointments();
  }

  @override
  void dispose() {
    medicineController.dispose();
    dosageController.dispose();
    frequencyController.dispose();
    durationController.dispose();
    instructionsController.dispose();
    super.dispose();
  }

  Future<void> loadAppointments() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please login as a doctor.');
      }

      // Load appointments approved by this doctor.
      final rows = await supabase
          .from('appointments')
          .select(
            'id, patient_id, doctor_id, appointment_date, '
            'appointment_time, reason, status',
          )
          .eq('doctor_id', user.id)
          .eq('status', 'approved')
          .order('appointment_date', ascending: false);

      final loaded = rows.map((row) => Map<String, dynamic>.from(row)).toList();

      // Load patient names.
      final patientIds = loaded
          .map((a) => a['patient_id'].toString())
          .toSet()
          .toList();

      Map<String, dynamic> profiles = {};

      if (patientIds.isNotEmpty) {
        final profileRows = await supabase
            .from('profiles')
            .select('id, full_name')
            .inFilter('id', patientIds);

        profiles = {
          for (final profile in profileRows) profile['id'].toString(): profile,
        };
      }

      for (final appointment in loaded) {
        final patientId = appointment['patient_id'].toString();

        appointment['patient_name'] =
            profiles[patientId]?['full_name'] ?? 'Patient';
      }

      if (!mounted) return;

      setState(() {
        appointments = loaded;

        if (appointments.isNotEmpty) {
          selectedAppointmentId ??= appointments.first['id'].toString();
        } else {
          selectedAppointmentId = null;
        }

        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
        isLoading = false;
      });
    }
  }

  String formatDate(dynamic value) {
    final date = DateTime.tryParse(value.toString());

    if (date == null) return value.toString();

    return '${date.day}/${date.month}/${date.year}';
  }

  String formatTime(dynamic value) {
    final parts = value.toString().split(':');

    if (parts.length < 2) return value.toString();

    final hour = int.tryParse(parts[0]) ?? 0;
    final minute = parts[1];

    final suffix = hour >= 12 ? 'PM' : 'AM';
    final displayHour = hour % 12 == 0 ? 12 : hour % 12;

    return '$displayHour:$minute $suffix';
  }

  Future<void> savePrescription() async {
    if (!formKey.currentState!.validate()) return;

    if (selectedAppointmentId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an appointment')),
      );
      return;
    }

    final user = supabase.auth.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Please login again')));
      return;
    }

    final selectedAppointment = appointments.firstWhere(
      (a) => a['id'].toString() == selectedAppointmentId,
    );

    setState(() => isSaving = true);

    try {
      await supabase.from('prescriptions').insert({
        'appointment_id': selectedAppointment['id'],
        'doctor_id': user.id,
        'patient_id': selectedAppointment['patient_id'],
        'medicine_name': medicineController.text.trim(),
        'dosage': dosageController.text.trim(),
        'frequency': frequencyController.text.trim(),
        'duration': durationController.text.trim(),
        'instructions': instructionsController.text.trim(),
      });

      if (!mounted) return;

      medicineController.clear();
      dosageController.clear();
      frequencyController.clear();
      durationController.clear();
      instructionsController.clear();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Prescription saved successfully!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save prescription: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => isSaving = false);
      }
    }
  }

  Widget buildField({
    required String label,
    required TextEditingController controller,
    required String hint,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'Please enter $label';
          }
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedAppointment = appointments
        .where((a) => a['id'].toString() == selectedAppointmentId)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Doctor Prescriptions'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: loadAppointments,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : errorMessage != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Unable to load appointments'),
                    const SizedBox(height: 10),
                    Text(errorMessage!, textAlign: TextAlign.center),
                    const SizedBox(height: 15),
                    ElevatedButton(
                      onPressed: loadAppointments,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : appointments.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No approved appointments found.\n'
                  'Approve an appointment first to create a prescription.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17),
                ),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Create Prescription',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 8),

                    const Text('Select an approved patient appointment.'),

                    const SizedBox(height: 20),

                    DropdownButtonFormField<String>(
                      value: selectedAppointmentId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Patient',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.person),
                      ),
                      items: appointments.map((appointment) {
                        final label =
                            '${appointment['patient_name']} - '
                            '${formatDate(appointment['appointment_date'])}';

                        return DropdownMenuItem<String>(
                          value: appointment['id'].toString(),
                          child: Text(label, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: isSaving
                          ? null
                          : (value) {
                              setState(() {
                                selectedAppointmentId = value;
                              });
                            },
                    ),

                    if (selectedAppointment.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Card(
                        color: Colors.teal.shade50,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Patient: ${selectedAppointment.first['patient_name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Date: ${formatDate(selectedAppointment.first['appointment_date'])}',
                              ),
                              Text(
                                'Time: ${formatTime(selectedAppointment.first['appointment_time'])}',
                              ),
                              Text(
                                'Reason: ${selectedAppointment.first['reason'] ?? 'Not provided'}',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 25),

                    const Text(
                      'Medicine Details',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 15),

                    buildField(
                      label: 'Medicine Name',
                      controller: medicineController,
                      hint: 'Enter medicine name',
                    ),

                    buildField(
                      label: 'Dosage',
                      controller: dosageController,
                      hint: 'Enter prescribed dosage',
                    ),

                    buildField(
                      label: 'Frequency',
                      controller: frequencyController,
                      hint: 'Enter frequency as prescribed',
                    ),

                    buildField(
                      label: 'Duration',
                      controller: durationController,
                      hint: 'Enter prescribed duration',
                    ),

                    buildField(
                      label: 'Instructions',
                      controller: instructionsController,
                      hint: 'Additional instructions (optional)',
                      maxLines: 3,
                    ),

                    const SizedBox(height: 10),

                    SizedBox(
                      width: double.infinity,
                      height: 55,
                      child: ElevatedButton.icon(
                        onPressed: isSaving ? null : savePrescription,
                        icon: const Icon(Icons.save),
                        label: isSaving
                            ? const CircularProgressIndicator(
                                color: Colors.white,
                              )
                            : const Text(
                                'Save Prescription',
                                style: TextStyle(fontSize: 16),
                              ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
