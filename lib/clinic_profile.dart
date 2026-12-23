import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ClinicProfileScreen extends StatefulWidget {
  const ClinicProfileScreen({super.key});

  @override
  State<ClinicProfileScreen> createState() => _ClinicProfileScreenState();
}

class _ClinicProfileScreenState extends State<ClinicProfileScreen> {
  final supabase = Supabase.instance.client;

  final nameController = TextEditingController();
  final addressController = TextEditingController();
  final cityController = TextEditingController();
  final phoneController = TextEditingController();

  bool loading = true;
  bool saving = false;
  bool clinicExists = false;

  @override
  void initState() {
    super.initState();
    loadClinic();
  }

  Future<void> loadClinic() async {
    try {
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Please log in first.');

      final clinic = await supabase
          .from('clinics')
          .select()
          .eq('doctor_id', user.id)
          .maybeSingle();

      if (clinic != null) {
        clinicExists = true;
        nameController.text = clinic['clinic_name'] ?? '';
        addressController.text = clinic['address'] ?? '';
        cityController.text = clinic['city'] ?? '';
        phoneController.text = clinic['phone'] ?? '';
      }
    } catch (e) {
      showMessage('Could not load clinic: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> saveClinic() async {
    if (nameController.text.trim().isEmpty ||
        addressController.text.trim().isEmpty) {
      showMessage('Clinic name and address are required.');
      return;
    }

    setState(() => saving = true);

    try {
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Please log in first.');

      final clinicData = {
        'doctor_id': user.id,
        'clinic_name': nameController.text.trim(),
        'address': addressController.text.trim(),
        'city': cityController.text.trim(),
        'phone': phoneController.text.trim(),
        'updated_at': DateTime.now().toIso8601String(),
      };

      if (clinicExists) {
        await supabase
            .from('clinics')
            .update(clinicData)
            .eq('doctor_id', user.id);
      } else {
        final clinic = await supabase
            .from('clinics')
            .insert(clinicData)
            .select('id')
            .single();

        await supabase
            .from('doctors')
            .update({'clinic_id': clinic['id']})
            .eq('id', user.id);

        clinicExists = true;
      }

      showMessage('Clinic profile saved successfully!');
    } catch (e) {
      showMessage('Error saving clinic: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget buildField(
    String label,
    TextEditingController controller, {
    int maxLines = 1,
    TextInputType keyboardType = TextInputType.text,
    IconData? icon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon == null ? null : Icon(icon),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  @override
  void dispose() {
    nameController.dispose();
    addressController.dispose();
    cityController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Clinic Profile')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.local_hospital,
                    size: 65,
                    color: Colors.blue,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Manage Clinic Information',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 25),

                  buildField(
                    'Clinic Name',
                    nameController,
                    icon: Icons.business,
                  ),
                  buildField(
                    'Clinic Address',
                    addressController,
                    maxLines: 3,
                    icon: Icons.location_on,
                  ),
                  buildField('City', cityController, icon: Icons.location_city),
                  buildField(
                    'Contact Number',
                    phoneController,
                    keyboardType: TextInputType.phone,
                    icon: Icons.phone,
                  ),

                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: saving ? null : saveClinic,
                    icon: saving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save),
                    label: Text(saving ? 'Saving...' : 'Save Clinic Profile'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.all(16),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
