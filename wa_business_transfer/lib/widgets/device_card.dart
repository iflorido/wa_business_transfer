import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../models/transfer_state.dart';
import '../theme/app_theme.dart';

class DeviceCard extends StatefulWidget {
  final DiscoveredDevice device;
  final VoidCallback onTap;
  final int index;

  const DeviceCard({
    super.key,
    required this.device,
    required this.onTap,
    required this.index,
  });

  @override
  State<DeviceCard> createState() => _DeviceCardState();
}

class _DeviceCardState extends State<DeviceCard>
    with SingleTickerProviderStateMixin {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) {
        setState(() => _isPressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _isPressed = false),
      child: AnimatedScale(
        scale: _isPressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.glass,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.device.isConnecting
                  ? AppTheme.accent.withOpacity(0.6)
                  : AppTheme.glassBorder,
              width: widget.device.isConnecting ? 1.2 : 0.8,
            ),
            boxShadow: widget.device.isConnecting
                ? glowShadow(AppTheme.accent, blur: 20, opacity: 0.2)
                : null,
          ),
          child: Row(
            children: [
              // Icono de dispositivo con señal
              _DeviceIcon(
                connectionType: widget.device.connectionType,
                signalStrength: widget.device.signalStrength,
              ),
              const SizedBox(width: 14),

              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.device.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _connectionLabel(widget.device.connectionType),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 12,
                            color: AppTheme.textDim,
                          ),
                    ),
                  ],
                ),
              ),

              // Estado / flecha
              if (widget.device.isConnecting)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.accent,
                  ),
                )
              else
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 14,
                  color: AppTheme.textDim,
                ),
            ],
          ),
        ),
      )
          .animate(delay: Duration(milliseconds: widget.index * 80))
          .fadeIn(duration: 400.ms)
          .slideX(begin: 0.2, end: 0, duration: 400.ms, curve: Curves.easeOut),
    );
  }

  String _connectionLabel(ConnectionType type) {
    switch (type) {
      case ConnectionType.wifiDirect:
        return 'WiFi Direct · En modo recepción';
      case ConnectionType.bluetooth:
        return 'Bluetooth · En modo recepción';
    }
  }
}

class _DeviceIcon extends StatelessWidget {
  final ConnectionType connectionType;
  final int signalStrength;

  const _DeviceIcon({
    required this.connectionType,
    required this.signalStrength,
  });

  @override
  Widget build(BuildContext context) {
    final color = signalStrength > 70
        ? AppTheme.success
        : signalStrength > 40
            ? AppTheme.warning
            : AppTheme.error;

    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3), width: 0.8),
      ),
      child: Stack(
        children: [
          Center(
            child: Icon(
              Icons.smartphone_rounded,
              color: color,
              size: 22,
            ),
          ),
          Positioned(
            right: 4,
            bottom: 4,
            child: Icon(
              connectionType == ConnectionType.wifiDirect
                  ? Icons.wifi_rounded
                  : Icons.bluetooth_rounded,
              color: AppTheme.textDim,
              size: 10,
            ),
          ),
        ],
      ),
    );
  }
}