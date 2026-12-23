import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class DoctorPatientRecordsScreen extends StatefulWidget {
  final String patientId;
  final String patientName;

  const DoctorPatientRecordsScreen({
    super.key,
    required this.patientId,
    required this.patientName,
  });

  @override
  State<DoctorPatientRecordsScreen> createState() =>
      _DoctorPatientRecordsScreenState();
}

class _DoctorPatientRecordsScreenState
    extends State<DoctorPatientRecordsScreen> {
  final db = Supabase.instance.client;

  bool isLoading = true;
  String? errorMessage;
  List<Map<String, dynamic>> records = [];

  @override
  void initState() {
    super.initState();
    loadRecords();
  }

  Future<void> loadRecords() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final user = db.auth.currentUser;
      if (user == null) {
        throw Exception('Please login again.');
      }

      // Confirm that this doctor has an approved/completed appointment.
      final appointment = await db
          .from('appointments')
          .select('id')
          .eq('doctor_id', user.id)
          .eq('patient_id', widget.patientId)
          .inFilter('status', ['approved', 'completed'])
          .limit(1);

      if (appointment.isEmpty) {
        throw Exception(
          'Records are available only for patients with approved or completed appointments.',
        );
      }

      final response = await db
          .from('medical_records')
          .select(
            'id, title, record_type, description, file_name, file_path, created_at',
          )
          .eq('patient_id', widget.patientId)
          .order('created_at', ascending: false);

      if (!mounted) return;

      setState(() {
        records = List<Map<String, dynamic>>.from(response);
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

  Future<void> openRecord(Map<String, dynamic> record) async {
    try {
      final url = await db.storage
          .from('medical-records')
          .createSignedUrl(record['file_path'].toString(), 300);

      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );

      if (!opened) {
        throw Exception('Could not open document.');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Unable to open document: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.patientName} - Records'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(onPressed: loadRecords, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : errorMessage != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(errorMessage!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: loadRecords,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : records.isEmpty
          ? const Center(child: Text('No medical records uploaded yet.'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: records.length,
              itemBuilder: (context, index) {
                final record = records[index];
                final fileName = record['file_name']?.toString() ?? '';

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    leading: Icon(
                      fileName.toLowerCase().endsWith('.pdf')
                          ? Icons.picture_as_pdf
                          : Icons.image,
                      color: Colors.teal,
                    ),
                    title: Text(
                      record['title']?.toString() ?? 'Medical Record',
                    ),
                    subtitle: Text(
                      '${record['record_type'] ?? 'Other'}\n$fileName\n'
                      '${record['description'] ?? ''}',
                    ),
                    isThreeLine: true,
                    trailing: IconButton(
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () => openRecord(record),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
