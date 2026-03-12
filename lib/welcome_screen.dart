import 'package:flutter/material.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.commute, size: 100, color: Colors.blue[900]),
            SizedBox(height: 40),
            Text(
              "Welcome to Auto Mode",
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 10),
            Text(
              "Please choose your role to continue",
              style: TextStyle(color: Colors.grey[600]),
            ),
            SizedBox(height: 50),

            // PASSENGER BUTTON
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton.icon(
                icon: Icon(Icons.person),
                label: Text("Login as Passenger"),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (c) => LoginScreen(role: 'passenger'),
                  ),
                ),
              ),
            ),
            SizedBox(height: 20),

            // DRIVER BUTTON
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton.icon(
                icon: Icon(Icons.electric_rickshaw),
                label: Text("Login as Driver"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green[700],
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (c) => LoginScreen(role: 'driver'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
