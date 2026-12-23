import 'patient_profile.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'find_doctors.dart';

import 'package:flutter/material.dart';

import 'my_patients.dart';

import 'doctor_prescriptions.dart';

import 'patient_prescriptions.dart';

import 'doctor_availability.dart';

import 'doctor_profile.dart';

import 'clinic_profile.dart';

import 'medical_records.dart';

import 'doctor_payments.dart';

import 'doctor_upi_prompt.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://btcdoklyzyrrddtbtkfx.supabase.co',
    publishableKey: 'sb_publishable_ORNzfJ6aPBxP90BGb_nNAA_D7CoweI4',
  );

  runApp(const ClinicConnect());
}

class ClinicConnect extends StatelessWidget {
  const ClinicConnect({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ClinicConnect',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const WelcomeScreen(),
    );
  }
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5FAFA),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.local_hospital_rounded,
                size: 85,
                color: Colors.teal,
              ),
              const SizedBox(height: 20),
              const Text(
                'ClinicConnect',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.teal,
                ),
              ),
              const SizedBox(height: 10),
              const Text('Healthcare made simpler'),
              const SizedBox(height: 45),
              const Text(
                'Welcome!',
                style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              const Text('Choose how you want to continue'),
              const SizedBox(height: 30),

              SizedBox(
                width: double.infinity,
                height: 55,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AuthScreen(role: 'Patient'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.person),
                  label: const Text('Continue as Patient'),
                ),
              ),

              const SizedBox(height: 18),

              SizedBox(
                width: double.infinity,
                height: 55,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AuthScreen(role: 'Doctor'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.medical_services),
                  label: const Text('Continue as Doctor'),
                ),
              ),

              const SizedBox(height: 35),
              const Text('Your health, our priority.'),
            ],
          ),
        ),
      ),
    );
  }
}

class AuthScreen extends StatefulWidget {
  final String role;

  const AuthScreen({super.key, required this.role});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool isLogin = true;

  final nameController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final specializationController = TextEditingController();
  bool isLoading = false;

  @override
  void dispose() {
    nameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    specializationController.dispose();
    super.dispose();
  }

  Future<void> submitForm() async {
    if (emailController.text.trim().isEmpty ||
        passwordController.text.isEmpty ||
        (!isLogin && nameController.text.trim().isEmpty) ||
        (!isLogin &&
            widget.role == 'Doctor' &&
            specializationController.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill all required fields')),
      );
      return;
    }

    if (passwordController.text.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password must be at least 6 characters')),
      );
      return;
    }

    setState(() => isLoading = true);

    final supabase = Supabase.instance.client;

