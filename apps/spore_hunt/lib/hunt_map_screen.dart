import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A pre-determined public-land geo-drop loaded from an offline `.sporepack`.
class HuntDropPin {
  final String id;
  final String areaLabel;
  final String publicLandTag;
  final double distanceMeters;
  final double bearingRadians;
  final double rewardSpore;
  final bool isTrailBonus;
  final bool claimed;

  const HuntDropPin({
    required this.id,
    required this.areaLabel,
    required this.publicLandTag,
    required this.distanceMeters,
    required this.bearingRadians,
    required this.rewardSpore,
    this.isTrailBonus = false,
    this.claimed = false,
  });

  bool get inCaptureRange => distanceMeters <= 45.0;

  HuntDropPin copyWith({bool? claimed}) => HuntDropPin(
        id: id,
        areaLabel: areaLabel,
        publicLandTag: publicLandTag,
        distanceMeters: distanceMeters,
        bearingRadians: bearingRadians,
        rewardSpore: rewardSpore,
        isTrailBonus: isTrailBonus,
        claimed: claimed ?? this.claimed,
      );
}

/// Minimalist, full-bleed Spore Hunt screen modeled after Fog of World,
/// Turf, Cachly, and Pikmin Bloom.
class HuntMapScreen extends StatefulWidget {
  final String regionLabel;
  final bool sporeWalletConnected;
  final List<HuntDropPin> initialDrops;
  final Future<bool> Function(HuntDropPin drop)? onClaimInSpore;
  final VoidCallback? onImportPackTap;

  const HuntMapScreen({
    super.key,
    required this.regionLabel,
    required this.sporeWalletConnected,
    required this.initialDrops,
    this.onClaimInSpore,
    this.onImportPackTap,
  });

  @override
  State<HuntMapScreen> createState() => _HuntMapScreenState();
}

class _HuntMapScreenState extends State<HuntMapScreen>
    with SingleTickerProviderStateMixin {
  static const _paper = Color(0xFFF7F3EC);
  static const _parkSage = Color(0xFFB5CEBE);
  static const _matteRed = Color(0xFF7E2429);
  static const _plum = Color(0xFF56345C);
  static const _ochre = Color(0xFFD4963B);
  static const _ink = Color(0xFF221728);

  late final AnimationController _pulseCtrl;
  late List<HuntDropPin> _drops;
  int _selectedIndex = 0;
  int _caughtCount = 0;
  bool _claiming = false;

  @override
  void initState() {
    super.initState();
    _drops = List<HuntDropPin>.from(widget.initialDrops);
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  HuntDropPin? get _selectedDrop =>
      _drops.isEmpty ? null : _drops[_selectedIndex.clamp(0, _drops.length - 1)];

  Future<void> _handleClaim() async {
    final drop = _selectedDrop;
    if (drop == null || drop.claimed || !drop.inCaptureRange || _claiming) return;

    if (!widget.sporeWalletConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connect the Spore wallet app first to claim drops.'),
        ),
      );
      return;
    }

    setState(() => _claiming = true);
    try {
      final ok = await (widget.onClaimInSpore?.call(drop) ?? Future.value(true));
      if (ok && mounted) {
        setState(() {
          _drops[_selectedIndex] = drop.copyWith(claimed: true);
          _caughtCount++;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Claimed +${drop.rewardSpore.toStringAsFixed(2)} SPORE in Spore wallet',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _claiming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedDrop;

    return Scaffold(
      backgroundColor: _paper,
      body: Stack(
        children: [
          // 1. Full-bleed flat minimalist map canvas (90%+ of screen)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (context, _) => CustomPaint(
                painter: _MinimalFlatMapPainter(
                  pulse: _pulseCtrl.value,
                  drops: _drops,
                  selectedIndex: _selectedIndex,
                ),
              ),
            ),
          ),

          // Interactive tap targets for each drop pin
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final center = Offset(
                  constraints.maxWidth / 2,
                  constraints.maxHeight * 0.46,
                );
                return Stack(
                  children: [
                    for (var i = 0; i < _drops.length; i++)
                      _buildPinHitTarget(center, i, _drops[i]),
                  ],
                );
              },
            ),
          ),

          // 2. Single translucent floating top HUD pill (Fog of World / Cachly style)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xEEFFFDF9),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFDDD2E3)),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x14221728),
                            blurRadius: 14,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.sporeWalletConnected
                                  ? const Color(0xFF5A826C)
                                  : _matteRed,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${widget.regionLabel} • $_caughtCount caught',
                              style: const TextStyle(
                                color: _ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            widget.sporeWalletConnected
                                ? 'Spore Linked'
                                : 'Link Spore',
                            style: TextStyle(
                              color: widget.sporeWalletConnected
                                  ? const Color(0xFF2E5A42)
                                  : _matteRed,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _CircleMapButton(
                    icon: Icons.folder_zip_outlined,
                    tooltip: 'Import .sporepack',
                    onTap: widget.onImportPackTap,
                  ),
                ],
              ),
            ),
          ),

          // 3. Minimal floating bottom catch card (Turf / Cachly style)
          if (selected != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 20,
              child: SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xF8FFFDF9),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xFFDDD2E3)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1E221728),
                        blurRadius: 24,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: selected.isTrailBonus ? _ochre : _matteRed,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              selected.claimed
                                  ? '✓'
                                  : selected.rewardSpore.toStringAsFixed(1),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  selected.areaLabel,
                                  style: const TextStyle(
                                    color: _ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${selected.publicLandTag} • '
                                  '${selected.distanceMeters.round()} m '
                                  '${selected.inCaptureRange ? '• In Range' : 'away'}',
                                  style: const TextStyle(
                                    color: Color(0xFF5B4C64),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '+${selected.rewardSpore.toStringAsFixed(2)}',
                            style: const TextStyle(
                              color: _matteRed,
                              fontWeight: FontWeight.w800,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                selected.inCaptureRange && !selected.claimed
                                    ? _matteRed
                                    : _plum,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: selected.claimed ||
                                  !selected.inCaptureRange ||
                                  _claiming
                              ? null
                              : _handleClaim,
                          child: Text(
                            selected.claimed
                                ? 'Claimed in Spore ✓'
                                : selected.inCaptureRange
                                    ? 'Catch & Claim in Spore'
                                    : 'Walk ${(selected.distanceMeters - 45).ceil()} m closer to catch',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPinHitTarget(Offset center, int index, HuntDropPin drop) {
    final distPx = (drop.distanceMeters * 1.45).clamp(24.0, 155.0);
    final dx = center.dx + math.cos(drop.bearingRadians) * distPx;
    final dy = center.dy + math.sin(drop.bearingRadians) * distPx;

    return Positioned(
      left: dx - 24,
      top: dy - 24,
      width: 48,
      height: 48,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => setState(() => _selectedIndex = index),
      ),
    );
  }
}

class _CircleMapButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _CircleMapButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xEEFFFDF9),
      shape: const CircleBorder(
        side: BorderSide(color: Color(0xFFDDD2E3)),
      ),
      elevation: 2,
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: const Color(0xFF56345C), size: 20),
        onPressed: onTap,
      ),
    );
  }
}

