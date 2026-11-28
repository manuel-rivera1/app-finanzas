import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/movement.dart';
import '../providers/auth_provider.dart';
import '../providers/finance_provider.dart';
import '../services/report_service.dart';
import '../utils/money.dart';
import 'finance_modules_screen.dart';
import 'movement_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  DateTime month = DateTime.now();
  int half = DateTime.now().day <= 15 ? 1 : 2;
  int selectedTab = 0;

  void shift(int delta) => setState(() {
        month = DateTime(month.year, month.month + delta);
      });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FinanceProvider>();
    final authProvider = context.watch<AuthProvider>();
    final items = provider.period(month, half);
    final income = provider.total(items, true);
    final expense = provider.total(items, false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('FinanControl'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Exportar informe del período',
            onSelected: (format) => _export(format, items),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'pdf', child: Text('Exportar a PDF')),
              PopupMenuItem(value: 'excel', child: Text('Exportar a Excel')),
            ],
            icon: const Icon(Icons.file_download_outlined),
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: authProvider.logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MovementScreen()),
        ),
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedTab,
        onDestinationSelected: (index) => setState(() => selectedTab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard),
            label: 'Resumen',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Movimientos',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Finanzas',
          ),
        ],
      ),
      body: provider.loading
          ? const Center(child: CircularProgressIndicator())
          : provider.error != null
              ? Center(
                  child: TextButton(
                    onPressed: provider.load,
                    child: Text('${provider.error}\nReintentar'),
                  ),
                )
              : AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: selectedTab == 0
                      ? _dashboard(
                          provider,
                          items,
                          income,
                          expense,
                          authProvider.displayName,
                        )
                      : selectedTab == 1
                          ? _history(provider, items)
                          : const FinanceModulesScreen(),
                ),
    );
  }

  Future<void> _export(String format, List<Movement> items) async {
    try {
      if (format == 'pdf') {
        await ReportService.sharePdf(items);
      } else {
        await ReportService.shareExcel(items);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo exportar el informe: $error')),
        );
      }
    }
  }

  Widget _periodControls() => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () => shift(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${month.month}/${month.year}'),
              IconButton(
                onPressed: () => shift(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Mes')),
              ButtonSegment(value: 1, label: Text('1–15')),
              ButtonSegment(value: 2, label: Text('16–fin')),
            ],
            selected: {half},
            onSelectionChanged: (value) => setState(() => half = value.first),
          ),
        ],
      );

  Widget _dashboard(
    FinanceProvider provider,
    List<Movement> items,
    int income,
    int expense,
    String? displayName,
  ) {
    final categories = <String, int>{};
    for (final movement in items.where((movement) => !movement.income)) {
      categories.update(
        movement.category,
        (value) => value + movement.amount,
        ifAbsent: () => movement.amount,
      );
    }

    return ListView(
      key: const ValueKey('dashboard'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        if (displayName != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Hola, $displayName',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        if (provider.syncing) _syncProgress(),
        if (provider.syncError != null) _syncWarning(provider),
        _periodControls(),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Saldo del período'),
                Text(
                  money(income - expense),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Ingresos: ${money(income)}',
                  style: const TextStyle(color: Colors.greenAccent),
                ),
                Text(
                  'Gastos: ${money(expense)}',
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('Gastos por categoría',
            style: Theme.of(context).textTheme.titleMedium),
        if (categories.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Aún no hay gastos en este período.'),
          ),
        for (final category in categories.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${category.key}: ${money(category.value)}'),
                LinearProgressIndicator(
                  value: category.value / expense,
                  color: Colors.redAccent,
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Text('Movimientos recientes',
            style: Theme.of(context).textTheme.titleMedium),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No hay movimientos en este período.'),
          ),
        for (final movement in items.take(5)) _movementTile(provider, movement),
        if (items.length > 5)
          TextButton(
            onPressed: () => setState(() => selectedTab = 1),
            child: const Text('Ver todos los movimientos'),
          ),
      ],
    );
  }

  Widget _history(FinanceProvider provider, List<Movement> items) => ListView(
        key: const ValueKey('history'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (provider.syncing) _syncProgress(),
          if (provider.syncError != null) _syncWarning(provider),
          _periodControls(),
          const SizedBox(height: 12),
          Text('Historial de movimientos',
              style: Theme.of(context).textTheme.titleLarge),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No hay movimientos en este período.'),
            ),
          for (final movement in items) _movementTile(provider, movement),
        ],
      );

  Widget _syncWarning(FinanceProvider provider) => Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: ListTile(
          leading: const Icon(Icons.cloud_off),
          title: const Text('Cambios pendientes de sincronización'),
          subtitle: Text(provider.syncError!),
          trailing: IconButton(
            tooltip: 'Reintentar sincronización',
            onPressed: provider.synchronize,
            icon: const Icon(Icons.sync),
          ),
        ),
      );

  Widget _syncProgress() => const Card(
        child: ListTile(
          leading: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          title: Text('Sincronizando cambios'),
          subtitle: Text(
            'Render gratuito puede tardar hasta 90 segundos al despertar.',
          ),
        ),
      );

  Widget _movementTile(FinanceProvider provider, Movement movement) => ListTile(
        leading: Icon(
          movement.income ? Icons.south_west : Icons.north_east,
          color: movement.income ? Colors.greenAccent : Colors.redAccent,
        ),
        title: Text(movement.title),
        subtitle: Text(
          '${movement.category} · ${movement.date.day}/${movement.date.month}'
          '${movement.description.isEmpty ? '' : ' · ${movement.description}'}',
        ),
        trailing: Text(
          '${movement.income ? '+' : '-'}${money(movement.amount)}',
          style: TextStyle(
            color: movement.income ? Colors.greenAccent : Colors.redAccent,
          ),
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MovementScreen(movement: movement),
          ),
        ),
        onLongPress: () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('¿Eliminar movimiento?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancelar'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Eliminar'),
                ),
              ],
            ),
          );
          if (confirmed != true || !context.mounted) return;
          try {
            await provider.remove(movement.id!);
          } catch (error) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('No se pudo eliminar: $error')),
              );
            }
          }
        },
      );
}
