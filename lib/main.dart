import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';
import 'core/app_logger.dart';
import 'core/theme.dart';
import 'providers/app_provider.dart';
import 'ui/screens/app_navigator.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    AppLogger.log('FlutterError', details.exceptionAsString());
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    AppLogger.log('PlatformDispatcher', 'Uncaught async error', error: error);
    return true;
  };

  // Ensure Firebase config is correctly added later when running.
  // We'll use try/catch to gracefully handle Firebase initialization for now
  try {
    await Firebase.initializeApp();
  } catch (e) {
    AppLogger.log('FirebaseInit', 'Firebase init error (if config missing)', error: e);
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppProvider()),
      ],
      child: const MyMoneyApp(),
    ),
  );
}

class MyMoneyApp extends StatelessWidget {
  const MyMoneyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ducat',
      theme: buildAppTheme(),
      debugShowCheckedModeBanner: false,
      home: const AppNavigator(),
    );
  }
}
