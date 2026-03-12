import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:math';
import 'map_config.dart';

class RouteSetupScreen extends StatefulWidget {
  const RouteSetupScreen({super.key});

  @override
  _RouteSetupScreenState createState() => _RouteSetupScreenState();
}

class _RouteSetupScreenState extends State<RouteSetupScreen> {
  final MapController mapController = MapController();
  List<LatLng> routePoints = [];
  LatLng? myLocation;
  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _startCtrl = TextEditingController();
  final TextEditingController _endCtrl = TextEditingController();

  List<String> locationSuggestions = [];

  @override
  void initState() {
    super.initState();
    _moveToCurrentLocation();
    _fetchExistingLocations();
  }

  void _fetchExistingLocations() async {
    var query = await FirebaseFirestore.instance.collection('drivers').get();
    Set<String> uniqueLocs = {};
    for (var doc in query.docs) {
      var d = doc.data();
      if (d['route_start'] != null && d['route_start'].toString().isNotEmpty)
        uniqueLocs.add(d['route_start']);
      if (d['route_end'] != null && d['route_end'].toString().isNotEmpty)
        uniqueLocs.add(d['route_end']);
    }
    setState(() => locationSuggestions = uniqueLocs.toList());
  }

  void _moveToCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied)
      permission = await Geolocator.requestPermission();

    Position pos = await Geolocator.getCurrentPosition();
    setState(() {
      myLocation = LatLng(pos.latitude, pos.longitude);
      mapController.move(myLocation!, 15);
    });
  }

  void _onTap(TapPosition pos, LatLng point) {
    setState(() => routePoints.add(point));
  }

  void _undo() {
    if (routePoints.isNotEmpty) setState(() => routePoints.removeLast());
  }

  void _clear() {
    setState(() => routePoints.clear());
  }

  void _importRoute() async {
    String code = _codeCtrl.text.trim();
    if (code.isEmpty) return;

    var query = await FirebaseFirestore.instance
        .collection('drivers')
        .where('route_code', isEqualTo: code)
        .limit(1)
        .get();

    if (query.docs.isNotEmpty) {
      var data = query.docs.first.data();
      if (data['route_points'] != null) {
        List<dynamic> pts = data['route_points'];
        setState(() {
          routePoints = pts.map((p) => LatLng(p['lat'], p['lng'])).toList();
          _startCtrl.text = data['route_start'] ?? "";
          _endCtrl.text = data['route_end'] ?? "";
        });
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Route Imported Successfully!")));
      }
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Invalid Code")));
    }
  }

  void _saveRoute() async {
    if (routePoints.length < 2) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Mark at least 2 points")));
      return;
    }
    if (_startCtrl.text.isEmpty || _endCtrl.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Enter Route Name (Start & End)")));
      return;
    }

    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      String finalCode = _codeCtrl.text.trim().isEmpty
          ? (100000 + Random().nextInt(900000)).toString()
          : _codeCtrl.text.trim();

      List<Map<String, double>> pointsData = routePoints
          .map((p) => {'lat': p.latitude, 'lng': p.longitude})
          .toList();

      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .update({
        'route_points': pointsData,
        'route_code': finalCode,
        'route_start': _startCtrl.text.trim(),
        'route_end': _endCtrl.text.trim(),
      });

      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Route Saved! Code: $finalCode")));
    }
  }

  Widget _buildAutocompleteField(TextEditingController ctrl, String hint) {
    return Autocomplete<String>(
      optionsBuilder: (TextEditingValue textVal) {
        if (textVal.text.isEmpty) return const Iterable<String>.empty();
        return locationSuggestions.where(
            (loc) => loc.toLowerCase().contains(textVal.text.toLowerCase()));
      },
      onSelected: (selection) => ctrl.text = selection,
      fieldViewBuilder: (context, txtCtrl, focusNode, onFieldSubmitted) {
        txtCtrl.addListener(() {
          if (txtCtrl.text != ctrl.text) ctrl.text = txtCtrl.text;
        });
        if (ctrl.text.isNotEmpty && txtCtrl.text.isEmpty)
          txtCtrl.text = ctrl.text;

        return TextField(
          controller: txtCtrl,
          focusNode: focusNode,
          decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder()),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Setup Route"),
        actions: [
          IconButton(icon: Icon(Icons.undo), onPressed: _undo),
          IconButton(icon: Icon(Icons.delete), onPressed: _clear),
          IconButton(icon: Icon(Icons.check), onPressed: _saveRoute),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: EdgeInsets.all(10),
            color: Colors.grey[200],
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                        child: TextField(
                            controller: _codeCtrl,
                            decoration: InputDecoration(
                                hintText: "Enter Route Code (to Import)",
                                filled: true,
                                fillColor: Colors.white))),
                    SizedBox(width: 10),
                    ElevatedButton(
                        onPressed: _importRoute, child: Text("IMPORT")),
                  ],
                ),
                SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                        child: _buildAutocompleteField(
                            _startCtrl, "Start (e.g. Station)")),
                    SizedBox(width: 10),
                    Expanded(
                        child: _buildAutocompleteField(
                            _endCtrl, "End (e.g. Wireless)")),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            // POINT 1: Wrapped in Stack to add Button and Marker
            child: Stack(
              children: [
                FlutterMap(
                  mapController: mapController,
                  options: MapOptions(
                      initialCenter: myLocation ?? LatLng(22.76, 88.38),
                      initialZoom: 14,
                      onTap: _onTap),
                  children: [
                    TileLayer(
                        urlTemplate: MapConfig.activeStyleUrl,
                        userAgentPackageName: 'com.example.driver_app'),
                    PolylineLayer(polylines: [
                      Polyline(
                          points: routePoints,
                          strokeWidth: 4.0,
                          color: Colors.blue)
                    ]),
                    MarkerLayer(
                      markers: [
                        // Drawn Route Dots
                        ...routePoints
                            .map((p) => Marker(
                                point: p,
                                width: 15,
                                height: 15,
                                child: Container(
                                    decoration: BoxDecoration(
                                        color: Colors.red,
                                        shape: BoxShape.circle))))
                            .toList(),
                        // POINT 1: Current Location Marker
                        if (myLocation != null)
                          Marker(
                            point: myLocation!,
                            width: 25,
                            height: 25,
                            child: Container(
                                decoration: BoxDecoration(
                                    color: Colors.blue,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: Colors.white, width: 3))),
                          ),
                      ],
                    ),
                  ],
                ),
                // POINT 1: My Location Button
                Positioned(
                  bottom: 20,
                  right: 20,
                  child: FloatingActionButton(
                    backgroundColor: Colors.white,
                    child: Icon(Icons.my_location, color: Colors.black),
                    onPressed: _moveToCurrentLocation,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
