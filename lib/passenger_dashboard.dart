import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_screen.dart';
import 'map_config.dart';

class PassengerDashboard extends StatefulWidget {
  @override
  _PassengerDashboardState createState() => _PassengerDashboardState();
}

class _PassengerDashboardState extends State<PassengerDashboard> {
  final MapController _mapController = MapController();
  LatLng myLocation = LatLng(22.7674, 88.3883);
  TextEditingController _searchController = TextEditingController();

  List<LatLng> matchedRoutePoints = [];
  double distFromRoute = 9999;
  LatLng? nearestPointOnRoute;
  final Distance _distance = Distance();
  int seatsNeeded = 1;
  String passengerName = "Passenger";
  String myPhone = "";
  bool isSearchingAuto = false;

  List<DocumentSnapshot> searchResults = [];
  LatLng? selectedDestination;

  @override
  void initState() {
    super.initState();
    _checkLocationPermission();
    _fetchProfile();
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

  void _fetchProfile() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      var d = await FirebaseFirestore.instance
          .collection('passengers')
          .doc(user.uid)
          .get();
      if (d.exists) {
        setState(() {
          passengerName = d['name'] ?? "Passenger";
          myPhone = d['phone'] ?? "";
        });
      }
    }
  }

  Future<void> _getCurrentLocation() async {
    try {
      Position pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      if (mounted) {
        setState(() => myLocation = LatLng(pos.latitude, pos.longitude));
        _mapController.move(myLocation, 16.0);
      }
    } catch (e) {
      print("Location Error: $e");
    }
  }

  void _searchDestinations(String query) async {
    if (query.isEmpty) {
      setState(() => searchResults = []);
      return;
    }

    var snapshot = await FirebaseFirestore.instance.collection('drivers').get();
    List<DocumentSnapshot> matches = [];
    Set<String> seenNames = {};
    String lowerQuery = query.toLowerCase();

    for (var doc in snapshot.docs) {
      var data = doc.data();
      String end = (data['route_end'] ?? "").toString().toLowerCase();

      if (end.contains(lowerQuery) && !seenNames.contains(end)) {
        seenNames.add(end);
        matches.add(doc);
      }
    }

    setState(() {
      searchResults = matches;
    });
  }

  void _selectFromList(DocumentSnapshot doc) {
    var data = doc.data() as Map<String, dynamic>;
    if (data['route_points'] != null) {
      List<LatLng> fullRoute = (data['route_points'] as List)
          .map((p) => LatLng(p['lat'], p['lng']))
          .toList();

      // PRIVACY SLICE: Find exactly where the passenger is standing to cut the start of the line
      int pickupIndex = 0;
      double minP = double.infinity;
      for (int i = 0; i < fullRoute.length; i++) {
        double d = _distance.as(LengthUnit.Meter, myLocation, fullRoute[i]);
        if (d < minP) {
          minP = d;
          pickupIndex = i;
        }
      }

      setState(() {
        // Only draw the blue line from the passenger's pickup to the end
        matchedRoutePoints = fullRoute.sublist(pickupIndex);
        _searchController.text = data['route_end'];
        searchResults = [];
        selectedDestination = null;
      });
      _checkDistanceToRoute();
      FocusScope.of(context).unfocus();
    }
  }

  void _onMapTap(TapPosition pos, LatLng point) async {
    setState(() {
      selectedDestination = point;
      _searchController.text = "Pinned Location";
    });

    var q =
        await FirebaseFirestore.instance.collection('drivers').limit(20).get();
    List<LatLng> bestRoute = [];
    int finalPickupIdx = 0;
    int finalDropIdx = 0;

    for (var doc in q.docs) {
      var d = doc.data();
      if (d['route_points'] == null) continue;
      List<LatLng> r = (d['route_points'] as List)
          .map((p) => LatLng(p['lat'], p['lng']))
          .toList();

      int pIdx = 0;
      double minP = double.infinity;
      int dIdx = 0;
      double minD = double.infinity;

      for (int i = 0; i < r.length; i++) {
        double distP = _distance.as(LengthUnit.Meter, myLocation, r[i]);
        if (distP < minP) {
          minP = distP;
          pIdx = i;
        }

        double distD = _distance.as(LengthUnit.Meter, point, r[i]);
        if (distD < minD) {
          minD = distD;
          dIdx = i;
        }
      }

      // Check if both points are near the route AND direction is correct
      if (minP < 500 && minD < 500 && pIdx <= dIdx) {
        bestRoute = r;
        finalPickupIdx = pIdx;
        finalDropIdx = dIdx;
        break;
      }
    }

    if (bestRoute.isNotEmpty) {
      setState(() {
        // PRIVACY SLICE: Only draw the line between the pickup and the pinned drop
        matchedRoutePoints =
            bestRoute.sublist(finalPickupIdx, finalDropIdx + 1);
      });
      _checkDistanceToRoute();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Route found nearby!")));
    } else {
      setState(() => matchedRoutePoints = []);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("No autos go this way.")));
    }
  }

  void _clearSelection() {
    setState(() {
      selectedDestination = null;
      matchedRoutePoints = [];
      _searchController.clear();
      distFromRoute = 9999;
      searchResults = [];
    });
  }

  void _checkDistanceToRoute() {
    if (matchedRoutePoints.isEmpty) return;
    double minD = double.infinity;
    LatLng? bestP;
    for (LatLng p in matchedRoutePoints) {
      double d = _distance.as(LengthUnit.Meter, myLocation, p);
      if (d < minD) {
        minD = d;
        bestP = p;
      }
    }
    setState(() {
      distFromRoute = minD;
      nearestPointOnRoute = bestP;
    });
  }

  void _bookRide() async {
    if (distFromRoute > 100) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text("Too Far! Walk ${distFromRoute.round()}m to Blue Line")));
      return;
    }

    User? user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() => isSearchingAuto = true);

    try {
      var query = await FirebaseFirestore.instance
          .collection('drivers')
          .where('is_online', isEqualTo: true)
          .get();

      String? targetDriverId;
      double minD = double.infinity;

      for (var doc in query.docs) {
        var d = doc.data();
        if ((d['current_seats'] ?? 0) < seatsNeeded) continue;
        if (d['route_points'] == null) continue;

        List<LatLng> pts = (d['route_points'] as List)
            .map((p) => LatLng(p['lat'], p['lng']))
            .toList();

        int pickupIndex = -1;
        double minPickupDist = double.infinity;
        for (int i = 0; i < pts.length; i++) {
          double dist = _distance.as(LengthUnit.Meter, myLocation, pts[i]);
          if (dist < 150 && dist < minPickupDist) {
            minPickupDist = dist;
            pickupIndex = i;
          }
        }
        if (pickupIndex == -1) continue;

        int dropIndex = -1;
        if (selectedDestination != null) {
          double minDropDist = double.infinity;
          for (int i = 0; i < pts.length; i++) {
            double dist =
                _distance.as(LengthUnit.Meter, selectedDestination!, pts[i]);
            if (dist < 150 && dist < minDropDist) {
              minDropDist = dist;
              dropIndex = i;
            }
          }
        } else {
          if ((d['route_end'] ?? "").toString().toLowerCase() ==
              _searchController.text.trim().toLowerCase()) {
            dropIndex = pts.length - 1;
          }
        }

        if (dropIndex != -1 && pickupIndex <= dropIndex) {
          // SMART OVERLAP LOGIC: Target the driver that is physically closest to the passenger right now
          LatLng driverLoc =
              LatLng(d['latitude'] ?? 0.0, d['longitude'] ?? 0.0);
          double distToPassenger =
              _distance.as(LengthUnit.Meter, myLocation, driverLoc);
          if (distToPassenger < minD) {
            minD = distToPassenger;
            targetDriverId = doc.id;
          }
        }
      }

      await FirebaseFirestore.instance.collection('ride_requests').add({
        'passenger_id': user.uid,
        'passenger_name': passengerName,
        'passenger_phone': myPhone,
        'pickup_lat': myLocation.latitude,
        'pickup_lng': myLocation.longitude,
        'drop_lat': selectedDestination?.latitude ?? 0.0,
        'drop_lng': selectedDestination?.longitude ?? 0.0,
        'drop_location': _searchController.text.trim(),
        'seats_needed': seatsNeeded,
        'status': 'searching',
        'targeted_driver_id': targetDriverId,
        'created_at': DateTime.now(),
      });
    } catch (e) {
      print("Booking Error: $e");
    }

    setState(() => isSearchingAuto = false);
  }

  void _callDriver(String? phone) async {
    if (phone == null || phone.isEmpty) return;
    String cleanPhone = phone.replaceAll(RegExp(r'\s+'), '');
    final Uri url = Uri.parse('tel:$cleanPhone');
    if (await canLaunchUrl(url)) await launchUrl(url);
  }

  void _logout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Logout?"),
        content: Text("Are you sure you want to logout?"),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text("Cancel")),
          ElevatedButton(
              onPressed: () async {
                SharedPreferences prefs = await SharedPreferences.getInstance();
                await prefs.clear();
                await FirebaseAuth.instance.signOut();
                Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(
                        builder: (context) => LoginScreen(role: '')),
                    (r) => false);
              },
              child: Text("Yes")),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isNearRoute = distFromRoute <= 100;

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        bool? confirm = await showDialog(
            context: context,
            builder: (c) => AlertDialog(
                    title: Text("Close App?"),
                    content:
                        Text("Do you want to close the app and go offline?"),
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
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          title: Text("Hi, $passengerName"),
          actions: [IconButton(icon: Icon(Icons.logout), onPressed: _logout)],
        ),
        body: Stack(
          children: [
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('ride_requests')
                  .where('passenger_id',
                      isEqualTo: FirebaseAuth.instance.currentUser?.uid)
                  .where('status', isEqualTo: 'accepted')
                  .snapshots(),
              builder: (context, snapshot) {
                LatLng? driverLoc;
                if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
                  var d =
                      snapshot.data!.docs.first.data() as Map<String, dynamic>;
                  if (d.containsKey('driver_lat'))
                    driverLoc = LatLng(d['driver_lat'], d['driver_lng']);
                }

                return FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                      initialCenter: myLocation,
                      initialZoom: 15.0,
                      onTap: _onMapTap),
                  children: [
                    TileLayer(
                        urlTemplate: MapConfig.activeStyleUrl,
                        userAgentPackageName: 'com.example.driver_app'),
                    if (matchedRoutePoints.isNotEmpty)
                      PolylineLayer(polylines: [
                        Polyline(
                            points: matchedRoutePoints,
                            strokeWidth: 5.0,
                            color: Colors.blue)
                      ]),
                    if (!isNearRoute && nearestPointOnRoute != null)
                      PolylineLayer(polylines: [
                        Polyline(
                            points: [myLocation, nearestPointOnRoute!],
                            strokeWidth: 2.0,
                            color: Colors.red)
                      ]),
                    MarkerLayer(
                      markers: [
                        Marker(
                            point: myLocation,
                            width: 50,
                            height: 50,
                            child: Icon(Icons.person_pin_circle,
                                color: isNearRoute ? Colors.green : Colors.red,
                                size: 50)),
                        if (selectedDestination != null)
                          Marker(
                              point: selectedDestination!,
                              width: 40,
                              height: 40,
                              child: Icon(Icons.flag,
                                  color: Colors.blue, size: 40)),
                        if (driverLoc != null)
                          Marker(
                              point: driverLoc,
                              width: 50,
                              height: 50,
                              child: Icon(Icons.directions_car,
                                  color: Colors.blue[900], size: 50)),
                      ],
                    ),
                  ],
                );
              },
            ),
            Positioned(
                bottom: 250,
                right: 20,
                child: FloatingActionButton(
                    backgroundColor: Colors.white,
                    child: Icon(Icons.my_location, color: Colors.black),
                    onPressed: _getCurrentLocation)),
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: _searchDestinations,
                          decoration: InputDecoration(
                              fillColor: Colors.white,
                              filled: true,
                              hintText: "Search Destination (e.g. Sodepur)",
                              border: OutlineInputBorder(),
                              suffixIcon: Icon(Icons.search)),
                        ),
                      ),
                      if (selectedDestination != null ||
                          matchedRoutePoints.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(left: 5),
                          child: CircleAvatar(
                              backgroundColor: Colors.white,
                              child: IconButton(
                                  icon: Icon(Icons.clear, color: Colors.red),
                                  onPressed: _clearSelection)),
                        ),
                    ],
                  ),
                  if (searchResults.isNotEmpty)
                    Container(
                      constraints: BoxConstraints(maxHeight: 200),
                      margin: EdgeInsets.only(top: 5),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(5),
                          boxShadow: [
                            BoxShadow(blurRadius: 5, color: Colors.black26)
                          ]),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: searchResults.length,
                        separatorBuilder: (c, i) => Divider(height: 1),
                        itemBuilder: (c, i) {
                          var drv =
                              searchResults[i].data() as Map<String, dynamic>;
                          String end = drv['route_end'] ?? "?";
                          return ListTile(
                            leading: Icon(Icons.flag, color: Colors.green),
                            title: Text("To: $end",
                                style: TextStyle(fontWeight: FontWeight.bold)),
                            onTap: () => _selectFromList(searchResults[i]),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.all(20),
                decoration: BoxDecoration(color: Colors.white, boxShadow: [
                  BoxShadow(blurRadius: 10, color: Colors.black26)
                ]),
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('ride_requests')
                      .where('passenger_id',
                          isEqualTo: FirebaseAuth.instance.currentUser?.uid)
                      .where('status',
                          whereIn: ['searching', 'accepted']).snapshots(),
                  builder: (c, s) {
                    if (s.hasData && s.data!.docs.isNotEmpty) {
                      var doc = s.data!.docs.first;
                      var d = doc.data() as Map<String, dynamic>;

                      if (d['status'] == 'accepted') {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text("AUTO ON THE WAY!",
                                style: TextStyle(
                                    color: Colors.green,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18)),
                            Text("${d['driver_auto']}",
                                style: TextStyle(
                                    fontSize: 40,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.blue[900])),
                            Divider(),
                            ListTile(
                              title: Text("Driver: ${d['driver_name']}"),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                      icon:
                                          Icon(Icons.call, color: Colors.green),
                                      onPressed: () =>
                                          _callDriver(d['driver_phone'])),
                                  IconButton(
                                      icon:
                                          Icon(Icons.cancel, color: Colors.red),
                                      onPressed: () => FirebaseFirestore
                                          .instance
                                          .collection('ride_requests')
                                          .doc(doc.id)
                                          .delete()),
                                ],
                              ),
                            ),
                          ],
                        );
                      } else {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            LinearProgressIndicator(),
                            SizedBox(height: 10),
                            Text(
                                "Searching Auto towards ${_searchController.text}..."),
                            SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () => FirebaseFirestore.instance
                                  .collection('ride_requests')
                                  .doc(doc.id)
                                  .delete(),
                              child: Text("CANCEL SEARCH"),
                            ),
                          ],
                        );
                      }
                    }
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (matchedRoutePoints.isNotEmpty && !isNearRoute)
                          Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                                "Walk ${distFromRoute.round()}m to Blue Line!",
                                style: TextStyle(
                                    color: Colors.red,
                                    fontWeight: FontWeight.bold)),
                          ),
                        SizedBox(height: 10),
                        Row(
                          children: [
                            Text("Seats: "),
                            DropdownButton<int>(
                              value: seatsNeeded,
                              items: [1, 2, 3, 4, 5]
                                  .map((e) => DropdownMenuItem(
                                      value: e, child: Text("$e")))
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => seatsNeeded = v!),
                            ),
                            SizedBox(width: 20),
                            Expanded(
                              child: SizedBox(
                                height: 50,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: isNearRoute
                                          ? Colors.blue
                                          : Colors.grey),
                                  onPressed: (isNearRoute && !isSearchingAuto)
                                      ? _bookRide
                                      : null,
                                  child: isSearchingAuto
                                      ? CircularProgressIndicator(
                                          color: Colors.white)
                                      : Text("FIND AUTO"),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
