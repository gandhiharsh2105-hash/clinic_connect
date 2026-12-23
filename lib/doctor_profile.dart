import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'doctor_upi_prompt.dart';

class DoctorEditProfileScreen extends StatefulWidget {
  const DoctorEditProfileScreen({super.key});

  @override
  State<DoctorEditProfileScreen> createState() => _DoctorProfileScreenState();
}

class _DoctorProfileScreenState extends State<DoctorEditProfileScreen> {
  final supabase = Supabase.instance.client;

  final nameController = TextEditingController();
  final phoneController = TextEditingController();
  final addressController = TextEditingController();
  final specializationController = TextEditingController();
  final qualificationController = TextEditingController();
  final experienceController = TextEditingController();
  final feeController = TextEditingController();
  final upiController = TextEditingController();

  bool isLoading = true;
  bool isSaving = false;

  @override
  void initState() {
    super.initState();
    loadProfile();
  }

  @override
  void dispose() {
    nameController.dispose();
    phoneController.dispose();
    addressController.dispose();
    specializationController.dispose();
    qualificationController.dispose();
    experienceController.dispose();
    feeController.dispose();
    upiController.dispose();
    super.dispose();
  }

  Future<void> loadProfile() async {
    try {
      final id = supabase.auth.currentUser!.id;

      final profile = await supabase
          .from('profiles')
          .select()
          .eq('id', id)
          .single();

      final doctor = await supabase
          .from('doctors')
          .select()
          .eq('id', id)
          .single();

      nameController.text = profile['full_name']?.toString() ?? '';
      phoneController.text = profile['phone']?.toString() ?? '';
      addressController.text = profile['address']?.toString() ?? '';

      specializationController.text =
          doctor['specialization']?.toString() ?? '';

      qualificationController.text = doctor['qualification']?.toString() ?? '';

      experienceController.text = doctor['experience_years']?.toString() ?? '';

      feeController.text = doctor['consultation_fee']?.toString() ?? '';
      upiController.text = doctor['upi_id']?.toString() ?? '';

      if (mounted) setState(() => isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => isLoading = false);
      showMessage('Unable to load profile: $e');
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> saveProfile() async {
    if (nameController.text.trim().isEmpty ||
        specializationController.text.trim().isEmpty ||
        qualificationController.text.trim().isEmpty ||
        experienceController.text.trim().isEmpty ||
        feeController.text.trim().isEmpty) {
      showMessage('Please fill all required fields.');
      return;
    }

    final experience = int.tryParse(experienceController.text.trim());
    final fee = double.tryParse(feeController.text.trim());
    final upi = upiController.text.trim();

    if (experience == null || experience < 0 || fee == null || fee < 0) {
      showMessage('Enter valid experience and consultation fee.');
      return;
    }

    if (upi.isNotEmpty && !isValidUpiId(upi)) {
      showMessage(
        'Enter a valid UPI ID (e.g. doctor@okaxis or 9876543210@ybl).',
      );
      return;
    }

    setState(() => isSaving = true);

    try {
      final id = supabase.auth.currentUser!.id;

      await supabase
          .from('profiles')
          .update({
            'full_name': nameController.text.trim(),
            'phone': phoneController.text.trim(),
            'address': addressController.text.trim(),
          })
          .eq('id', id);

      await supabase
          .from('doctors')
          .update({
            'specialization': specializationController.text.trim(),
            'qualification': qualificationController.text.trim(),
            'experience_years': experience,
            'consultation_fee': fee,
            'upi_id': upi.isEmpty ? null : upi,
          })
          .eq('id', id);

      if (!mounted) return;

      showMessage('Doctor profile updated successfully.');
    } catch (e) {
      if (!mounted) return;
      showMessage('Could not save profile: $e');
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  Widget inputField(
    String label,
    TextEditingController controller, {
    TextInputType keyboard = TextInputType.text,
    int lines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: lines,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 15),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.bold,
          color: Colors.teal,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Doctor Profile'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Center(
                    child: CircleAvatar(
                      radius: 45,
                      backgroundColor: Color(0xFFE0F2F1),
                      child: Icon(
                        Icons.medical_services,
                        size: 45,
                        color: Colors.teal,
                      ),
                    ),
                  ),

                  const SizedBox(height: 25),

                  sectionTitle('Personal Information'),

                  inputField('Full Name', nameController),
                  inputField(
                    'Phone Number',
                    phoneController,
                    keyboard: TextInputType.phone,
                  ),
                  inputField('Address', addressController, lines: 2),

                  sectionTitle('Professional Information'),

                  inputField('Specialization', specializationController),
                  inputField('Qualification', qualificationController),
                  inputField(
                    'Years of Experience',
                    experienceController,
                    keyboard: TextInputType.number,
                  ),
                  inputField(
                    'Consultation Fee (₹)',
                    feeController,
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  sectionTitle('Payment Details'),
                  inputField(
                    'UPI ID (for real ₹50 advance payments)',
                    upiController,
                    keyboard: TextInputType.emailAddress,
                  ),

                  const SizedBox(height: 15),

                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: isSaving ? null : saveProfile,
                      icon: const Icon(Icons.save),
                      label: Text(isSaving ? 'Saving...' : 'Save Profile'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
