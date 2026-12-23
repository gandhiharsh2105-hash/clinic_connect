# 🏥 ClinicConnect – Smart Clinic Management & Appointment Booking App

**ClinicConnect** is a Flutter-based healthcare application designed to connect patients with independent clinics and doctors. It simplifies appointment booking, patient management, medical records, and clinic operations through a single digital platform.

The application provides separate interfaces for patients and doctors, making healthcare services more accessible and clinic management more efficient.

## 🚀 Key Features

### 👨‍⚕️ Doctor Module
- Doctor registration and login.
- Doctor dashboard.
- Manage appointment requests.
- Approve or reject patient appointments.
- View patient details.
- Access patient medical records.
- Manage prescriptions.
- Track appointment and payment status.

### 🧑 Patient Module
- Patient registration and login.
- Browse available doctors.
- Search doctors based on medical requirements.
- View doctor availability.
- Request appointments.
- Track appointment status.
- View medical records and prescriptions.
- Manage patient profile.

### 💳 Payment Module
- Fake payment integration for testing.
- Payment flow after doctor approval.
- Payment status tracking.
- Real payment gateway planned for future development.

## 🛠️ Technology Stack

| Technology | Purpose |
|---|---|
| Flutter | Frontend development |
| Dart | Programming language |
| Supabase | Backend and database |
| PostgreSQL | Database |
| Supabase Auth | User authentication |
| VS Code | Development environment |
| Git & GitHub | Version control |

## 🗄️ Database & Backend

ClinicConnect uses Supabase as its backend service.

Key backend functionalities include:
- User authentication.
- Patient and doctor data management.
- Appointment management.
- Doctor approval workflow.
- Medical records management.
- Prescription management.
- Payment status management.
- Row Level Security (RLS).

## 📱 Application Workflow

1. User registers or logs in.
2. Patient searches for available doctors.
3. Patient selects a doctor and requests an appointment.
4. Doctor receives the appointment request.
5. Doctor approves or rejects the request.
6. After approval, the patient proceeds to the test payment flow.
7. Appointment and payment information are maintained in the database.

## ⚙️ Installation & Setup

### Prerequisites
- Flutter SDK
- Dart SDK
- Android Studio or VS Code
- Supabase account
- Android device or emulator

### Steps

**1. Clone the repository**

```bash
git clone https://github.com/gandhiharsh2105-hash/clinic_connect.git
```

**2. Navigate to the project**

```bash
cd clinic_connect
```

**3. Install dependencies**

```bash
flutter pub get
```

**4. Configure Supabase**

Set up your Supabase project and configure the project URL and API key in the application's Supabase initialization.

Do not upload private keys, passwords, or service-role credentials to GitHub.

**5. Run the application**

```bash
flutter run
```

## 🗺️ Future Improvements

- Integration of a real payment gateway.
- Push notifications for appointment updates.
- Online doctor consultation.
- Advanced medical record management.
- Improved doctor and patient dashboards.
- Appointment reminders.
- Enhanced clinic analytics.

## 🎯 Project Objective

The main objective of ClinicConnect is to digitize appointment booking and basic clinic management for independent healthcare providers while providing patients with a convenient way to discover doctors and manage their appointments.

## 👨‍💻 Developer

**Harsh Gandhi**

GitHub: [@gandhiharsh2105-hash](https://github.com/gandhiharsh2105-hash)

---

⭐ If you find this project interesting, consider giving the repository a star!

**ClinicConnect – Connecting Patients with Better Healthcare.**
