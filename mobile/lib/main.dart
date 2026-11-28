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
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.green,
            brightness: Brightness.dark,
          ),
        ),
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
