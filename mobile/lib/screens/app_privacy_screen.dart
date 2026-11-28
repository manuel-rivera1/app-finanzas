import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_privacy_controller.dart';
import '../providers/auth_provider.dart';
import '../services/app_privacy_service.dart';

class AppPrivacyGate extends StatelessWidget {
  const AppPrivacyGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppPrivacyService.supported) return child;
    final privacy = context.watch<AppPrivacyController>();
    final obscured = privacy.obscured;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: obscured,
          child: ExcludeFocus(
            excluding: obscured,
            child: TickerMode(enabled: !obscured, child: child),
          ),
        ),
        if (obscured) _LockedScreen(privacy: privacy),
      ],
    );
  }
}

class _LockedScreen extends StatelessWidget {
  const _LockedScreen({required this.privacy});

  final AppPrivacyController privacy;

  @override
  Widget build(BuildContext context) {
    final settings = privacy.settings;
    final auth = context.read<AuthProvider>();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline,
                      size: 48, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 16),
                  Text('FinanControl',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  if (settings != null)
                    Text(
                      settings.deviceSecure
                          ? 'Verifica tu identidad con el bloqueo de Android.'
                          : 'Configura un PIN, patrón o contraseña en Android para desbloquear.',
                      textAlign: TextAlign.center,
                    ),
                  if (privacy.error case final message?) ...[
                    const SizedBox(height: 12),
                    Text(message, textAlign: TextAlign.center),
                  ],
                  const SizedBox(height: 20),
                  if (privacy.busy)
                    const CircularProgressIndicator()
                  else if (settings == null)
                    FilledButton(
                      onPressed: privacy.load,
                      child: const Text('Reintentar'),
                    )
                  else if (settings.deviceSecure)
                    FilledButton(
                      onPressed: privacy.unlock,
                      child: const Text('Desbloquear'),
                    )
                  else
                    FilledButton(
                      onPressed: privacy.openSecuritySettings,
                      child: const Text('Seguridad de Android'),
                    ),
                  TextButton(
                    onPressed: privacy.busy ? null : auth.logout,
                    child: const Text('Cerrar sesión'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppPrivacyScreen extends StatelessWidget {
  const AppPrivacyScreen({super.key});

  static bool get supported => AppPrivacyService.supported;

  @override
  Widget build(BuildContext context) {
    final privacy = context.watch<AppPrivacyController>();
    final settings = privacy.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Privacidad')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (settings != null) ...[
            SwitchListTile(
              title: const Text('Bloqueo de la aplicación'),
              subtitle: const Text(
                'Pide el PIN, patrón, contraseña o biometría segura de Android '
                'al abrir la app y cuando se cumpla el tiempo de bloqueo.',
              ),
              value: settings.lockEnabled,
              onChanged: privacy.busy || !settings.deviceSecure
                  ? null
                  : privacy.setLock,
            ),
            if (settings.lockEnabled) Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: DropdownButtonFormField<int>(
                key: ValueKey(settings.autoLockSeconds),
                initialValue: settings.autoLockSeconds,
                decoration: const InputDecoration(labelText: 'Bloqueo al volver a la aplicación'),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Inmediatamente')),
                  DropdownMenuItem(value: 30, child: Text('Después de 30 segundos')),
                  DropdownMenuItem(value: 60, child: Text('Después de 1 minuto')),
                  DropdownMenuItem(value: 300, child: Text('Después de 5 minutos')),
                ],
                onChanged: privacy.busy || !settings.deviceSecure ? null : (value) {
                  if (value != null) privacy.setAutoLockSeconds(value);
                },
              ),
            ),
            if (!settings.deviceSecure)
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Configurar bloqueo de Android'),
                onTap: privacy.busy ? null : privacy.openSecuritySettings,
              ),
            SwitchListTile(
              title: const Text('Proteger pantalla'),
              subtitle: Text(settings.lockEnabled
                  ? 'El bloqueo protege la vista de recientes y las capturas de pantalla.'
                  : 'Oculta FinanControl en recientes e impide capturas de pantalla.'),
              value: settings.hideScreen || settings.lockEnabled,
              onChanged: privacy.busy || settings.lockEnabled
                  ? null
                  : privacy.setHideScreen,
            ),
          ],
          if (privacy.busy) const LinearProgressIndicator(),
          if (privacy.error case final error?)
            ListTile(
                leading: const Icon(Icons.info_outline), title: Text(error)),
        ],
      ),
    );
  }
}
