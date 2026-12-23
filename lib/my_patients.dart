import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'doctor_patient_records.dart';

class MyPatientsScreen extends StatefulWidget {
  const MyPatientsScreen({super.key});

  @override
  State<MyPatientsScreen> createState() => _MyPatientsScreenState();
}

class _MyPatientsScreenState extends State<MyPatientsScreen> {
  final supabase = Supabase.instance.client;

  bool isLoading = true;
  String? errorMessage;
  List<Map<String, dynamic>> patients = [];

  @override
  void initState() {
    super.initState();
    loadPatients();
  }

  Future<void> loadPatients() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please login as a doctor.');
      }

      // Only appointments belonging to this doctor.
      final appointmentRows = await supabase
          .from('appointments')
          .select(
            'id, patient_id, appointment_date, appointment_time, '
            'reason, status, payment_status',
          )
          .eq('doctor_id', user.id)
          .order('appointment_date', ascending: false);

      final appointments = appointmentRows
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

      final patientIds = appointments
          .map((a) => a['patient_id'].toString())
          .toSet()
          .toList();

      if (patientIds.isEmpty) {
        if (!mounted) return;
        setState(() {
          patients = [];
          isLoading = false;
        });
        return;
      }

      final profileRows = await supabase
          .from('profiles')
          .select('id, full_name, phone, address')
          .inFilter('id', patientIds);

      final profiles = {
        for (final row in profileRows)
          row['id'].toString(): Map<String, dynamic>.from(row),
      };

      final grouped = <String, List<Map<String, dynamic>>>{};

      for (final appointment in appointments) {
        final id = appointment['patient_id'].toString();
        grouped.putIfAbsent(id, () => []).add(appointment);
      }

      final loadedPatients = <Map<String, dynamic>>[];

      for (final id in patientIds) {
        final profile = profiles[id] ?? {};

        loadedPatients.add({
          'id': id,
          'name': profile['full_name'] ?? 'Patient',
          'phone': profile['phone'] ?? 'Not provided',
          'address': profile['address'] ?? 'Not provided',
          'appointments': grouped[id] ?? [],
        });
      }

      loadedPatients.sort(
        (a, b) => a['name'].toString().toLowerCase().compareTo(
          b['name'].toString().toLowerCase(),
        ),
      );

      if (!mounted) return;

      setState(() {
        patients = loadedPatients;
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

  String displayDate(dynamic value) {
    final date = DateTime.tryParse(value.toString());
    if (date == null) return value.toString();
    return '${date.day}/${date.month}/${date.year}';
  }

  String displayTime(dynamic value) {
    final parts = value.toString().split(':');
    if (parts.length < 2) return value.toString();

    final hour = int.tryParse(parts[0]) ?? 0;
    final minute = parts[1];
    final suffix = hour >= 12 ? 'PM' : 'AM';
    final displayHour = hour % 12 == 0 ? 12 : hour % 12;

    return '$displayHour:$minute $suffix';
  }

  Color getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
      case 'completed':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.orange;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Patients'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(onPressed: loadPatients, icon: const Icon(Icons.refresh)),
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
                    const Text('Unable to load patients'),
                    const SizedBox(height: 10),
                    Text(errorMessage!, textAlign: TextAlign.center),
                    const SizedBox(height: 15),
                    ElevatedButton(
                      onPressed: loadPatients,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : patients.isEmpty
          ? const Center(
              child: Text(
                'No patients found yet.',
                style: TextStyle(fontSize: 17),
              ),
            )
          : RefreshIndicator(
              onRefresh: loadPatients,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Total Patients: ${patients.length}',
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 15),
                  ...patients.map((patient) {
                    final history =
                        patient['appointments'] as List<Map<String, dynamic>>;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 14),
                      child: ExpansionTile(
                        leading: const CircleAvatar(
                          backgroundColor: Colors.teal,
                          child: Icon(Icons.person, color: Colors.white),
                        ),
                        title: Text(
                          patient['name'].toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text('${history.length} appointment(s)'),
                        childrenPadding: const EdgeInsets.all(16),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Phone: ${patient['phone']}'),
                                const SizedBox(height: 6),
                                Text('Address: ${patient['address']}'),
                                const Divider(height: 25),
                                const Text(
                                  'Appointment History',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 17,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                ...history.map((appointment) {
                                  final status =
                                      (appointment['status'] ?? 'pending')
                                          .toString();

                                  return Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.teal.shade50,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Date: ${displayDate(appointment['appointment_date'])}',
                                        ),
                                        Text(
                                          'Time: ${displayTime(appointment['appointment_time'])}',
                                        ),
                                        Text(
                                          'Reason: ${appointment['reason'] ?? 'Not provided'}',
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          'Status: ${status.toUpperCase()}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: getStatusColor(status),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                                const SizedBox(height: 12),

                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.folder_open),
                                    label: const Text('View Medical Records'),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              DoctorPatientRecordsScreen(
                                                patientId: patient['id']
                                                    .toString(),
                                                patientName: patient['name']
                                                    .toString(),
                                              ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
    );
  }
}
