import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_theme.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  Future<void> _launch(String url) async {
    // Abre la URL usando el Intent de Android a través del MethodChannel
    try {
      const channel = MethodChannel('com.watransfer.app/system');
      await channel.invokeMethod('launchUrl', {'url': url});
    } catch (_) {
      // Fallback: ignorar si no se puede abrir
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          // Fondo decorativo
          Positioned(
            top: -60, right: -60,
            child: Container(
              width: 280, height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  AppTheme.accent.withValues(alpha: 0.07),
                  Colors.transparent,
                ]),
              ),
            ),
          ),
          Positioned(
            bottom: -40, left: -40,
            child: Container(
              width: 200, height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  AppTheme.accentSend.withValues(alpha: 0.05),
                  Colors.transparent,
                ]),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Top bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Container(
                          width: 40, height: 40,
                          decoration: glassDecoration(borderRadius: 12),
                          child: const Icon(Icons.arrow_back_ios_new_rounded,
                              color: AppTheme.textPrimary, size: 16),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Text('Acerca de',
                          style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                ),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const SizedBox(height: 8),

                        // ── App info ──────────────────────────────
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: glassDecoration(
                            borderColor: AppTheme.accent.withValues(alpha: 0.3),
                            shadows: glowShadow(AppTheme.accent, blur: 24, opacity: 0.08),
                          ),
                          child: Column(
                            children: [
                              Container(
                                width: 72, height: 72,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  gradient: AppTheme.sendGradient,
                                  boxShadow: glowShadow(AppTheme.accentSend, blur: 20, opacity: 0.35),
                                ),
                                child: const Icon(Icons.swap_horiz_rounded,
                                    color: Colors.white, size: 38),
                              ),
                              const SizedBox(height: 16),
                              Text('WA Transfer',
                                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                        fontWeight: FontWeight.bold, fontSize: 22)),
                              const SizedBox(height: 4),
                              Text('Versión 1.0.0',
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        color: AppTheme.textSecondary)),
                              const SizedBox(height: 12),
                              Text(
                                'Transferencia de datos de WhatsApp Business\nentre dispositivos Android vía WiFi Direct.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: AppTheme.textSecondary, height: 1.6),
                              ),
                            ],
                          ),
                        ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.05, end: 0),

                        const SizedBox(height: 16),

                        // ── Desarrollador ─────────────────────────
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: glassDecoration(
                            borderColor: AppTheme.accentSend.withValues(alpha: 0.25),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.person_rounded,
                                      color: AppTheme.accentSend, size: 18),
                                  const SizedBox(width: 8),
                                  Text('Desarrollador',
                                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                            fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const SizedBox(height: 16),

                              // Nombre y descripción
                              Text('Ignacio Florido',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        color: AppTheme.accentSend,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 18)),
                              const SizedBox(height: 6),
                              Text(
                                'Desarrollador Web y Python · Diseñador Gráfico\n'
                                'Máster en Programación Avanzada en Python\n'
                                'para Big Data, Hacking y Machine Learning',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: AppTheme.textSecondary, height: 1.6),
                              ),

                              const SizedBox(height: 20),
                              const Divider(color: AppTheme.glassBorder),
                              const SizedBox(height: 16),

                              // Skills
                              Wrap(
                                spacing: 8, runSpacing: 8,
                                children: [
                                  'Python', 'Django', 'FastAPI', 'Flutter',
                                  'PostgreSQL', 'WordPress', 'Docker', 'IA/ML',
                                ].map((s) => Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: AppTheme.accentSend.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                        color: AppTheme.accentSend.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(s,
                                      style: const TextStyle(
                                          color: AppTheme.accentSend,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500)),
                                )).toList(),
                              ),

                              const SizedBox(height: 20),

                              // Botones de contacto
                              _LinkButton(
                                icon: Icons.language_rounded,
                                label: 'automaworks.es',
                                subtitle: 'Python, IA y Automatización',
                                color: AppTheme.accentSend,
                                onTap: () => _launch('https://automaworks.es/'),
                              ),
                              const SizedBox(height: 10),
                              _LinkButton(
                                icon: Icons.person_pin_rounded,
                                label: 'cv.iflorido.es',
                                subtitle: 'Currículum y portfolio',
                                color: AppTheme.accentReceive,
                                onTap: () => _launch('https://cv.iflorido.es/'),
                              ),
                              const SizedBox(height: 10),
                              _LinkButton(
                                icon: Icons.code_rounded,
                                label: 'github.com/iflorido',
                                subtitle: 'Proyectos y repositorios',
                                color: AppTheme.textSecondary,
                                onTap: () => _launch('https://github.com/iflorido'),
                              ),
                              const SizedBox(height: 10),
                              _LinkButton(
                                icon: Icons.work_rounded,
                                label: 'LinkedIn',
                                subtitle: 'linkedin.com/in/ignacio-florido',
                                color: const Color(0xFF0A66C2),
                                onTap: () => _launch('https://www.linkedin.com/in/ignacio-florido/'),
                              ),
                            ],
                          ),
                        ).animate(delay: 150.ms).fadeIn(duration: 400.ms).slideY(begin: 0.05, end: 0),

                        const SizedBox(height: 16),

                        // ── Empresa ───────────────────────────────
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: glassDecoration(
                            borderColor: AppTheme.accentReceive.withValues(alpha: 0.25),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.business_rounded,
                                      color: AppTheme.accentReceive, size: 18),
                                  const SizedBox(width: 8),
                                  Text('Empresa',
                                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                            fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text('Automa Works',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        color: AppTheme.accentReceive,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 18)),
                              const SizedBox(height: 6),
                              Text(
                                'Especialistas en Python, Integraciones CRM,\n'
                                'IA aplicada y Automatización de Procesos.',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: AppTheme.textSecondary, height: 1.6),
                              ),
                              const SizedBox(height: 16),
                              _LinkButton(
                                icon: Icons.language_rounded,
                                label: 'automaworks.es',
                                subtitle: 'Web corporativa',
                                color: AppTheme.accentReceive,
                                onTap: () => _launch('https://automaworks.es/'),
                              ),
                              const SizedBox(height: 10),
                              _LinkButton(
                                icon: Icons.email_rounded,
                                label: 'contacto@automaworks.es',
                                subtitle: 'Contacto directo',
                                color: AppTheme.textSecondary,
                                onTap: () => _launch('mailto:contacto@automaworks.es'),
                              ),
                            ],
                          ),
                        ).animate(delay: 300.ms).fadeIn(duration: 400.ms).slideY(begin: 0.05, end: 0),

                        const SizedBox(height: 16),

                        // ── Licencia / footer ─────────────────────
                        Text(
                          '© 2026 Ignacio Florido · Automa Works\nTodos los derechos reservados',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: AppTheme.textDim, fontSize: 12, height: 1.6),
                        ).animate(delay: 400.ms).fadeIn(),

                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _LinkButton({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w600,
                          fontSize: 13)),
                  Text(subtitle,
                      style: const TextStyle(
                          color: AppTheme.textSecondary, fontSize: 11)),
                ],
              ),
            ),
            Icon(Icons.open_in_new_rounded,
                color: color.withValues(alpha: 0.5), size: 16),
          ],
        ),
      ),
    );
  }
}