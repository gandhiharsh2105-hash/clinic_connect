import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class MedicalRecordsScreen extends StatefulWidget {
  const MedicalRecordsScreen({super.key});

  @override
  State<MedicalRecordsScreen> createState() => _MedicalRecordsScreenState();
}

class _MedicalRecordsScreenState extends State<MedicalRecordsScreen> {
  final SupabaseClient db = Supabase.instance.client;

  List<Map<String, dynamic>> records = [];

  bool isLoading = true;
  bool isUploading = false;
  String? errorMessage;

  final List<String> recordTypes = [
    'Lab Report',
    'X-Ray',
    'Prescription',
    'MRI Scan',
    'CT Scan',
    'Blood Test',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    loadRecords();
  }

  // Load patient's medical records
  Future<void> loadRecords() async {
    final user = db.auth.currentUser;

    if (user == null) {
      setState(() {
        isLoading = false;
        errorMessage = 'Please login again.';
      });
      return;
    }

    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final response = await db
          .from('medical_records')
          .select()
          .eq('patient_id', user.id)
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

  // Show form to enter record details
  Future<Map<String, String>?> showRecordDialog() async {
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();

    String selectedType = 'Lab Report';

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, updateDialog) {
            return AlertDialog(
              title: const Text('Add Medical Record'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'Record Title',
                        hintText: 'Example: Blood Test Report',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 15),

                    DropdownButtonFormField<String>(
                      value: selectedType,
                      decoration: const InputDecoration(
                        labelText: 'Record Type',
                        border: OutlineInputBorder(),
                      ),
                      items: recordTypes.map((type) {
                        return DropdownMenuItem(value: type, child: Text(type));
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          updateDialog(() {
                            selectedType = value;
                          });
                        }
                      },
                    ),

                    const SizedBox(height: 15),

                    TextField(
                      controller: descriptionController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Description (Optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (titleController.text.trim().isEmpty) {
                      return;
                    }

                    Navigator.pop(dialogContext, {
                      'title': titleController.text.trim(),
                      'type': selectedType,
                      'description': descriptionController.text.trim(),
                    });
                  },
                  child: const Text('Continue'),
                ),
              ],
            );
          },
        );
      },
    );

    titleController.dispose();
    descriptionController.dispose();

    return result;
  }

  // Upload medical document
  Future<void> addRecord() async {
    final user = db.auth.currentUser;

    if (user == null) {
      showMessage('Please login again.');
      return;
    }

    final details = await showRecordDialog();

    if (details == null || !mounted) return;

    setState(() {
      isUploading = true;
    });

    String? uploadedPath;

    try {
      // Pick a single file using file_picker v13
      final pickedFile = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );

      if (pickedFile == null) return;

      // Check file size
      final int fileSize =
          pickedFile.lengthSync() ?? await pickedFile.length() ?? 0;

      if (fileSize == 0) {
        throw Exception('Unable to read the selected file.');
      }

      if (fileSize > 10 * 1024 * 1024) {
        throw Exception('File must be smaller than 10 MB.');
      }

      // Read file bytes
      final bytes = await pickedFile.readAsBytes();

      final extension = (pickedFile.extension ?? '').toLowerCase();

      if (!['pdf', 'jpg', 'jpeg', 'png'].contains(extension)) {
        throw Exception('Unsupported file format.');
      }

      final contentType = extension == 'pdf'
          ? 'application/pdf'
          : extension == 'png'
          ? 'image/png'
          : 'image/jpeg';

      final fileName = pickedFile.name;

      // Create unique storage path
      final filePath =
          '${user.id}/${DateTime.now().microsecondsSinceEpoch}.$extension';

      // Upload file to private Supabase Storage bucket
      await db.storage
          .from('medical-records')
          .uploadBinary(
            filePath,
            bytes,
            fileOptions: FileOptions(contentType: contentType),
          );

      uploadedPath = filePath;

      // Save record information in database
      await db.from('medical_records').insert({
        'patient_id': user.id,
        'title': details['title'],
        'record_type': details['type'],
        'description': details['description'],
        'file_name': fileName,
        'file_path': filePath,
      });

      if (!mounted) return;

      showMessage('Medical record uploaded successfully!');

      await loadRecords();
    } catch (e) {
      // Remove uploaded file if saving its database record failed
      if (uploadedPath != null) {
        try {
          await db.storage.from('medical-records').remove([uploadedPath]);
        } catch (_) {}
      }

      if (mounted) {
        showMessage('Upload failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          isUploading = false;
        });
      }
    }
  }

  // Open a medical document
  Future<void> openRecord(Map<String, dynamic> record) async {
    try {
      final filePath = record['file_path'] as String;

      final signedUrl = await db.storage
          .from('medical-records')
          .createSignedUrl(filePath, 300);

      final opened = await launchUrl(
        Uri.parse(signedUrl),
        mode: LaunchMode.externalApplication,
      );

      if (!opened) {
        throw Exception('Could not open document.');
      }
    } catch (e) {
      if (mounted) {
        showMessage('Unable to open record: $e');
      }
    }
  }

  // Delete medical record
  Future<void> deleteRecord(Map<String, dynamic> record) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete Record?'),
          content: const Text(
            'Are you sure you want to delete this medical record?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      final user = db.auth.currentUser;

      if (user == null) {
        throw Exception('Please login again.');
      }

      final filePath = record['file_path'] as String;
      final recordId = record['id'];

      // Delete the storage file first
      await db.storage.from('medical-records').remove([filePath]);

      // Delete database entry
      await db
          .from('medical_records')
          .delete()
          .eq('id', recordId)
          .eq('patient_id', user.id);

      if (!mounted) return;

      showMessage('Record deleted successfully.');

      await loadRecords();
    } catch (e) {
      if (mounted) {
        showMessage('Delete failed: $e');
      }
    }
  }

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String formatDate(dynamic value) {
    if (value == null) return '';

    final date = DateTime.tryParse(value.toString());

    if (date == null) return '';

    final localDate = date.toLocal();

    return '${localDate.day}/${localDate.month}/${localDate.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Medical Records'),
        actions: [
          IconButton(
            onPressed: loadRecords,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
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
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 45,
                      color: Colors.red,
                    ),
                    const SizedBox(height: 10),
                    Text(errorMessage!, textAlign: TextAlign.center),
                    const SizedBox(height: 15),
                    ElevatedButton(
                      onPressed: loadRecords,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : records.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.folder_open, size: 75, color: Colors.grey),
                  const SizedBox(height: 15),
                  const Text(
                    'No Medical Records Yet',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text('Upload your reports and documents here.'),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: isUploading ? null : addRecord,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Add Record'),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: loadRecords,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: records.length,
                itemBuilder: (context, index) {
                  final record = records[index];

                  final fileName = record['file_name']?.toString() ?? '';

                  final isPdf = fileName.toLowerCase().endsWith('.pdf');

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(12),
                      leading: CircleAvatar(
                        backgroundColor: Colors.blue.withValues(alpha: 0.12),
                        child: Icon(
                          isPdf ? Icons.picture_as_pdf : Icons.image,
                          color: Colors.blue,
                        ),
                      ),
                      title: Text(
                        record['title']?.toString() ?? '',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${record['record_type'] ?? 'Other'}\n'
                          '${formatDate(record['created_at'])}\n'
                          '$fileName',
                        ),
                      ),
                      isThreeLine: true,
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'view') {
                            openRecord(record);
                          } else if (value == 'delete') {
                            deleteRecord(record);
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'view',
                            child: Text('View'),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

      floatingActionButton: FloatingActionButton.extended(
        onPressed: isUploading ? null : addRecord,
        icon: isUploading
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.add),
        label: Text(isUploading ? 'Uploading...' : 'Add Record'),
      ),
    );
  }
}
