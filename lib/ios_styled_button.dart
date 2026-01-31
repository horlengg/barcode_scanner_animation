


import 'dart:async';
import 'package:flutter/material.dart' hide BoxDecoration, BoxShadow;


class IOSStyledButton extends StatefulWidget {
  
  const IOSStyledButton({
    super.key,
    required this.child,
    required this.onClick
  });

  final Widget child;
  final GestureTapCallback onClick;

  @override
  State<IOSStyledButton> createState() => _IOSStyledButtonState();
}

class _IOSStyledButtonState extends State<IOSStyledButton> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 100),
      vsync: this,
    );
    
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.8).animate(
      CurvedAnimation(parent: _controller, curve: Curves.ease),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    if(_controller.isAnimating) return;
    _controller.forward();
  }

  void _handleTapUp(TapUpDetails details) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: 100),() {
      _controller.reverse();
    });
  }

  void _handleTapCancel() {
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onTap: widget.onClick,
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: widget.child
      ),
    );
  }
}