    try {
      if (isLogin) {
        final response = await supabase.auth.signInWithPassword(
          email: emailController.text.trim(),
          password: passwordController.text,
        );

        final user = response.user;

        if (user == null) {
          throw Exception('Login failed. Please try again.');
        }

        final profile = await supabase
            .from('profiles')
            .select('role')
            .eq('id', user.id)
            .single();

        final actualRole = profile['role'].toString();
        final selectedRole = widget.role.toLowerCase();

        if (actualRole != selectedRole) {
          await supabase.auth.signOut();
          throw Exception(
            'This account is registered as $actualRole. '
            'Please select the correct account type.',
          );
        }

        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => widget.role == 'Patient'
                ? const PatientDashboard()
                : const DoctorDashboard(),
          ),
        );
      } else {
        await supabase.auth.signUp(
          email: emailController.text.trim(),
          password: passwordController.text,
          data: {
            'full_name': nameController.text.trim(),
            'role': widget.role.toLowerCase(),
            if (widget.role == 'Doctor')
              'specialization': specializationController.text.trim(),
          },
        );

        if (!mounted) return;

        setState(() {
          isLogin = true;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Account created! Check your email if confirmation is required, '
              'then log in.',
            ),
          ),
        );
      }
    } on AuthException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5FAFA),
      appBar: AppBar(
        title: Text('${widget.role} Account'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                widget.role == 'Patient'
                    ? Icons.person
                    : Icons.medical_services,
                size: 75,
                color: Colors.teal,
              ),

              const SizedBox(height: 20),

              Text(
                isLogin
                    ? '${widget.role} Login'
                    : '${widget.role} Registration',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 30),

              if (!isLogin)
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',

                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder(),
                  ),
                ),

              if (!isLogin && widget.role == 'Doctor')
                TextField(
                  controller: specializationController,
                  decoration: const InputDecoration(
                    labelText: 'Specialization',
                    prefixIcon: Icon(Icons.medical_services),
                    border: OutlineInputBorder(),
                  ),
                ),

              if (!isLogin && widget.role == 'Doctor')
                const SizedBox(height: 18),

              if (!isLogin) const SizedBox(height: 18),

              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email Address',
                  prefixIcon: Icon(Icons.email),
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 18),

              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  prefixIcon: Icon(Icons.lock),
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 25),

              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: isLoading ? null : submitForm,
                  child: isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : Text(
                          isLogin ? 'Login' : 'Create Account',
                          style: const TextStyle(fontSize: 17),
                        ),
                ),
              ),

              const SizedBox(height: 15),

              TextButton(
                onPressed: () {
                  setState(() {
                    isLogin = !isLogin;
                  });
                },
                child: Text(
                  isLogin
                      ? 'New here? Create an account'
                      : 'Already registered? Login',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PatientDashboard extends StatelessWidget {
  const PatientDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClinicConnect'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
            'Welcome, Patient!',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text('Your personal healthcare dashboard'),
          const SizedBox(height: 24),

          dashboardCard(
            context,
            Icons.search,
            'Find Doctors',
            'Search doctors by speciality',
            const FindDoctorsScreen(),
          ),

          dashboardCard(
            context,
            Icons.calendar_month,
            'My Appointments',
            'View appointment status',
            const MyAppointmentsScreen(),
          ),

          dashboardCard(
            context,
            Icons.folder,
            'Medical Records',
            'Access your medical documents',
            const MedicalRecordsScreen(),
          ),

          dashboardCard(
            context,
            Icons.medication,
            'Prescriptions',
            'View your prescriptions',
            const PatientPrescriptionsScreen(),
          ),

          dashboardCard(
            context,
            Icons.person,
            'My Profile',
            'Manage your personal information',
            const PatientProfileScreen(),
          ),
        ],
      ),
    );
  }
}

class DoctorDashboard extends StatefulWidget {
  const DoctorDashboard({super.key});

  @override
  State<DoctorDashboard> createState() => _DoctorDashboardState();
}

class _DoctorDashboardState extends State<DoctorDashboard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        promptDoctorUpiIfMissing(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClinicConnect Doctor'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
            'Welcome, Doctor!',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text('Manage your clinic and appointments'),
          const SizedBox(height: 24),

          dashboardCard(
            context,
            Icons.calendar_month,
            'Appointment Requests',
            'Approve or reject appointments',
            const DoctorRequestsScreen(),
          ),

          dashboardCard(
            context,
            Icons.people,
            'My Patients',
            'View your patients',
            const MyPatientsScreen(),
          ),

          dashboardCard(
            context,
            Icons.local_hospital,
            'Clinic Profile',
            'Manage clinic details',
            const ClinicProfileScreen(),
          ),

          dashboardCard(
            context,
            Icons.access_time,
            'Availability',
            'Manage consultation timings',
            const DoctorAvailabilityScreen(),
          ),

          dashboardCard(
            context,
            Icons.receipt_long,
            'Prescriptions',
            'Create and manage prescriptions',
            const DoctorPrescriptionsScreen(),
          ),

          dashboardCard(
            context,
            Icons.payments,
            'Payments & Payouts',
            'Track received payments and payout balance',
            const DoctorPaymentsScreen(),
          ),

          dashboardCard(
            context,
            Icons.person,
            'My Profile',
            'Manage your professional details',
            const DoctorEditProfileScreen(),
          ),
        ],
      ),
    );
  }
}

Widget dashboardCard(
  BuildContext context,
  IconData icon,
  String title,
  String subtitle,
  Widget screen,
) {
  return Card(
    margin: const EdgeInsets.only(bottom: 13),
    child: ListTile(
      contentPadding: const EdgeInsets.all(12),
      leading: Icon(icon, color: Colors.teal, size: 30),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => screen),
        );
      },
    ),
  );
}

class FeatureComingSoonScreen extends StatelessWidget {
  final String title;

  const FeatureComingSoonScreen({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.construction, size: 65, color: Colors.teal),
            const SizedBox(height: 15),
            Text(
              title,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text('This feature is under development.'),
          ],
        ),
      ),
    );
  }
}
