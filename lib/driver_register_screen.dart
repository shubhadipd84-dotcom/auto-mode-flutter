import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'driver_dashboard.dart';

class DriverRegisterScreen extends StatefulWidget {
  const DriverRegisterScreen({super.key});

  @override
  _DriverRegisterScreenState createState() => _DriverRegisterScreenState();
}

class _DriverRegisterScreenState extends State<DriverRegisterScreen> {
  final _name = TextEditingController();
  final _auto = TextEditingController();
  final _phone = TextEditingController();
  final _otp = TextEditingController();

  bool codeSent = false;
  String? verificationId;
  bool isLoading = false;

  Future<void> _verifyAndRegister() async {
    if (_name.text.isEmpty || _auto.text.isEmpty || _phone.text.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please fill all fields correctly")),
      );
      return;
    }

    setState(() => isLoading = true);
    String phone = _phone.text.trim();

    try {
      // 1. GATEKEEPER: Check if Admin Approved
      var approvalDoc = await FirebaseFirestore.instance
          .collection('approved_drivers')
          .doc(phone)
          .get();
      if (!approvalDoc.exists) {
        setState(() => isLoading = false);
        _showErrorDialog(
          "Access Denied 🚫",
          "Your number is not approved by Admin.\nContact Admin to join.",
        );
        return;
      }

      // 2. UNIQUENESS: Check if already registered
      var existingDriver = await FirebaseFirestore.instance
          .collection('drivers')
          .where('phone', isEqualTo: phone)
          .get();
      if (existingDriver.docs.isNotEmpty) {
        setState(() => isLoading = false);
        _showErrorDialog(
          "Error",
          "Mobile Number already registered! Please Login.",
        );
        return;
      }

      var existingAuto = await FirebaseFirestore.instance
          .collection('drivers')
          .where('auto_number', isEqualTo: _auto.text.trim())
          .get();
      if (existingAuto.docs.isNotEmpty) {
        setState(() => isLoading = false);
        _showErrorDialog("Error", "Auto Number already registered!");
        return;
      }

      // 3. SEND OTP
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: '+91$phone',
        verificationCompleted: (c) async {
          await FirebaseAuth.instance.signInWithCredential(c);
          _saveUser();
        },
        verificationFailed: (e) {
          setState(() => isLoading = false);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text("OTP Error: ${e.message}")));
        },
        codeSent: (id, token) {
          setState(() {
            codeSent = true;
            verificationId = id;
            isLoading = false;
          });
        },
        codeAutoRetrievalTimeout: (id) {},
      );
    } catch (e) {
      setState(() => isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  void _verifyOTP() async {
    try {
      setState(() => isLoading = true);
      await FirebaseAuth.instance.signInWithCredential(
        PhoneAuthProvider.credential(
          verificationId: verificationId!,
          smsCode: _otp.text.trim(),
        ),
      );
      _saveUser();
    } catch (e) {
      setState(() => isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Wrong OTP")));
    }
  }

  void _saveUser() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance.collection('drivers').doc(user.uid).set({
        'name': _name.text.trim(),
        'auto_number': _auto.text.trim().toUpperCase(),
        'phone': _phone.text.trim(),
        'created_at': DateTime.now(),
        'route_points': [],
        'is_online': false,
      });
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (c) => DriverDashboard()),
        (r) => false,
      );
    }
  }

  void _showErrorDialog(String title, String content) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Driver Registration"),
        backgroundColor: Colors.green,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.drive_eta, size: 80, color: Colors.green),
            const SizedBox(height: 20),
            if (!codeSent) ...[
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: "Full Name",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _auto,
                decoration: const InputDecoration(
                  labelText: "Auto Number (e.g. WB-01-1234)",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: "Mobile",
                  prefixText: "+91 ",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: isLoading ? null : _verifyAndRegister,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  backgroundColor: Colors.green,
                ),
                child: isLoading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text("VERIFY & REGISTER"),
              ),
            ] else ...[
              Text("Enter OTP sent to ${_phone.text}"),
              TextField(
                controller: _otp,
                decoration: const InputDecoration(
                  labelText: "OTP",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _verifyOTP,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  backgroundColor: Colors.green,
                ),
                child: const Text("CONFIRM"),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