class _MinimalFlatMapPainter extends CustomPainter {
  final double pulse;
  final List<HuntDropPin> drops;
  final int selectedIndex;

  _MinimalFlatMapPainter({
    required this.pulse,
    required this.drops,
    required this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.46);

    // Flat warm map background
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFECE6DA),
    );

    // Subtle flat public-park zones (Pikmin Bloom / Fog of World calm aesthetic)
    final parkPaint = Paint()..color = const Color(0xFFB5CEBE);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center.translate(-55, -75), width: 170, height: 115),
        const Radius.circular(32),
      ),
      parkPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center.translate(72, 48), width: 155, height: 120),
        const Radius.circular(36),
      ),
      parkPaint,
    );

    // Clean flat footpaths
    final pathPaint = Paint()
      ..color = const Color(0xFFDDD4C5)
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(0, center.dy - 24),
      Offset(size.width, center.dy - 48),
      pathPaint,
    );
    canvas.drawLine(
      Offset(center.dx - 18, 0),
      Offset(center.dx + 22, size.height),
      pathPaint,
    );

    // Fog-of-war subtle cleared aura + 45 m capture ring around player
    const captureRadiusPx = 65.0;
    canvas.drawCircle(
      center,
      captureRadiusPx * (0.85 + 0.35 * pulse),
      Paint()
        ..color = const Color(0xFF56345C).withValues(alpha: (1.0 - pulse) * 0.16)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      captureRadiusPx,
      Paint()
        ..color = const Color(0xFF56345C).withValues(alpha: 0.35)
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );

    // Player dot
    canvas.drawCircle(center, 10, Paint()..color = Colors.white);
    canvas.drawCircle(center, 7, Paint()..color = const Color(0xFF56345C));

    // Crisp drop pins
    for (var i = 0; i < drops.length; i++) {
      final d = drops[i];
      final distPx = (d.distanceMeters * 1.45).clamp(24.0, 155.0);
      final pos = Offset(
        center.dx + math.cos(d.bearingRadians) * distPx,
        center.dy + math.sin(d.bearingRadians) * distPx,
      );
      final isSelected = i == selectedIndex;
      final pinColor = d.claimed
          ? const Color(0xFF5A826C)
          : (d.isTrailBonus ? const Color(0xFFD4963B) : const Color(0xFF7E2429));

      if (!d.claimed && d.inCaptureRange) {
        canvas.drawCircle(
          pos,
          16 + 10 * pulse,
          Paint()..color = pinColor.withValues(alpha: (1.0 - pulse) * 0.30),
        );
      }

      canvas.drawCircle(
        pos,
        isSelected ? 17 : 13,
        Paint()..color = isSelected ? const Color(0xFF221728) : Colors.white,
      );
      canvas.drawCircle(
        pos,
        isSelected ? 14 : 11,
        Paint()..color = pinColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MinimalFlatMapPainter oldDelegate) =>
      oldDelegate.pulse != pulse ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.drops != drops;
}
