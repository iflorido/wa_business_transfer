import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../models/transfer_state.dart';
import '../theme/app_theme.dart';
import '../services/permission_service.dart';
import 'sender_screen.dart';
import 'receiver_screen.dart';
import 'about_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          // Background ambiance
          _BackgroundGlow(),

          // Content
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 20),

                // Header
                _Header()
                    .animate()
                    .fadeIn(duration: 600.ms)
                    .slideY(begin: -0.1, end: 0),

                const Spacer(),

                // Main buttons
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    children: [
                      _ModeButton(
                        label: 'Enviar',
                        sublabel: 'Este dispositivo envía los datos',
                        icon: Icons.upload_rounded,
                        gradient: AppTheme.sendGradient,
                        glowColor: AppTheme.accentSend,
                        onTap: () => _onModeSelected(context, AppMode.sending),
                      ).animate(delay: 200.ms).fadeIn(duration: 500.ms).slideY(begin: 0.15, end: 0),
                      const SizedBox(height: 16),
                      _ModeButton(
                        label: 'Recibir',
                        sublabel: 'Este dispositivo recibe los datos',
                        icon: Icons.download_rounded,
                        gradient: AppTheme.receiveGradient,
                        glowColor: AppTheme.accentReceive,
                        onTap: () => _onModeSelected(context, AppMode.receiving),
                      ).animate(delay: 350.ms).fadeIn(duration: 500.ms).slideY(begin: 0.15, end: 0),
                    ],
                  ),
                ),

                const Spacer(),

                // Footer
                Padding(
                  padding: const EdgeInsets.only(bottom: 28),
                  child: Column(
                    children: [
                      Text(
                        'Mantén ambos dispositivos cerca durante la transferencia',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontSize: 12, color: AppTheme.textDim),
                      ),
                      const SizedBox(height: 16),
                      GestureDetector(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const AboutScreen()),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.info_outline_rounded,
                                size: 14, color: AppTheme.textDim),
                            const SizedBox(width: 6),
                            Text('Acerca de · Automa Works',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      fontSize: 12,
                                      color: AppTheme.textDim)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ).animate(delay: 500.ms).fadeIn(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onModeSelected(BuildContext context, AppMode mode) async {
    // Solicitar permisos primero
    final result = await PermissionService.requestAllPermissions();

    if (!context.mounted) return;

    if (!result.allGranted) {
      _showPermissionDialog(context, result);
      return;
    }

    context.read<TransferState>().setMode(mode);

    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (_, animation, __) =>
            mode == AppMode.sending ? const SenderScreen() : const ReceiverScreen(),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.05),
                end: Offset.zero,
              ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
              child: child,
            ),
          );
        },
        transitionDuration: const Duration(milliseconds: 400),
      ),
    ).then((_) {
      if (context.mounted) {
        context.read<TransferState>().reset();
      }
    });
  }

  void _showPermissionDialog(BuildContext context, PermissionResult result) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Permisos necesarios',
            style: TextStyle(color: AppTheme.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Para transferir datos necesitamos acceso a:',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 12),
            ...result.deniedPermissions.map((p) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.circle, size: 6, color: AppTheme.warning),
                      const SizedBox(width: 8),
                      Text(p, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
                    ],
                  ),
                )),
            if (result.permanentlyDeniedPermissions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Algunos permisos requieren activación manual en Ajustes.',
                style: TextStyle(color: AppTheme.error, fontSize: 12),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar', style: TextStyle(color: AppTheme.textDim)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              if (result.permanentlyDeniedPermissions.isNotEmpty) {
                await PermissionService.openSettings();
              } else {
                _onModeSelected(context, context.read<TransferState>().mode);
              }
            },
            child: const Text('Conceder permisos', style: TextStyle(color: AppTheme.accent)),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
//  SUBWIDGETS
// ═══════════════════════════════════════════════════════

class _BackgroundGlow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: -100,
          left: -60,
          child: Container(
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                AppTheme.accentReceive.withOpacity(0.12),
                Colors.transparent,
              ]),
            ),
          ),
        ),
        Positioned(
          bottom: -80,
          right: -40,
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                AppTheme.accentSend.withOpacity(0.10),
                Colors.transparent,
              ]),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Logo / icon
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: AppTheme.glass,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppTheme.glassBorder, width: 0.8),
            boxShadow: glowShadow(AppTheme.accent, blur: 30, opacity: 0.2),
          ),
          child: const Center(
            child: Text('WA', style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
              letterSpacing: -1,
            )),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'WA Transfer',
          style: Theme.of(context).textTheme.displayMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Transfiere tu WhatsApp Business\nde forma segura y rápida',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: AppTheme.textSecondary,
                height: 1.5,
              ),
        ),
      ],
    );
  }
}

class _ModeButton extends StatefulWidget {
  final String label;
  final String sublabel;
  final IconData icon;
  final LinearGradient gradient;
  final Color glowColor;
  final VoidCallback onTap;

  const _ModeButton({
    required this.label,
    required this.sublabel,
    required this.icon,
    required this.gradient,
    required this.glowColor,
    required this.onTap,
  });

  @override
  State<_ModeButton> createState() => _ModeButtonState();
}

class _ModeButtonState extends State<_ModeButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: widget.gradient,
            borderRadius: BorderRadius.circular(22),
            boxShadow: _pressed
                ? []
                : glowShadow(widget.glowColor, blur: 25, opacity: 0.35),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(widget.icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.label,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.sublabel,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withOpacity(0.75),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Icon(
                Icons.arrow_forward_rounded,
                color: Colors.white.withOpacity(0.7),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}