import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:rustnithm_server/src/rust/frb_generated.dart';
import 'package:rustnithm_server/data/state.dart';
import 'package:rustnithm_server/data/io.dart';

import 'widgets/Header.dart';
import 'widgets/Config.dart';
import 'widgets/Visualizer.dart';

class ThemeController extends ChangeNotifier {
  final ServerIO _configIo;
  ThemeMode _themeMode;

  ThemeController({AppConfig? initialConfig, ServerIO? io})
    : _configIo = io ?? ServerIO(),
      _themeMode = _themeModeFromConfig(initialConfig?.themeMode) {
    if (initialConfig == null) _themeMode = ThemeMode.system;
  }

  static ThemeMode _themeModeFromConfig(String? value) {
    switch (value) {
      case 'Light':
        return ThemeMode.light;
      case 'Dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  ThemeMode get themeMode => _themeMode;

  void toggleTheme() {
    if (_themeMode == ThemeMode.system) {
      _themeMode = ThemeMode.light;
    } else if (_themeMode == ThemeMode.light) {
      _themeMode = ThemeMode.dark;
    } else {
      _themeMode = ThemeMode.system;
    }
    _saveThemeMode();
    _updateWindowEffect();
    notifyListeners();
  }

  void setThemeMode(int index) {
    if (index < 0 || index >= ThemeMode.values.length) return;
    _themeMode = ThemeMode.values[index];
    _saveThemeMode();
    _updateWindowEffect();
    notifyListeners();
  }

  void _saveThemeMode() {
    final value = switch (_themeMode) {
      ThemeMode.system => 'Auto',
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
    };
    _configIo.saveConfigPatch({'themeMode': value});
  }

  void _updateWindowEffect() {
    if (!Platform.isWindows) return;

    final brightness = PlatformDispatcher.instance.platformBrightness;
    bool isDark =
        _themeMode == ThemeMode.dark ||
        (_themeMode == ThemeMode.system && brightness == Brightness.dark);

    Window.setEffect(effect: WindowEffect.tabbed, dark: isDark);
  }
}

class CliOptions {
  final int? port;
  final String? connectMode;
  final String? targetIp;
  final int? targetPort;
  final String? ledSource;
  final bool autoStart;
  final bool minimize;

  const CliOptions({
    this.port,
    this.connectMode,
    this.targetIp,
    this.targetPort,
    this.ledSource,
    this.autoStart = false,
    this.minimize = false,
  });

  static CliOptions parse(List<String> args) {
    int? port;
    String? connectMode;
    String? targetIp;
    int? targetPort;
    String? ledSource;
    bool autoStart = false;
    bool minimize = false;

    String? nextValue(int i) => i + 1 < args.length ? args[i + 1] : null;

    int? parsePort(String? raw) {
      if (raw == null) return null;
      final value = int.tryParse(raw.trim());
      if (value == null || value < 1 || value > 65535) return null;
      return value;
    }

    String? parseIpv4(String? raw) {
      if (raw == null) return null;
      final trimmed = raw.trim();
      final parsed = InternetAddress.tryParse(trimmed);
      return parsed?.type == InternetAddressType.IPv4 ? trimmed : null;
    }

    String? parseProtocol(String? raw) {
      if (raw == null) return null;
      switch (raw.trim().toLowerCase()) {
        case 'tcp':
          return 'TCP';
        case 'udp':
          return 'UDP';
        default:
          return null;
      }
    }

    String? parseLedSource(String? raw) {
      if (raw == null) return null;
      switch (raw.trim().toLowerCase()) {
        case 'game':
          return 'Game';
        case 'preset':
        case 'present':
          return 'Present';
        default:
          return null;
      }
    }

    for (var i = 0; i < args.length; i++) {
      final arg = args[i].trim();
      if (arg.isEmpty) continue;

      final eqIdx = arg.indexOf('=');
      final key = (eqIdx >= 0 ? arg.substring(0, eqIdx) : arg).toLowerCase();
      final inlineVal = eqIdx >= 0 ? arg.substring(eqIdx + 1) : null;

      switch (key) {
        case '--tcp':
          connectMode = 'TCP';
          break;
        case '--udp':
          connectMode = 'UDP';
          break;
        case '--protocol':
        case '--mode':
          final raw = inlineVal ?? nextValue(i);
          if (inlineVal == null && raw != null) i++;
          final parsed = parseProtocol(raw);
          if (parsed != null) connectMode = parsed;
          break;
        case '--port':
        case '-p':
          final raw = inlineVal ?? nextValue(i);
          if (inlineVal == null && raw != null) i++;
          final parsed = parsePort(raw);
          if (parsed != null) port = parsed;
          break;
        case '--target-ip':
          final raw = inlineVal ?? nextValue(i);
          if (inlineVal == null && raw != null) i++;
          final parsed = parseIpv4(raw);
          if (parsed != null) targetIp = parsed;
          break;
        case '--target-port':
          final raw = inlineVal ?? nextValue(i);
          if (inlineVal == null && raw != null) i++;
          final parsed = parsePort(raw);
          if (parsed != null) targetPort = parsed;
          break;
        case '--led-source':
        case '--led':
          final raw = inlineVal ?? nextValue(i);
          if (inlineVal == null && raw != null) i++;
          final parsed = parseLedSource(raw);
          if (parsed != null) ledSource = parsed;
          break;
        case '--autostart':
        case '--auto-start':
        case '--activate':
          autoStart = true;
          break;
        case '--minimize':
        case '--minimized':
          minimize = true;
          break;
      }
    }

    return CliOptions(
      port: port,
      connectMode: connectMode,
      targetIp: targetIp,
      targetPort: targetPort,
      ledSource: ledSource,
      autoStart: autoStart,
      minimize: minimize,
    );
  }
}

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final cli = CliOptions.parse(args);
  final configIo = ServerIO();
  final baseConfig = await configIo.loadConfig();
  final appConfig = AppConfig(
    port: cli.port ?? baseConfig.port,
    targetIp: cli.targetIp ?? baseConfig.targetIp,
    targetPort: cli.targetPort ?? baseConfig.targetPort,
    ledSource: cli.ledSource ?? baseConfig.ledSource,
    themeMode: baseConfig.themeMode,
    connectMode: cli.connectMode ?? baseConfig.connectMode,
    ledPollFrequency: baseConfig.ledPollFrequency,
    ledSendFrequency: baseConfig.ledSendFrequency,
    gameLedGamma: baseConfig.gameLedGamma,
  );
  await RustLib.init();

  if (Platform.isWindows) {
    await Window.initialize();
    await windowManager.ensureInitialized();
  }

  final serverState = ServerState(initialConfig: appConfig, io: configIo);
  if (cli.autoStart) {
    unawaited(serverState.toggleServer());
  }

  if (Platform.isWindows) {
    WindowOptions windowOptions = const WindowOptions(
      size: Size(1280, 720),
      minimumSize: Size(950, 700),
      center: true,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
      title: "Rustnithm Server",
    );

    windowManager.waitUntilReadyToShow(windowOptions, () async {
      final brightness = PlatformDispatcher.instance.platformBrightness;
      final configuredTheme = ThemeController._themeModeFromConfig(
        appConfig.themeMode,
      );
      final isDark =
          configuredTheme == ThemeMode.dark ||
          (configuredTheme == ThemeMode.system &&
              brightness == Brightness.dark);
      await Window.setEffect(effect: WindowEffect.tabbed, dark: isDark);
      await windowManager.show();
      if (cli.minimize) {
        await windowManager.minimize();
      } else {
        await windowManager.focus();
      }
    });
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: serverState),
        ChangeNotifierProvider(
          create: (_) =>
              ThemeController(initialConfig: appConfig, io: configIo),
        ),
      ],
      child: const RustnithmApp(),
    ),
  );
}

class RustnithmApp extends StatelessWidget {
  const RustnithmApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeMode = context.watch<ThemeController>().themeMode;

    return MaterialApp(
      title: 'Rustnithm Server',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.transparent,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.cyanAccent,
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.transparent,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.cyanAccent,
          brightness: Brightness.dark,
        ),
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatelessWidget {
  const MainScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(32, 8, 32, 16),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 258, child: HeaderBrand()),
                    SizedBox(width: 48),
                    Expanded(child: HeaderConfig()),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32.0),
              child: Divider(
                height: 1,
                thickness: 1,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
            const Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: 16),
                child: Visualizer(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
