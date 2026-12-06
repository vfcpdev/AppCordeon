import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/enums.dart';
import '../../core/theme/app_palette.dart';

/// Nivel de complejidad física/ergonómica de un voicing.
enum VoicingDifficulty {
  facil('Fácil', 'F'),
  medio('Medio', 'M'),
  dificil('Difícil', 'D'),
  imposible('Imposible', 'X');

  final String label;
  final String shortLabel;
  const VoicingDifficulty(this.label, this.shortLabel);
}

/// Modelo inmutable de un elemento en la galería de voicings (POO).
class VoicingGalleryItem {
  final int index;
  final BellowsMode bellows;
  final Set<String> buttonIds;
  final bool isCustom;
  final String? customName;
  final VoicingDifficulty? difficulty;

  const VoicingGalleryItem({
    required this.index,
    required this.bellows,
    required this.buttonIds,
    this.isCustom = false,
    this.customName,
    this.difficulty,
  });

  String get displayLabel =>
      (isCustom && customName != null && customName!.trim().isNotEmpty)
          ? customName!.trim()
          : 'V${index + 1}';
}

/// Tarjeta reutilizable que representa un voicing individual en la galería.
class VoicingGalleryCard extends StatelessWidget {
  final VoicingGalleryItem item;
  final bool isSelected;
  final List<List<dynamic>> rows;
  final VoidCallback onTap;

  const VoicingGalleryCard({
    super.key,
    required this.item,
    required this.isSelected,
    required this.rows,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isPush = item.bellows == BellowsMode.push;
    final bellowsColor =
        isPush ? context.palette.tintRedText : context.palette.tintGreenText;
    final accentColor = item.isCustom
        ? Theme.of(context).colorScheme.tertiary
        : bellowsColor;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        width: 126,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? accentColor : const Color(0xFF334155),
            width: isSelected ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.displayLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: isSelected
                          ? accentColor
                          : context.palette.onSolidAccent,
                    ),
                  ),
                ),
                if (item.isCustom) ...[
                  if (item.difficulty != null) ...[
                  const SizedBox(width: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: switch (item.difficulty!) {
                        VoicingDifficulty.facil =>
                          context.palette.tintGreenText.withValues(alpha: 0.2),
                        VoicingDifficulty.medio =>
                          Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.2),
                        VoicingDifficulty.dificil =>
                          Theme.of(
                            context,
                          ).colorScheme.tertiary.withValues(alpha: 0.2),
                        VoicingDifficulty.imposible =>
                          context.palette.tintRedText.withValues(alpha: 0.25),
                      },
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      item.difficulty!.shortLabel,
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        color: switch (item.difficulty!) {
                          VoicingDifficulty.facil =>
                            context.palette.tintGreenText,
                          VoicingDifficulty.medio =>
                            Theme.of(context).colorScheme.primary,
                          VoicingDifficulty.dificil =>
                            Theme.of(context).colorScheme.tertiary,
                          VoicingDifficulty.imposible =>
                            context.palette.tintRedText,
                        },
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'P',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        color: accentColor,
                      ),
                    ),
                  ),
                ],
                if (item.difficulty != null) ...[
                  const SizedBox(width: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: switch (item.difficulty!) {
                        VoicingDifficulty.facil =>
                          context.palette.tintGreenText.withValues(alpha: 0.2),
                        VoicingDifficulty.medio =>
                          Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.2),
                        VoicingDifficulty.dificil =>
                          Theme.of(
                            context,
                          ).colorScheme.tertiary.withValues(alpha: 0.2),
                        VoicingDifficulty.imposible =>
                          context.palette.tintRedText.withValues(alpha: 0.25),
                      },
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      item.difficulty!.shortLabel,
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                        color: switch (item.difficulty!) {
                          VoicingDifficulty.facil =>
                            context.palette.tintGreenText,
                          VoicingDifficulty.medio =>
                            Theme.of(context).colorScheme.primary,
                          VoicingDifficulty.dificil =>
                            Theme.of(context).colorScheme.tertiary,
                          VoicingDifficulty.imposible =>
                            context.palette.tintRedText,
                        },
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 3),
                FaIcon(
                  isPush
                      ? FontAwesomeIcons.arrowRight
                      : FontAwesomeIcons.arrowLeft,
                  size: 9,
                  color: bellowsColor,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int colIdx = 0; colIdx < rows.length; colIdx++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (colIdx != 1) const SizedBox(height: 3.5),
                        ...rows[colIdx].map((btn) {
                          final btnActive = item.buttonIds.contains(btn.id);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 1.5),
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: btnActive
                                    ? accentColor
                                    : const Color(0xFF1E293B),
                                border: Border.all(
                                  color: btnActive
                                      ? accentColor
                                      : const Color(0xFF475569),
                                  width: 0.6,
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Galería reutilizable de tarjetas de voicings.
class VoicingGalleryWidget extends StatelessWidget {
  final List<VoicingGalleryItem> items;
  final int selectedIndex;
  final List<List<dynamic>> rows;
  final ValueChanged<int> onSelect;
  final double maxHeight;

  const VoicingGalleryWidget({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.rows,
    required this.onSelect,
    this.maxHeight = 160,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 400.0;
        final cols = maxW >= 400 ? 3 : (maxW >= 250 ? 2 : 1);
        final cardWidth = ((maxW - spacing * (cols - 1)) / cols).clamp(
          104.0,
          180.0,
        );
        return SizedBox(
          height: maxHeight,
          child: SingleChildScrollView(
            child: Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final item in items)
                  SizedBox(
                    width: cardWidth,
                    child: VoicingGalleryCard(
                      item: item,
                      isSelected: item.index == selectedIndex,
                      rows: rows,
                      onTap: () => onSelect(item.index),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
