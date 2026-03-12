import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'passenger_dashboard.dart';
import 'passenger_register_screen.dart'; // LINK TO REGISTER

class PassengerLoginScreen extends StatefulWidget {
  const PassengerLoginScreen({super.key});

  @override
  _PassengerLoginScreenState createState() => _PassengerLoginScreenState();
}

class _PassengerLoginScreenState extends State<PassengerLoginScreen> {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  bool codeSent = false;
  String? verificationId;
  bool isLoading = false;

  Future<void> _checkAndLogin() async {
    String phone = _phone.text.trim();
    if (phone.length != 10) return;
    setState(() => isLoading = true);

    // 1. CHECK IF REGISTERED
    await FirebaseFirestore.instance
        .collection('passengers')
        .doc(FirebaseAuth.instance.currentUser?.uid)
        .get();
    // Ideally we check by phone, but Firestore auth is needed first.
    // Flow: Auth -> Check DB -> If no doc, force Register.

    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: '+91$phone',
      verificationCompleted: (c) async {
        await FirebaseAuth.instance.signInWithCredential(c);
        _navigatePassenger();
      },
      verificationFailed: (e) {
        setState(() => isLoading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message!)));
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
      _navigatePassenger();
    } catch (e) {
      setState(() => isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Wrong OTP")));
    }
  }

  void _navigatePassenger() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      var doc = await FirebaseFirestore.instance
          .collection('passengers')
          .doc(user.uid)
          .get();
      if (doc.exists) {
        // SUCCESS: LOGIN
        SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setString('user_role', 'passenger');
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (c) => PassengerDashboard()),
          (r) => false,
        );
      } else {
        // FAIL: NOT REGISTERED
        await FirebaseAuth.instance.signOut();
        setState(() {
          isLoading = false;
          codeSent = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Number not found! Please Register first."),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Passenger Login"),
        backgroundColor: Colors.blue,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.person, size: 80, color: Colors.blue),
            const SizedBox(height: 20),
            if (!codeSent) ...[
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: "Mobile Number",
                  prefixText: "+91 ",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 15),
              ElevatedButton(
                onPressed: isLoading ? null : _checkAndLogin,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                ),
                child: isLoading
                    ? CircularProgressIndicator(color: Colors.white)
                    : Text("LOGIN"),
              ),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (c) => PassengerRegisterScreen()),
                ),
                child: const Text("New Passenger? Register Here"),
              ),
            ] else ...[
              TextField(
                controller: _otp,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "OTP",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 15),
              ElevatedButton(
                onPressed: _verifyOTP,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                ),
                child: Text("VERIFY & ENTER"),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
