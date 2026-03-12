import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'route_setup_screen.dart';
import 'login_screen.dart';
import 'map_config.dart';

class DriverDashboard extends StatefulWidget {
  @override
  _DriverDashboardState createState() => _DriverDashboardState();
}

class _DriverDashboardState extends State<DriverDashboard> {
  final MapController _mapController = MapController();
  LatLng mapCenter = LatLng(22.7674, 88.3883);

  int totalCapacity = 5;
  int availableSeats = 5;
  bool isOnline = false;

  String driverName = "Driver";
  String myPhone = "";
  String autoNumber = "";
  String routeCode = "NONE";
  String routeStart = "";
  String routeEnd = "";
  List<LatLng> myRoute = [];
  final Distance _distance = Distance();

  Set<String> ignoredRideIds = {};
  Set<String> notifiedRequestIds = {};

  @override
  void initState() {
    super.initState();
    _checkLocationPermission();
    _fetchDriverDetails();
    _getCurrentLocation();
  }

  Future<void> _checkLocationPermission() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Please Enable Location Service")));
      return;
    }
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
  }

  Future<void> _getCurrentLocation() async {
    try {
      Position pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      if (mounted) {
        setState(() => mapCenter = LatLng(pos.latitude, pos.longitude));
        _mapController.move(mapCenter, 16.0);

        if (isOnline) {
          User? user = FirebaseAuth.instance.currentUser;
          if (user != null) {
            FirebaseFirestore.instance
                .collection('drivers')
                .doc(user.uid)
                .update({
              'latitude': pos.latitude,
              'longitude': pos.longitude,
            });
          }
        }
      }
    } catch (e) {
      print("Location Error: $e");
    }
  }

  void _refreshDashboard() {
    _fetchDriverDetails();
    _getCurrentLocation();
    setState(() {
      notifiedRequestIds.clear();
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text("Dashboard Refreshed")));
  }

  void _fetchDriverDetails() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      var doc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .get();
      if (doc.exists && mounted) {
        var data = doc.data();
        setState(() {
          driverName = data?['name'] ?? "Driver";
          myPhone = data?['phone'] ?? "";
          autoNumber = data?['auto_number'] ?? "";
          routeCode = data?['route_code'] ?? "No Code";
          routeStart = data?['route_start'] ?? "";
          routeEnd = data?['route_end'] ?? "";

          isOnline = data?['is_online'] ?? false;
          availableSeats = data?['current_seats'] ?? 5;

          if (data?['route_points'] != null) {
            List<dynamic> points = data!['route_points'];
            myRoute = points.map((p) => LatLng(p['lat'], p['lng'])).toList();
          }
        });
      }
    }
  }

  void _showConfirmation(String title, String content, VoidCallback onConfirm) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text("Cancel", style: TextStyle(color: Colors.grey))),
          ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                onConfirm();
              },
              child: Text("Yes")),
        ],
      ),
    );
  }

  void _swapRoute() {
    _showConfirmation("Swap Route?", "Do you want to reverse your direction?",
        () async {
      if (myRoute.isEmpty) return;
      setState(() {
        myRoute = myRoute.reversed.toList();
        String temp = routeStart;
        routeStart = routeEnd;
        routeEnd = temp;
      });
      User? user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        List<Map<String, double>> pointsData = myRoute
            .map((p) => {'lat': p.latitude, 'lng': p.longitude})
            .toList();
        await FirebaseFirestore.instance
            .collection('drivers')
            .doc(user.uid)
            .update({
          'route_points': pointsData,
          'route_start': routeStart,
          'route_end': routeEnd,
        });
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Route Swapped: towards $routeEnd")));
      }
    });
  }

  Future<void> _attemptGoOnline() async {
    if (myRoute.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Draw route first!")));
      return;
    }
    Position pos = await Geolocator.getCurrentPosition();
    double minD = double.infinity;
    for (LatLng p in myRoute) {
      double d = _distance.as(
          LengthUnit.Meter, LatLng(pos.latitude, pos.longitude), p);
      if (d < minD) minD = d;
    }

    if (minD > 100) {
      showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
                title: Text("Too Far!"),
                content: Text("You are ${minD.round()}m away from your route."),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx), child: Text("OK"))
                ],
              ));
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Start Ride?"),
        content: Text(
            "Driving towards $routeEnd?\nStarting with $availableSeats seats."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text("Cancel")),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() => isOnline = true);
              _updateDbStatus();
            },
            child: Text("YES, GO ONLINE"),
          ),
        ],
      ),
    );
  }

  void _updateDbStatus() {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null)
      FirebaseFirestore.instance.collection('drivers').doc(user.uid).update({
        'is_online': isOnline,
        'current_seats': availableSeats,
      });
  }

  void _addSeat() {
    if (availableSeats < totalCapacity) {
      setState(() => availableSeats++);
      _updateDbStatus();
    }
  }

  void _removeSeat() {
    if (availableSeats > 0) {
      setState(() => availableSeats--);
      _updateDbStatus();
    }
  }

  void _acceptRide(String rideId, Map<String, dynamic> data) async {
    if (data['seats_needed'] > availableSeats) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Not enough seats!")));
      return;
    }
    User? user = FirebaseAuth.instance.currentUser;

    await FirebaseFirestore.instance
        .collection('ride_requests')
        .doc(rideId)
        .update({
      'status': 'accepted',
      'driver_id': user?.uid,
      'driver_name': driverName,
      'driver_auto': autoNumber,
      'driver_phone': myPhone,
    });
    setState(() => availableSeats -= (data['seats_needed'] as int));
    _updateDbStatus();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Ride Accepted!"),
        content: Text(
            "Passenger: ${data['passenger_name'] ?? 'Unknown'}\nPhone: ${data['passenger_phone'] ?? 'Hidden'}"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text("OK")),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _launchMaps(data['pickup_lat'], data['pickup_lng']);
            },
            child: Text("NAVIGATE"),
          ),
        ],
      ),
    );
  }

  void _ignoreRide(String rideId) {
    setState(() {
      ignoredRideIds.add(rideId);
      notifiedRequestIds.add(rideId);
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text("Ride Ignored. Searching next..."),
        duration: Duration(seconds: 1)));
  }

  void _launchMaps(double lat, double lng) async {
    final Uri url = Uri.parse('google.navigation:q=$lat,$lng&mode=d');
    if (!await launchUrl(url)) throw 'Could not launch maps';
  }

  void _callPassenger(String? phone) async {
    if (phone == null || phone.isEmpty) return;
    String cleanPhone = phone.replaceAll(RegExp(r'\s+'), '');
    final Uri url = Uri.parse('tel:$cleanPhone');
    if (await canLaunchUrl(url)) await launchUrl(url);
  }

  void _endAppRide(String rideId, int seats) async {
    await FirebaseFirestore.instance
        .collection('ride_requests')
        .doc(rideId)
        .update({'status': 'completed'});
    setState(() => availableSeats += seats);
    _updateDbStatus();
  }

  void _logout() {
    _showConfirmation("Logout?", "Are you sure you want to logout?", () async {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      await FirebaseAuth.instance.signOut();
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => LoginScreen(role: '')),
          (r) => false);
    });
  }

  @override
  Widget build(BuildContext context) {
    User? currentUser = FirebaseAuth.instance.currentUser;

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        bool? confirm = await showDialog(
            context: context,
            builder: (c) => AlertDialog(
                    title: Text("Close App?"),
                    content: Text("Do you want to close and go offline?"),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: Text("No")),
                      ElevatedButton(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red),
                          onPressed: () => Navigator.pop(c, true),
                          child: Text("Yes")),
                    ]));
        if (confirm == true) {
          if (isOnline) {
            setState(() => isOnline = false);
            await FirebaseFirestore.instance
                .collection('drivers')
                .doc(currentUser?.uid)
                .update({'is_online': false});
          }
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isOnline ? "Towards $routeEnd" : "Welcome $driverName",
                  style: TextStyle(fontSize: 14)),
              Text("$autoNumber",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          backgroundColor: isOnline ? Colors.green[800] : Colors.grey[800],
          actions: [
            IconButton(icon: Icon(Icons.refresh), onPressed: _refreshDashboard),
            IconButton(icon: Icon(Icons.swap_vert), onPressed: _swapRoute),
            IconButton(
                icon: Icon(Icons.edit_road),
                onPressed: () {
                  _showConfirmation(
                      "Edit Route?", "Do you want to setup a new route?", () {
                    Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) => RouteSetupScreen()))
                        .then((_) => _fetchDriverDetails());
                  });
                }),
            IconButton(icon: Icon(Icons.logout), onPressed: _logout),
          ],
        ),
        body: Stack(
          children: [
            Column(
              children: [
                Container(
                  width: double.infinity,
                  color: Colors.blue[50],
                  padding: EdgeInsets.all(8),
                  child: Text("Route: $routeStart ↔ $routeEnd ($routeCode)",
                      style: TextStyle(fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center),
                ),
                Expanded(
                  child: FlutterMap(
                    mapController: _mapController,
                    options:
                        MapOptions(initialCenter: mapCenter, initialZoom: 15.0),
                    children: [
                      TileLayer(
                          urlTemplate: MapConfig.activeStyleUrl,
                          userAgentPackageName: 'com.example.driver_app'),
                      if (myRoute.isNotEmpty)
                        PolylineLayer(polylines: [
                          Polyline(
                              points: myRoute,
                              strokeWidth: 5.0,
                              color: Colors.blue)
                        ]),
                      MarkerLayer(
                        markers: [
                          Marker(
                              point: mapCenter,
                              width: 25,
                              height: 25,
                              child: Container(
                                  decoration: BoxDecoration(
                                      color: Colors.blue,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: Colors.white, width: 3)))),
                        ],
                      ),
                      StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection('ride_requests')
                            .where('status', isEqualTo: 'searching')
                            .snapshots(),
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) return SizedBox();

                          var validDocs = snapshot.data!.docs.where((doc) {
                            if (ignoredRideIds.contains(doc.id)) return false;
                            var d = doc.data() as Map<String, dynamic>;
                            if (!d.containsKey('pickup_lat')) return false;

                            if (d['targeted_driver_id'] != null &&
                                d['targeted_driver_id'] != currentUser?.uid) {
                              return false;
                            }

                            // POINT 2: DIRECTIONAL RADAR (Must pass Pickup BEFORE Drop)
                            int pickupIndex = -1;
                            double minPickupDist = double.infinity;
                            for (int i = 0; i < myRoute.length; i++) {
                              double dist = _distance.as(
                                  LengthUnit.Meter,
                                  LatLng(d['pickup_lat'], d['pickup_lng']),
                                  myRoute[i]);
                              if (dist < 150 && dist < minPickupDist) {
                                minPickupDist = dist;
                                pickupIndex = i;
                              }
                            }
                            if (pickupIndex == -1) return false;

                            int dropIndex = -1;
                            double dropLat = d['drop_lat'] ?? 0.0;
                            double dropLng = d['drop_lng'] ?? 0.0;

                            if (dropLat != 0.0 && dropLng != 0.0) {
                              // Pinned Location
                              double minDropDist = double.infinity;
                              for (int i = 0; i < myRoute.length; i++) {
                                double dist = _distance.as(LengthUnit.Meter,
                                    LatLng(dropLat, dropLng), myRoute[i]);
                                if (dist < 150 && dist < minDropDist) {
                                  minDropDist = dist;
                                  dropIndex = i;
                                }
                              }
                            } else {
                              // Text Location
                              String passDest = (d['drop_location'] ?? "")
                                  .toString()
                                  .toLowerCase();
                              if (passDest == routeEnd.toLowerCase())
                                dropIndex = myRoute.length - 1;
                            }

                            // If driver never passes drop, or passes drop BEFORE pickup (wrong way)
                            if (dropIndex == -1 || pickupIndex > dropIndex)
                              return false;

                            return true;
                          }).toList();

                          if (isOnline) {
                            for (var doc in validDocs) {
                              var d = doc.data() as Map<String, dynamic>;
                              if (d['seats_needed'] <= availableSeats &&
                                  !notifiedRequestIds.contains(doc.id)) {
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) {
                                  notifiedRequestIds.add(doc.id);

                                  showDialog(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text("New Request!",
                                          style: TextStyle(
                                              color: Colors.blue[900],
                                              fontWeight: FontWeight.bold)),
                                      content: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text("To: ${d['drop_location']}",
                                                style: TextStyle(fontSize: 18)),
                                            SizedBox(height: 15),
                                            Container(
                                                padding: EdgeInsets.symmetric(
                                                    horizontal: 20,
                                                    vertical: 10),
                                                decoration: BoxDecoration(
                                                    color: Colors.yellowAccent,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                    border: Border.all(
                                                        color: Colors.red,
                                                        width: 2)),
                                                child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text("Seats: ",
                                                          style: TextStyle(
                                                              fontSize: 20,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold)),
                                                      Text(
                                                          "${d['seats_needed']}",
                                                          style: TextStyle(
                                                              fontSize: 35,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              color:
                                                                  Colors.red)),
                                                    ]))
                                          ]),
                                      actions: [
                                        TextButton(
                                            onPressed: () {
                                              Navigator.pop(ctx);
                                              _ignoreRide(doc.id);
                                            },
                                            child: Text("Ignore",
                                                style: TextStyle(
                                                    color: Colors.grey))),
                                        ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.green),
                                            onPressed: () {
                                              Navigator.pop(ctx);
                                              _acceptRide(doc.id, d);
                                            },
                                            child: Text("ACCEPT")),
                                      ],
                                    ),
                                  );
                                });
                              }
                            }
                          }

                          return MarkerLayer(
                            markers: validDocs
                                .map((doc) => Marker(
                                      point: LatLng(
                                          (doc.data() as Map)['pickup_lat'],
                                          (doc.data() as Map)['pickup_lng']),
                                      width: 60,
                                      height: 60,
                                      child: GestureDetector(
                                        onTap: () {
                                          if (isOnline)
                                            _acceptRide(
                                                doc.id,
                                                doc.data()
                                                    as Map<String, dynamic>);
                                        },
                                        child: Container(
                                          decoration: BoxDecoration(
                                              color: isOnline
                                                  ? Colors.red
                                                  : Colors.grey,
                                              shape: BoxShape.circle),
                                          child: Center(
                                              child: Text(
                                                  "${(doc.data() as Map)['seats_needed']}",
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                        ),
                                      ),
                                    ))
                                .toList(),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (isOnline && currentUser != null)
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Container(
                  constraints: BoxConstraints(maxHeight: 200),
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('ride_requests')
                        .where('driver_id', isEqualTo: currentUser.uid)
                        .where('status', isEqualTo: 'accepted')
                        .snapshots(),
                    builder: (c, s) {
                      if (!s.hasData) return SizedBox();
                      return ListView(
                        children: s.data!.docs.map((d) {
                          var data = d.data() as Map<String, dynamic>;
                          return Card(
                            color: Colors.green[100],
                            child: ListTile(
                              dense: true,
                              title:
                                  Text(data['passenger_name'] ?? 'Passenger'),
                              subtitle: Text("Drop: ${data['drop_location']}"),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                      icon: Icon(Icons.navigation),
                                      onPressed: () => _launchMaps(
                                          data['pickup_lat'],
                                          data['pickup_lng'])),
                                  IconButton(
                                      icon:
                                          Icon(Icons.call, color: Colors.green),
                                      onPressed: () => _callPassenger(
                                          data['passenger_phone'])),
                                  ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red),
                                      onPressed: () => _endAppRide(
                                          d.id, data['seats_needed']),
                                      child: Text("DROP")),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
              ),
            Positioned(
                bottom: 180,
                right: 20,
                child: FloatingActionButton(
                    backgroundColor: Colors.white,
                    child: Icon(Icons.my_location, color: Colors.black),
                    onPressed: _getCurrentLocation)),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.all(15),
                color: Colors.white,
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FloatingActionButton.small(
                            backgroundColor: Colors.orange,
                            onPressed: _removeSeat,
                            child: Icon(Icons.remove)),
                        SizedBox(width: 20),
                        Column(children: [
                          Text("$availableSeats",
                              style: TextStyle(
                                  fontSize: 30, fontWeight: FontWeight.bold)),
                          Text("Seats Left", style: TextStyle(fontSize: 10))
                        ]),
                        SizedBox(width: 20),
                        FloatingActionButton.small(
                            backgroundColor: Colors.green,
                            onPressed: _addSeat,
                            child: Icon(Icons.add)),
                      ],
                    ),
                    SizedBox(height: 10),
                    isOnline
                        ? OutlinedButton(
                            onPressed: () => setState(() {
                                  isOnline = false;
                                  _updateDbStatus();
                                }),
                            child: Text("GO OFFLINE"))
                        : ElevatedButton(
                            onPressed: _attemptGoOnline,
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                                minimumSize: Size(double.infinity, 50)),
                            child: Text("GO ONLINE")),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
