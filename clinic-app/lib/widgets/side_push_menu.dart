import 'package:flutter/material.dart';

/// A ChatGPT-style side panel: instead of overlaying the screen like a stock
/// [Drawer], it pushes the main content sideways to reveal itself underneath,
/// while [footer] (a floating bottom bar that would otherwise look like it's
/// just along for the ride) fades and slides out of the way instead of being
/// dragged across the screen with the rest of the content.
///
/// Open it programmatically via the [SidePushMenuState] key, or drag in from
/// the leading screen edge (mirrors [Scaffold]'s own drawer edge-drag width);
/// once open, dragging or tapping the pushed content puts it away again.
class SidePushMenu extends StatefulWidget {
  final Widget menu;
  final Widget body;
  final Widget? footer;
  final double menuWidthFraction;
  final double maxMenuWidth;
  final ValueChanged<bool>? onOpenChanged;

  const SidePushMenu({
    super.key,
    required this.menu,
    required this.body,
    this.footer,
    this.menuWidthFraction = 0.82,
    this.maxMenuWidth = 320,
    this.onOpenChanged,
  });

  @override
  State<SidePushMenu> createState() => SidePushMenuState();
}

class SidePushMenuState extends State<SidePushMenu> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  bool _reportedOpen = false;

  bool get isOpen => _controller.value > 0.5;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_notifyOpenChanged);
  }

  void _notifyOpenChanged() {
    final open = _controller.value > 0;
    if (open != _reportedOpen) {
      _reportedOpen = open;
      widget.onOpenChanged?.call(open);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void openMenu() => _controller.animateTo(1, curve: Curves.easeOutCubic);
  void closeMenu() => _controller.animateTo(0, curve: Curves.easeOutCubic);
  void toggleMenu() => isOpen ? closeMenu() : openMenu();

  double _menuWidth(double availableWidth) {
    final width = availableWidth * widget.menuWidthFraction;
    return width > widget.maxMenuWidth ? widget.maxMenuWidth : width;
  }

  void _onDragUpdate(DragUpdateDetails details, double menuWidth, double sign) {
    final next = _controller.value + (details.primaryDelta ?? 0) * sign / menuWidth;
    _controller.value = next.clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details, double sign) {
    final velocity = details.velocity.pixelsPerSecond.dx * sign;
    if (velocity.abs() > 300) {
      velocity > 0 ? openMenu() : closeMenu();
    } else {
      _controller.value > 0.5 ? openMenu() : closeMenu();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final sign = isRtl ? -1.0 : 1.0;

    // Measured from this widget's own constraints (not MediaQuery's screen size) so the push
    // distance always matches the space actually available to it, however it's embedded.
    return LayoutBuilder(
      builder: (context, constraints) {
        final menuWidth = _menuWidth(constraints.maxWidth);

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Align(
              alignment: isRtl ? Alignment.centerRight : Alignment.centerLeft,
              child: SizedBox(width: menuWidth, height: double.infinity, child: widget.menu),
            ),
            AnimatedBuilder(
              animation: _controller,
              child: widget.body,
              builder: (context, child) {
                final value = _controller.value;
                final dx = menuWidth * value * sign;
                return Transform.translate(
                  offset: Offset(dx, 0),
                  child: Material(
                    elevation: value > 0.001 ? 10 : 0,
                    shadowColor: Colors.black45,
                    child: Stack(
                      children: [
                        child!,
                        if (value > 0)
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: closeMenu,
                              onHorizontalDragUpdate: (d) => _onDragUpdate(d, menuWidth, sign),
                              onHorizontalDragEnd: (d) => _onDragEnd(d, sign),
                              child: Container(color: Colors.black.withOpacity(0.12 * value)),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (widget.footer != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedBuilder(
                  animation: _controller,
                  child: widget.footer,
                  builder: (context, child) {
                    final value = _controller.value;
                    return IgnorePointer(
                      ignoring: value > 0.01,
                      child: Opacity(
                        opacity: (1 - value).clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, 24 * value),
                          child: child,
                        ),
                      ),
                    );
                  },
                ),
              ),
            Positioned(
              left: isRtl ? null : 0,
              right: isRtl ? 0 : null,
              top: 0,
              bottom: 0,
              width: 20,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) => _onDragUpdate(d, menuWidth, sign),
                onHorizontalDragEnd: (d) => _onDragEnd(d, sign),
              ),
            ),
          ],
        );
      },
    );
  }
}
