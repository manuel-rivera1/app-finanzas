import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'data/database.dart';
import 'providers/auth_provider.dart';
import 'providers/finance_provider.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

void main() => runApp(
      ChangeNotifierProvider(
        create: (_) => AuthProvider()..initialize(),
        child: const FinanControl(),
      ),
    );

class FinanControl extends StatelessWidget {
  const FinanControl({super.key});

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFB88A27),
      brightness: brightness,
    ).copyWith(
      primary: dark ? const Color(0xFFE0B84F) : const Color(0xFF775600),
      onPrimary: dark ? const Color(0xFF1D180A) : Colors.white,
      secondary: dark ? const Color(0xFFD0B66A) : const Color(0xFF665A3D),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          dark ? const Color(0xFF101113) : const Color(0xFFF5F5F1),
      appBarTheme: AppBarTheme(
        backgroundColor:
            dark ? const Color(0xFF101113) : const Color(0xFFF5F5F1),
        foregroundColor: scheme.onSurface,
        elevation: 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'FinanControl',
        locale: const Locale('es', 'CO'),
        supportedLocales: const [Locale('es', 'CO')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        themeMode: auth.themeMode,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        builder: (context, child) {
          if (!auth.authenticated) return child!;
          return KeyedSubtree(
            key: ValueKey(auth.userEmail),
            child: ChangeNotifierProvider(
              create: (_) {
                final database = FinanceDatabase(
                  auth.service,
                  onSessionExpired: auth.expireSession,
                );
                return FinanceProvider(database)..load();
              },
              child: child!,
            ),
          );
        },
        home: const _AppEntry());
  }
}

class _AppEntry extends StatelessWidget {
  const _AppEntry();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (auth.initializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!auth.authenticated) return const AuthScreen();
    return const HomeScreen();
  }
}
