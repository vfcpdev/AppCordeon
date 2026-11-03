import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

/// Control de BPM compacto y editable con cuadro de texto y flechas caret de incremento/decremento.
/// Reutilizable entre Compás y el Panel de Bajos para garantizar consistencia visual y de comportamiento.
class BpmInputControl extends StatefulWidget {
  final int bpm;
  final ValueChanged<int> onChanged;
  final bool compact;
  final Key? textKey;

  const BpmInputControl({
    super.key,
    required this.bpm,
    required this.onChanged,
    this.compact = false,
    this.textKey,
  });

  @override
  State<BpmInputControl> createState() => _BpmInputControlState();
}

class _BpmInputControlState extends State<BpmInputControl> {
  late TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.bpm.toString());
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) {
        _commitValue();
      }
    });
  }

  @override
  void didUpdateWidget(covariant BpmInputControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bpm != widget.bpm && !_focusNode.hasFocus) {
      _controller.text = widget.bpm.toString();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _commitValue() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed != null && parsed >= 30 && parsed <= 300) {
      widget.onChanged(parsed);
    } else {
      _controller.text = widget.bpm.toString();
    }
  }

  void _step(int delta) {
    final current = int.tryParse(_controller.text.trim()) ?? widget.bpm;
    final next = (current + delta).clamp(30, 300);
    _controller.text = next.toString();
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 0.9),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.compact) ...[
            const Text(
              'BPM',
              style: TextStyle(
                fontSize: 7.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF64748B),
              ),
            ),
            const SizedBox(width: 2),
          ],
          // Cuadro de texto editable
          SizedBox(
            width: 32,
            height: 18,
            child: TextField(
              key: widget.textKey,
              controller: _controller,
              focusNode: _focusNode,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
              ),
              onSubmitted: (_) => _commitValue(),
            ),
          ),
          // Flechas subir / bajar
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () => _step(1),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 1),
                  child: FaIcon(
                    FontAwesomeIcons.caretUp,
                    size: 8,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
              InkWell(
                onTap: () => _step(-1),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 1),
                  child: FaIcon(
                    FontAwesomeIcons.caretDown,
                    size: 8,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

