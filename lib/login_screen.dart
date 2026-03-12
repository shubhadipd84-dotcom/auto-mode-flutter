import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app_links/app_links.dart';
import 'dart:async';

import 'driver_dashboard.dart';
import 'passenger_dashboard.dart';
import 'profile_setup_screen.dart';
import 'main.dart'; // Access to PendingApprovalScreen

class LoginScreen extends StatefulWidget {
  final String role;
  LoginScreen({required this.role});

  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  late AppLinks _appLinks;
  StreamSubscription<Uri>? _linkSubscription;
  bool isLoading = false;
  bool isSent = false;

  @override
  void initState() {
    super.initState();
    _initDeepLinkListener();
  }

  void _initDeepLinkListener() {
    _appLinks = AppLinks();
    _linkSubscription = _appLinks.uriLinkStream.listen((Uri? uri) {
      if (uri != null) {
        _handleLink(uri.toString());
      }
    });
  }

  Future<void> _handleLink(String link) async {
    if (FirebaseAuth.instance.isSignInWithEmailLink(link)) {
      setState(() => isLoading = true);
      try {
        String email = _emailController.text.trim();
        if (email.isEmpty) {
          SharedPreferences prefs = await SharedPreferences.getInstance();
          email = prefs.getString('emailForSignIn') ?? "";
        }

        if (email.isNotEmpty) {
          UserCredential userCredential = await FirebaseAuth.instance
              .signInWithEmailLink(email: email, emailLink: link);
          SharedPreferences prefs = await SharedPreferences.getInstance();
          await prefs.remove('emailForSignIn');

          if (userCredential.user != null) {
            _navigateBasedOnProfile(userCredential.user!);
          }
        }
      } catch (e) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text("Login Failed: $e")));
        setState(() => isLoading = false);
      }
    }
  }

  Future<void> _navigateBasedOnProfile(User user) async {
    // FIX: SAVE ROLE PERSISTENTLY
    SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_role', widget.role);

    String collection = widget.role == 'driver' ? 'drivers' : 'passengers';
    DocumentSnapshot doc = await FirebaseFirestore.instance
        .collection(collection)
        .doc(user.uid)
        .get();

    if (doc.exists) {
      if (widget.role == 'driver') {
        bool isApproved = doc['is_approved'] ?? false;
        if (isApproved) {
          Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (c) => DriverDashboard()),
              (r) => false);
        } else {
          Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (c) => PendingApprovalScreen()),
              (r) => false);
        }
      } else {
        Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (c) => PassengerDashboard()),
            (r) => false);
      }
    } else {
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
              builder: (c) =>
                  ProfileSetupScreen(user: user, role: widget.role)),
          (r) => false);
    }
  }

  void _sendMagicLink() async {
    String email = _emailController.text.trim();
    if (email.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Enter a valid email")));
      return;
    }
    setState(() => isLoading = true);
    try {
      var acs = ActionCodeSettings(
        url: 'https://backend-d7d6f.firebaseapp.com/login',
        handleCodeInApp: true,
        iOSBundleId: 'com.example.driver_app',
        androidPackageName: 'com.example.driver_app',
        androidInstallApp: true,
        androidMinimumVersion: '12',
      );
      await FirebaseAuth.instance
          .sendSignInLinkToEmail(email: email, actionCodeSettings: acs);

      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('emailForSignIn', email);
      await prefs.setString('roleForSignIn', widget.role);

      setState(() {
        isSent = true;
        isLoading = false;
      });
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Error: ${e.toString()}")));
      setState(() => isLoading = false);
    }
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading && isSent)
      return Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(title: Text("${widget.role.toUpperCase()} LOGIN")),
      body: Padding(
        padding: EdgeInsets.all(24),
        child: isSent
            ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.mark_email_read, size: 100, color: Colors.green),
                SizedBox(height: 20),
                Text("Check your Email!",
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                Text("Click the link sent to ${_emailController.text}",
                    textAlign: TextAlign.center),
                SizedBox(height: 30),
                OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text("Go Back"))
              ])
            : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.password, size: 60, color: Colors.grey),
                Text("Passwordless Login",
                    style:
                        TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                SizedBox(height: 30),
                TextField(
                    controller: _emailController,
                    decoration: InputDecoration(
                        labelText: "Enter your Email",
                        prefixIcon: Icon(Icons.email))),
                SizedBox(height: 20),
                SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: isLoading ? null : _sendMagicLink,
                      child: isLoading
                          ? CircularProgressIndicator(color: Colors.white)
                          : Text("SEND MAGIC LINK"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue[900]),
                    )),
              ]),
      ),
    );
  }
}
