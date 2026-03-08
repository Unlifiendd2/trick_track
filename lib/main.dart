import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';

void main() => runApp(const ProAirApp());

class ProAirApp extends StatelessWidget {
  const ProAirApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const TrickListScreen(),
    );
  }
}

class TrickListScreen extends StatefulWidget {
  const TrickListScreen({super.key});
  @override
  State<TrickListScreen> createState() => _TrickListScreenState();
}

class _TrickListScreenState extends State<TrickListScreen> {
  final List<Map<String, dynamic>> _trickHistory = [];
  final ContinuousEngine _engine = ContinuousEngine();
  final List<StreamSubscription> _subs = [];

  @override
  void initState() {
    super.initState();
    _engine.onTrickFinalized = (trick) {
      if (mounted) setState(() => _trickHistory.insert(0, trick));
    };

    _subs.add(accelerometerEventStream(samplingPeriod: SensorInterval.fastestInterval)
        .listen((e) => _engine.updateAccel(e)));
    _subs.add(gyroscopeEventStream(samplingPeriod: SensorInterval.fastestInterval)
        .listen((e) => _engine.updateGyro(e)));
  }

  @override
  void dispose() {
    for (var s in _subs) { s.cancel(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    bool isFlying = _engine.isFlying;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('TRICK LOG', style: TextStyle(letterSpacing: 2, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.black,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => _trickHistory.clear()))
        ],
      ),
      body: Column(
        children: [
          // LIVE STATUS BAR
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 25),
            color: isFlying ? Colors.blueAccent.withValues(alpha: 0.2) : Colors.white10,
            child: Row(
              children: [
                Icon(isFlying ? Icons.airplanemode_active : Icons.check_circle_outline, 
                     color: isFlying ? Colors.blueAccent : Colors.green),
                const SizedBox(width: 15),
                Text(isFlying ? "AIRBORNE" : "STEADY / READY",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, 
                    color: isFlying ? Colors.blueAccent : Colors.green)),
                const Spacer(),
                Text("${_engine.currentG.toStringAsFixed(1)} G", style: const TextStyle(fontFamily: 'monospace')),
              ],
            ),
          ),
          
          Expanded(
            child: _trickHistory.isEmpty
                ? const Center(child: Text("Jump or flip to record", style: TextStyle(color: Colors.grey)))
                : ListView.builder(
                    padding: const EdgeInsets.all(10),
                    itemCount: _trickHistory.length,
                    itemBuilder: (context, i) {
                      final t = _trickHistory[i];
                      return Card(
                        child: ListTile(
                          title: Text(t['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text("P: ${t['p']}° | Y: ${t['y']}° | R: ${t['r']}°"),
                          trailing: Text(t['time'], style: const TextStyle(fontSize: 10, color: Colors.grey)),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// --- CONTINUOUS TRACKING ENGINE ---
class ContinuousEngine {
  bool isFlying = false;
  Function(Map<String, dynamic>)? onTrickFinalized;

  // Live Values
  double currentG = 9.8;
  double p = 0, y = 0, r = 0;
  int? lastTs;

  // Steadiness Detection
  int _steadyCount = 0;
  static const int steadyRequirement = 15; // Number of consecutive steady readings to stop

  // Thresholds
  static const double freefallTrigger = 3.5;  // Start if G drops below this
  static const double gyroTrigger = 4.0;      // Start if spin exceeds this
  static const double steadyGMin = 8.5;       // Lower bound of "Normal Gravity"
  static const double steadyGMax = 11.5;      // Upper bound of "Normal Gravity"
  static const double steadyGyro = 0.8;       // Max rotation allowed to be "Steady"

  void updateAccel(AccelerometerEvent e) {
    currentG = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);

    if (!isFlying) {
      // TRIGGER START: Freefall (The "0° Jump" trigger)
      if (currentG < freefallTrigger) {
        _start();
      }
    } else {
      _checkSteadiness();
    }
  }

  void updateGyro(GyroscopeEvent e) {
    double rotationSpeed = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
    int now = DateTime.now().microsecondsSinceEpoch;

    if (!isFlying) {
      // TRIGGER START: Fast Rotation (The "Spin" trigger)
      if (rotationSpeed > gyroTrigger) {
        _start();
      }
    } else {
      // INTEGRATION
      double dt = (now - (lastTs ?? now)) / 1000000.0;
      lastTs = now;
      const double toDeg = 180 / math.pi;
      p += (e.x * dt) * toDeg;
      y += (e.y * dt) * toDeg;
      r += (e.z * dt) * toDeg;
      
      _checkSteadiness(currentRotation: rotationSpeed);
    }
  }

  void _checkSteadiness({double? currentRotation}) {
    // If G is normal AND rotation is low
    bool gIsSteady = currentG > steadyGMin && currentG < steadyGMax;
    bool rotIsSteady = (currentRotation ?? 0) < steadyGyro;

    if (gIsSteady && rotIsSteady) {
      _steadyCount++;
      if (_steadyCount > steadyRequirement) {
        _finalize();
      }
    } else {
      _steadyCount = 0; // Reset if any movement detected
    }
  }

  void _start() {
    isFlying = true;
    p = 0; y = 0; r = 0;
    _steadyCount = 0;
    lastTs = DateTime.now().microsecondsSinceEpoch;
  }

  void _finalize() {
    if (!isFlying) return;
    
    double ap = p.abs(), ay = y.abs(), ar = r.abs();
    String name = "";

    // Identify Trick
    if (ap < 45 && ay < 45 && ar < 45) {
      name = "Straight Jump"; // The 0° Spin Jump
    } else if (ap > 280 && ap > ay && ap > ar) {
      name = p > 0 ? "Backflip" : "Frontflip";
      if (ap > 600) name = "Double $name";
    } else if (ay > 280 && ay > ap && ay > ar) {
      name = y > 0 ? "Heelflip" : "Kickflip";
      if (ay > 600) name = "Double $name";
    } else if (ar > 140 && ar > ap && ar > ay) {
      name = r > 0 ? "FS" : "BS";
      final snappedAr = (ar / 180).round() * 180;
      name = '$name $snappedAr';
    } else {
      name = "Fail";
    }

    onTrickFinalized?.call({
      "name": name,
      "p": p.round(), "y": y.round(), "r": r.round(),
      "time": DateTime.now().toString().split('.').first.split(' ').last,
    });

    isFlying = false;
    lastTs = null;
    _steadyCount = 0;
  }
}