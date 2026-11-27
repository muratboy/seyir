import 'package:flutter/material.dart';
import '../logic/l10n.dart';
import '../services/voice_service.dart';
import 'app_font.dart';

/// Ses tanıma ile metin yazdıran alt pencere. Metin ayrıştırılmaz; onaylandığında olduğu gibi kutuya aktarılır.
Future<void> showVoiceInputDialog(
  BuildContext context, {
  required void Function(String text) onConfirmed,
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _VoiceInputModal(onConfirmed: onConfirmed),
  );
}

class _VoiceInputModal extends StatefulWidget {
  final void Function(String text) onConfirmed;

  const _VoiceInputModal({required this.onConfirmed});

  @override
  State<_VoiceInputModal> createState() => _VoiceInputModalState();
}

class _VoiceInputModalState extends State<_VoiceInputModal> with SingleTickerProviderStateMixin {
  bool _isListening = false;
  String _spokenText = '';
  final TextEditingController _textController = TextEditingController();
  late AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);

    _startListening();
  }

  @override
  void dispose() {
    VoiceService.stop();
    _animController.dispose();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _startListening() async {
    setState(() {
      _isListening = true;
      _spokenText = '';
      _textController.clear();
    });

    final success = await VoiceService.startListening(
      onResult: (text) {
        if (!mounted) return;
        setState(() {
          _spokenText = text;
          _textController.text = text;
          _textController.selection = TextSelection.fromPosition(
            TextPosition(offset: text.length),
          );
        });
      },
      onListeningChanged: (listening) {
        if (!mounted) return;
        setState(() => _isListening = listening);
      },
    );

    if (!success && mounted) {
      setState(() => _isListening = false);
    }
  }

  void _confirmAndApply() {
    final trimmed = _spokenText.trim();
    if (trimmed.isEmpty) return;
    VoiceService.stop();
    Navigator.of(context).pop();
    widget.onConfirmed(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final s = strings.value;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Icon(Icons.mic, color: scheme.primary, size: 24),
              const SizedBox(width: 8),
              Text(
                s.isTr ? 'Sesle Yaz' : 'Voice Input',
                style: const TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 12),

          Center(
            child: AnimatedBuilder(
              animation: _animController,
              builder: (context, child) {
                final scale = _isListening ? 1.0 + (_animController.value * 0.15) : 1.0;
                return Transform.scale(
                  scale: scale,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(44),
                    onTap: () {
                      if (_isListening) {
                        VoiceService.stop();
                        setState(() => _isListening = false);
                      } else {
                        _startListening();
                      }
                    },
                    child: Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isListening ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                        border: Border.all(
                          color: _isListening ? scheme.primary : Colors.transparent,
                          width: 3,
                        ),
                        boxShadow: _isListening
                            ? [
                                BoxShadow(
                                  color: scheme.primary.withValues(alpha: 0.3),
                                  blurRadius: 18,
                                  spreadRadius: 2,
                                ),
                              ]
                            : null,
                      ),
                      child: Icon(
                        _isListening ? Icons.mic : Icons.mic_none,
                        size: 40,
                        color: _isListening ? scheme.primary : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),

          Center(
            child: Text(
              _isListening
                  ? (s.isTr ? 'Dinleniyor... Şimdi konuşun' : 'Listening... Speak now')
                  : (s.isTr ? 'Mikrofona dokunup konuşun' : 'Tap mic to speak'),
              style: TextStyle(
                fontSize: AppFont.body,
                color: _isListening ? scheme.primary : scheme.outline,
                fontWeight: _isListening ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
          const SizedBox(height: 16),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _spokenText.isNotEmpty ? scheme.primary.withValues(alpha: 0.6) : scheme.outlineVariant,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  Icons.edit_note_rounded,
                  size: 22,
                  color: _spokenText.isNotEmpty ? scheme.primary : scheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _textController,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      filled: false,
                      hintText: s.isTr ? 'Konuşun ya da metni düzeltin...' : 'Speak or edit text...',
                      hintStyle: TextStyle(fontSize: AppFont.body, color: scheme.outline),
                    ),
                    style: const TextStyle(fontSize: AppFont.body, fontWeight: FontWeight.w600),
                    onChanged: (text) => setState(() => _spokenText = text),
                    onSubmitted: (_) => _confirmAndApply(),
                  ),
                ),
                if (_spokenText.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _textController.clear();
                      setState(() => _spokenText = '');
                    },
                  ),
              ],
            ),
          ),

          if (_spokenText.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _confirmAndApply,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.check_rounded),
              label: Text(
                s.isTr ? 'Kutuya Yaz' : 'Use Text',
                style: const TextStyle(fontSize: AppFont.subtitle, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
