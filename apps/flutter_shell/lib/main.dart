import 'package:flutter/material.dart';
import 'src/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const FarmFinderApp(
      apiUrl: String.fromEnvironment('APPS_SCRIPT_API_URL'),
    ),
  );
}
