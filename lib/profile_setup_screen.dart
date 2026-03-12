import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'driver_dashboard.dart';
import 'passenger_dashboard.dart';
import 'welcome_screen.dart';

class ProfileSetupScreen extends StatefulWidget {
  final User user;
  final String role;

  ProfileSetupScreen({required this.user, required this.role});

  @override
  _ProfileSetupScreenState createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _autoController = TextEditingController();
  bool isLoading = false;

  void _saveProfile() async {
    setState(() => isLoading = true);
    String name = _nameController.text.trim();
    String phone = _phoneController.text.trim();
    String auto = _autoController.text.trim().toUpperCase();

    // 1. Validation
    if (name.isEmpty || phone.isEmpty) {
      _showError("Fill all fields");
      return;
    }
    if (widget.role == 'driver' && auto.isEmpty) {
      _showError("Auto Number required");
      return;
    }

    try {
      // 2. Uniqueness Check
      String collection = widget.role == 'driver' ? 'drivers' : 'passengers';

      var query = await FirebaseFirestore.instance
          .collection(collection)
          .where('phone', isEqualTo: phone)
          .get();
      if (query.docs.isNotEmpty) {
        _showError("This phone number is already registered.");
        return;
      }

      if (widget.role == 'driver') {
        var autoQuery = await FirebaseFirestore.instance
            .collection('drivers')
            .where('auto_number', isEqualTo: auto)
            .get();
        if (autoQuery.docs.isNotEmpty) {
          _showError("Auto Number already taken.");
          return;
        }
      }

      // 3. Save Data
      await FirebaseFirestore.instance
          .collection(collection)
          .doc(widget.user.uid)
          .set({
        'uid': widget.user.uid,
        'email': widget.user.email,
        'name': name,
        'phone': phone,
        'role': widget.role,
        'created_at': DateTime.now(),
        // Driver specific fields
        if (widget.role == 'driver') ...{
          'auto_number': auto,
          'is_approved': false, // Requires Admin to change this to true
          'is_online': false,
          'latitude': 0.0,
          'longitude': 0.0
        }
      });

      // 4. Navigate
      if (widget.role == 'driver') {
        // Driver -> Goes to Pending Screen
        Navigator.pushReplacement(context,
            MaterialPageRoute(builder: (c) => PendingApprovalScreen()));
      } else {
        // Passenger -> Goes to Dashboard
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (c) => PassengerDashboard()));
      }
    } catch (e) {
      _showError("Error: $e");
    }
  }

  void _showError(String msg) {
    setState(() => isLoading = false);
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Complete Profile")),
      body: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          children: [
            Text("Welcome! Please finish your ${widget.role} profile.",
                style: TextStyle(fontSize: 16)),
            SizedBox(height: 20),
            TextField(
                controller: _nameController,
                decoration: InputDecoration(
                    labelText: "Full Name", border: OutlineInputBorder())),
            SizedBox(height: 15),
            TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                    labelText: "Phone Number", border: OutlineInputBorder())),
            if (widget.role == 'driver') ...[
              SizedBox(height: 15),
              TextField(
                  controller: _autoController,
                  decoration: InputDecoration(
                      labelText: "Auto Number (WB-XX-XXXX)",
                      border: OutlineInputBorder())),
            ],
            SizedBox(height: 25),
            ElevatedButton(
              onPressed: isLoading ? null : _saveProfile,
              child: isLoading
                  ? CircularProgressIndicator(color: Colors.white)
                  : Text("SAVE & CONTINUE"),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue[900],
                  minimumSize: Size(double.infinity, 50)),
            )
          ],
        ),
      ),
    );
  }
}

// --- THIS WAS MISSING: THE PENDING SCREEN ---
class PendingApprovalScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.hourglass_empty, size: 80, color: Colors.orange),
            SizedBox(height: 20),
            Text("Approval Pending",
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            SizedBox(height: 15),
            Text(
              "Your driver account has been created.\n\nPlease contact the Admin to approve your account before you can start driving.",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.grey[600]),
            ),
            SizedBox(height: 40),
            OutlinedButton(
              onPressed: () async {
                await FirebaseAuth.instance.signOut();
                Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (c) => WelcomeScreen()),
                    (r) => false);
              },
              child: Text("Logout"),
            )
          ],
        ),
      ),
    );
  }
}
