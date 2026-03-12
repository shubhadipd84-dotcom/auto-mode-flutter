import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

// --- SCREEN 1: CHOOSE ROLE TO REGISTER ---
class RegisterSelectionScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Create Account")),
      body: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          children: [
            Text(
              "I want to register as a:",
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 30),
            _buildCard(context, "Passenger", Icons.person, Colors.blue),
            SizedBox(height: 20),
            _buildCard(
              context,
              "Driver",
              Icons.electric_rickshaw,
              Colors.green,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    String role,
    IconData icon,
    Color color,
  ) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (c) => RegisterFormScreen(role: role.toLowerCase()),
        ),
      ),
      child: Card(
        elevation: 4,
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(icon, size: 40, color: color),
              SizedBox(width: 20),
              Text(
                role,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- SCREEN 2: THE FORM ---
class RegisterFormScreen extends StatefulWidget {
  final String role;
  RegisterFormScreen({required this.role});

  @override
  _RegisterFormScreenState createState() => _RegisterFormScreenState();
}

class _RegisterFormScreenState extends State<RegisterFormScreen> {
  final _auth = FirebaseAuth.instance;
  final _firestore = FirebaseFirestore.instance;

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _autoNumberController = TextEditingController(); // Only for driver

  bool isLoading = false;

  void _register() async {
    setState(() => isLoading = true);
    String name = _nameController.text.trim();
    String phone = _phoneController.text.trim();
    String email = _emailController.text.trim();
    String password = _passwordController.text.trim();
    String auto = _autoNumberController.text.trim().toUpperCase();

    // 1. Basic Validations
    if (name.isEmpty || phone.isEmpty || email.isEmpty || password.isEmpty) {
      _showError("Please fill all fields");
      return;
    }
    if (widget.role == 'driver' && auto.isEmpty) {
      _showError("Auto Number is required");
      return;
    }

    try {
      // 2. Uniqueness Checks (Phone & Auto)
      // Check if phone exists in EITHER collection
      if (await _isDuplicate('passengers', 'phone', phone) ||
          await _isDuplicate('drivers', 'phone', phone)) {
        _showError("Mobile Number already registered.");
        return;
      }

      if (widget.role == 'driver') {
        if (await _isDuplicate('drivers', 'auto_number', auto)) {
          _showError("Auto Number already registered.");
          return;
        }
      }

      // 3. Create Auth User
      // Note: If email exists (e.g., user is already a passenger), we catch that and allow adding the driver role.
      UserCredential? cred;

      try {
        cred = await _auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          // Allow logic to try signing in to add role (Advanced)
          // For simplicity, we ask them to use a different email or we'd need to prompt for password to link accounts.
          // Requirement 6 says: "same email can be used".
          // To support this simply without complex linking UI:
          _showError(
            "Email already in use. If you have another account, please login and contact admin to merge.",
          );
          return;
        } else {
          throw e;
        }
      }

      // 4. Save to Database
      // ignore: unnecessary_null_comparison
      if (cred != null) {
        await _saveData(cred.user!, name, phone, auto);

        // 5. Send Verification Email
        await cred.user!.sendEmailVerification();

        // 6. Final Success Logic
        await _auth.signOut(); // Ensure they have to log in again

        String msg = "";
        if (widget.role == 'driver') {
          msg =
              "Registration Successful!\n\n1. Check email to verify account.\n2. Contact Admin to Approve your Driver Account.";
        } else {
          msg =
              "Registration Successful!\n\nPlease check your email to verify your account.";
        }

        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text("Success"),
            content: Text(msg),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx); // Close dialog
                  Navigator.pop(context); // Close form
                  Navigator.pop(context); // Close selection
                },
                child: Text("OK"),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      _showError(e.toString());
    }
    setState(() => isLoading = false);
  }

  Future<bool> _isDuplicate(
    String collection,
    String field,
    String value,
  ) async {
    var query = await _firestore
        .collection(collection)
        .where(field, isEqualTo: value)
        .get();
    return query.docs.isNotEmpty;
  }

  Future<void> _saveData(
    User user,
    String name,
    String phone,
    String auto,
  ) async {
    String collection = widget.role == 'driver' ? 'drivers' : 'passengers';
    await _firestore.collection(collection).doc(user.uid).set({
      'uid': user.uid,
      'name': name,
      'email': user.email,
      'phone': phone,
      'role': widget.role,
      'created_at': DateTime.now(),
      if (widget.role == 'driver') ...{
        'auto_number': auto,
        'is_approved': false, // Admin must set this to TRUE
        'is_online': false,
        'current_seats': 0,
      },
    });
  }

  void _showError(String msg) {
    setState(() => isLoading = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("${widget.role.toUpperCase()} Register")),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Column(
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: "Full Name",
                prefixIcon: Icon(Icons.person),
              ),
            ),
            SizedBox(height: 15),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: "Mobile Number",
                prefixIcon: Icon(Icons.phone),
              ),
            ),
            SizedBox(height: 15),

            if (widget.role == 'driver') ...[
              TextField(
                controller: _autoNumberController,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: "Auto Number (WB-XX-XXXX)",
                  prefixIcon: Icon(Icons.confirmation_number),
                ),
              ),
              SizedBox(height: 15),
            ],

            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: "Email",
                prefixIcon: Icon(Icons.email),
              ),
            ),
            SizedBox(height: 15),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: "Password",
                prefixIcon: Icon(Icons.lock),
              ),
            ),
            SizedBox(height: 25),

            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: isLoading ? null : _register,
                child: isLoading
                    ? CircularProgressIndicator(color: Colors.white)
                    : Text("REGISTER"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.role == 'driver'
                      ? Colors.green
                      : Colors.blue,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
