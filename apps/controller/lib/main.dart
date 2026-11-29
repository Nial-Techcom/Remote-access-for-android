import 'package:flutter/material.dart';

import 'api.dart';
import 'realtime.dart';
import 'screens/home.dart';
import 'screens/login.dart';

void main() => runApp(NialApp(api: Api()));

class NialApp extends StatefulWidget {
  final Api api;
  const NialApp({super.key, required this.api});

  @override
  State<NialApp> createState() => _NialAppState();
}

class _NialAppState extends State<NialApp> {
  late final Realtime rt = Realtime(widget.api);
  bool ready = false;

  @override
  void initState() {
    super.initState();
    widget.api.addListener(_onAuth);
    widget.api.restore().whenComplete(() => setState(() => ready = true));
  }

  void _onAuth() {
    if (widget.api.loggedIn) {
      rt.start();
    } else {
      rt.stop();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.api.removeListener(_onAuth);
    rt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NIAL Controller',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F8CFF), brightness: Brightness.dark), useMaterial3: true),
      home: !ready
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : widget.api.loggedIn
              ? HomeScreen(api: widget.api, rt: rt)
              : LoginScreen(api: widget.api),
    );
  }
}
