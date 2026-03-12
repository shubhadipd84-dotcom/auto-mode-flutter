import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'passenger_dashboard.dart';

class PassengerRegisterScreen extends StatefulWidget {
  const PassengerRegisterScreen({super.key});

  @override
  _PassengerRegisterScreenState createState() =>
      _PassengerRegisterScreenState();
}

class _PassengerRegisterScreenState extends State<PassengerRegisterScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  bool codeSent = false;
  String? verificationId;
  bool isLoading = false;

  Future<void> _verifyPhone() async {
    if (_name.text.isEmpty || _phone.text.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Enter Name and 10-digit Phone")),
      );
      return;
    }
    setState(() => isLoading = true);

    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: '+91${_phone.text.trim()}',
      verificationCompleted: (c) async {
        await FirebaseAuth.instance.signInWithCredential(c);
        _saveUser();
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
      await FirebaseAuth.instance.signInWithCredential(
        PhoneAuthProvider.credential(
          verificationId: verificationId!,
          smsCode: _otp.text.trim(),
        ),
      );
      _saveUser();
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Wrong OTP")));
    }
  }

  void _saveUser() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_role', 'passenger');

      // CREATE PROFILE
      await FirebaseFirestore.instance
          .collection('passengers')
          .doc(user.uid)
          .set({
            'name': _name.text,
            'phone': _phone.text,
            'created_at': DateTime.now(),
          });

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (c) => PassengerDashboard()),
        (r) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Passenger Registration"),
        backgroundColor: Colors.blueAccent,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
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
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: "Mobile",
                  prefixText: "+91 ",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 15),
              ElevatedButton(
                onPressed: isLoading ? null : _verifyPhone,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                ),
                child: Text("GET OTP"),
              ),
            ] else ...[
              TextField(
                controller: _otp,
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
                child: Text("REGISTER"),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
