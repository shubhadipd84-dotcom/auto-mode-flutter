import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:app_links/app_links.dart';
import 'package:shared_preferences/shared_preferences.dart'; // To remember Role
import 'dart:async';

import 'firebase_options.dart';
import 'welcome_screen.dart';
import 'driver_dashboard.dart';
import 'passenger_dashboard.dart';
import 'profile_setup_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(MyApp());
}

class DefaultFirebaseOptions {
  static FirebaseOptions? get currentPlatform => null;
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Auto Mode',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          filled: true,
          fillColor: Colors.grey[50],
        ),
      ),
      home: LocationGuard(),
    );
  }
}

class LocationGuard extends StatefulWidget {
  @override
  _LocationGuardState createState() => _LocationGuardState();
}

class _LocationGuardState extends State<LocationGuard> {
  bool? _hasPermission;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      setState(() => _hasPermission = false);
      return;
    }
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        setState(() => _hasPermission = false);
        return;
      }
    }
    if (permission == LocationPermission.deniedForever) {
      setState(() => _hasPermission = false);
      return;
    }
    setState(() => _hasPermission = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_hasPermission == null)
      return Scaffold(body: Center(child: CircularProgressIndicator()));

    if (_hasPermission == false) {
      return Scaffold(
        body: Padding(
          padding: EdgeInsets.all(30),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.location_off, size: 80, color: Colors.red),
              SizedBox(height: 20),
              Text("Location Required",
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              SizedBox(height: 10),
              ElevatedButton(
                onPressed: () async {
                  await Geolocator.openAppSettings();
                  _checkPermission();
                },
                child: Text("OPEN SETTINGS"),
              ),
              TextButton(
                  onPressed: _checkPermission, child: Text("I have enabled it"))
            ],
          ),
        ),
      );
    }
    return AuthCheck();
  }
}

class AuthCheck extends StatefulWidget {
  @override
  _AuthCheckState createState() => _AuthCheckState();
}

class _AuthCheckState extends State<AuthCheck> {
  late AppLinks _appLinks;
  StreamSubscription<Uri>? _linkSubscription;
  bool isProcessingLink = false;

  @override
  void initState() {
    super.initState();
    _initDeepLinkListener();
    _checkCurrentUser();
  }

  void _initDeepLinkListener() {
    _appLinks = AppLinks();
    _appLinks.getInitialLink().then((uri) {
      if (uri != null) _handleLink(uri.toString());
    });
    _linkSubscription = _appLinks.uriLinkStream.listen((Uri? uri) {
      if (uri != null) _handleLink(uri.toString());
    });
  }

  Future<void> _handleLink(String link) async {
    if (isProcessingLink) return;
    if (FirebaseAuth.instance.isSignInWithEmailLink(link)) {
      setState(() => isProcessingLink = true);
      try {
        SharedPreferences prefs = await SharedPreferences.getInstance();
        String? email = prefs.getString('emailForSignIn');
        String role = prefs.getString('roleForSignIn') ?? 'passenger';

        if (email != null) {
          UserCredential userCredential = await FirebaseAuth.instance
              .signInWithEmailLink(email: email, emailLink: link);
          User user = userCredential.user!;
          await prefs.remove('emailForSignIn');
          _navigateBasedOnProfile(user, role);
        }
      } catch (e) {
        print("Link Error: $e");
        setState(() => isProcessingLink = false);
      }
    }
  }

  // --- FIX 1: CHECK LAST ROLE ---
  Future<void> _checkCurrentUser() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      String? lastRole = prefs.getString('last_role'); // Check memory

      if (lastRole == 'driver') {
        _navigateBasedOnProfile(user, 'driver');
      } else if (lastRole == 'passenger') {
        _navigateBasedOnProfile(user, 'passenger');
      } else {
        // Fallback: Check Driver collection first
        DocumentSnapshot dDoc = await FirebaseFirestore.instance
            .collection('drivers')
            .doc(user.uid)
            .get();
        if (dDoc.exists) {
          _navigateBasedOnProfile(user, 'driver');
        } else {
          _navigateBasedOnProfile(user, 'passenger');
        }
      }
    } else {
      await Future.delayed(Duration(seconds: 1));
      if (!isProcessingLink) {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (c) => WelcomeScreen()));
      }
    }
  }

  Future<void> _navigateBasedOnProfile(User user, String role) async {
    // SAVE THE ACTIVE ROLE TO MEMORY
    SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_role', role);

    String collection = role == 'driver' ? 'drivers' : 'passengers';
    DocumentSnapshot doc = await FirebaseFirestore.instance
        .collection(collection)
        .doc(user.uid)
        .get();

    if (doc.exists) {
      if (role == 'driver') {
        bool isApproved = doc['is_approved'] ?? false;
        if (isApproved) {
          Navigator.pushReplacement(
              context, MaterialPageRoute(builder: (c) => DriverDashboard()));
        } else {
          Navigator.pushReplacement(context,
              MaterialPageRoute(builder: (c) => PendingApprovalScreen()));
        }
      } else {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (c) => PassengerDashboard()));
      }
    } else {
      Navigator.pushReplacement(
          context,
          MaterialPageRoute(
              builder: (c) => ProfileSetupScreen(user: user, role: role)));
    }
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}
