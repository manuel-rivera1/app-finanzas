import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'data/database.dart';
import 'providers/app_privacy_controller.dart';
import 'providers/auth_provider.dart';
import 'providers/bank_inbox_controller.dart';
import 'providers/finance_provider.dart';
import 'screens/app_privacy_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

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
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        builder: (context, child) {
          final userEmail = auth.userEmail;
          if (userEmail == null) return child!;
          Future<String?> activeAccountId() async {
            if (auth.userEmail != userEmail) return null;
            final userId = await auth.service.userId;
            return auth.userEmail == userEmail ? userId : null;
          }

          return KeyedSubtree(
            key: ValueKey(userEmail),
            child: MultiProvider(
              providers: [
                ChangeNotifierProvider(
                  create: (_) {
                    final database = FinanceDatabase(
                      auth.service,
                      onSessionExpired: auth.expireSession,
                      accountIdProvider: activeAccountId,
                    );
                    return FinanceProvider(database)..load();
                  },
                ),
                ChangeNotifierProvider(
                  lazy: false,
                  create: (context) => BankInboxController(
                    context.read<FinanceProvider>().db,
                    activeAccountId,
                  ),
                ),
                ChangeNotifierProvider(create: (_) => AppPrivacyController()),
              ],
              child: AppPrivacyGate(child: child!),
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
