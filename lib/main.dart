import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:vector_math/vector_math_64.dart'
    hide Colors; // Hide Colors to avoid conflict with Material

void main() {
  runApp(const TrickApp());
}

class TrickApp extends StatelessWidget {
  const TrickApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.cyan,
          brightness: Brightness.dark,
        ),
      ),
      home: const TrickDashboard(),
    );
  }
}

class TrickDashboard extends StatefulWidget {
  const TrickDashboard({super.key});

  @override
  State<TrickDashboard> createState() => _TrickDashboardState();
}

class _TrickDashboardState extends State<TrickDashboard> {
  // Logic Classes
  final TrickTracker _tracker = TrickTracker();

  // UI State
  Map<String, dynamic>? _lastTrick;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _startListening();
  }

  void _startListening() {
    // We only need the Gyroscope for the actual rotation math
    _subscriptions.add(
      gyroscopeEventStream(
        samplingPeriod: SensorInterval.fastestInterval,
      ).listen((event) {
        if (_tracker.isTracking) {
          setState(() {
            _tracker.updateFromGyro(event.x, event.y, event.z);
          });
        }
      }),
    );
  }

  @override
  void dispose() {
    for (var s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nothing Phone Trick Pro')),
      body: Column(
        children: [
          // TRICK RESULT DISPLAY
          Expanded(
            child: Center(
              child: _tracker.isTracking
                  ? _buildLiveCounter()
                  : _buildFinalResult(),
            ),
          ),

          // THE "HOLD TO TRICK" BUTTON
          Padding(
            padding: const EdgeInsets.all(32.0),
            child: GestureDetector(
              onTap: () {
                setState(() {
                  if (!_tracker.isTracking) {
                    // STARTING THE TRICK
                    _lastTrick = null;
                    _tracker.startTrick();
                  } else {
                    // STOPPING THE TRICK
                    _lastTrick = _tracker.stopAndAnalyze();
                  }
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                height: 120,
                width: 120,
                decoration: BoxDecoration(
                  color: _tracker.isTracking ? Colors.redAccent : Colors.cyan,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color:
                          (_tracker.isTracking ? Colors.redAccent : Colors.cyan)
                              .withValues(alpha: 0.5),
                      blurRadius: _tracker.isTracking ? 30 : 10,
                      spreadRadius: _tracker.isTracking ? 10 : 2,
                    ),
                  ],
                ),
                child: Icon(
                  _tracker.isTracking ? Icons.stop : Icons.play_arrow,
                  size: 50,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const Text(
            "TAP TO START - PERFORM TRICK - TAP TO STOP",
            style: TextStyle(
              letterSpacing: 1.2,
              color: Colors.grey,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildLiveCounter() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          "RECORDING...",
          style: TextStyle(
            color: Colors.redAccent,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          "${_tracker.totalPitchX.round()}° Pitch (X)",
          style: const TextStyle(fontSize: 20),
        ),
        Text(
          "${_tracker.totalYawY.round()}° Yaw (Y)",
          style: const TextStyle(fontSize: 20),
        ),
        Text(
          "${_tracker.totalRollZ.round()}° Roll (Z)",
          style: const TextStyle(fontSize: 20),
        ),
      ],
    );
  }

  Widget _buildFinalResult() {
    if (_lastTrick == null) {
      return const Text(
        "Ready for a trick?",
        style: TextStyle(fontSize: 24, color: Colors.grey),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text("LAST TRICK", style: TextStyle(color: Colors.cyan)),
        Text(
          _lastTrick!['trick'],
          style: const TextStyle(
            fontSize: 48,
            fontWeight: FontWeight.normal,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _stat("X", _lastTrick!['pitch_deg']),
            _stat("Y", _lastTrick!['yaw_deg']),
            _stat("Z", _lastTrick!['roll_deg']),
          ],
        ),
      ],
    );
  }

  Widget _stat(String label, int val) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Text(
        "$label: $val°",
        style: const TextStyle(fontFamily: 'monospace', color: Colors.grey),
      ),
    );
  }
}

// --- MATH LOGIC CLASS ---
class TrickTracker {
  Quaternion currentOrientation = Quaternion.identity();
  double totalPitchX = 0.0;
  double totalYawY = 0.0;
  double totalRollZ = 0.0;
  int? _lastTimestamp;
  bool isTracking = false;

  void startTrick() {
    currentOrientation = Quaternion.identity();
    totalPitchX = 0;
    totalYawY = 0;
    totalRollZ = 0;
    isTracking = true;
    _lastTimestamp = DateTime.now().microsecondsSinceEpoch;
  }

  void updateFromGyro(double gx, double gy, double gz) {
    int now = DateTime.now().microsecondsSinceEpoch;
    if (_lastTimestamp == null) return;
    double dt = (now - _lastTimestamp!) / 1000000.0;
    _lastTimestamp = now;

    const double radToDeg = 180.0 / math.pi;
    totalPitchX += (gx * dt) * radToDeg;
    totalYawY += (gy * dt) * radToDeg;
    totalRollZ += (gz * dt) * radToDeg;

    Vector3 gyroVector = Vector3(gx, gy, gz);
    double angularSpeed = gyroVector.length;
    if (angularSpeed > 0.1) {
      Quaternion deltaQ = Quaternion.axisAngle(
        gyroVector / angularSpeed,
        angularSpeed * dt,
      );
      currentOrientation = currentOrientation * deltaQ;
      currentOrientation.normalize();
    }
  }

  Map<String, dynamic> stopAndAnalyze() {
    isTracking = false;
    String trickName = "Bail...";

    double absX = totalPitchX.abs();
    double absY = totalYawY.abs();
    double absZ = totalRollZ.abs();

    // High sensitivity threshold (adjust as needed)
    if (absX > 280 && absX > absY && absX > absZ) {
      trickName = totalPitchX > 0 ? "Backflip" : "Frontflip";
      if (absX > 600) trickName = "Double $trickName";
    } else if (absY > 280 && absY > absX && absY > absZ) {
      trickName = totalYawY > 0 ? "Heelflip" : "Kickflip";
      if (absY > 600) trickName = "Double $trickName";
    } else if (absZ > 280 && absZ > absX && absZ > absY) {
      trickName = totalRollZ > 0 ? "FS" : "BS";
      trickName = absZ > 600 ? "$trickName 720" : "$trickName 360";
    }

    return {
      "trick": trickName,
      "pitch_deg": totalPitchX.round(),
      "yaw_deg": totalYawY.round(),
      "roll_deg": totalRollZ.round(),
    };
  }
}
