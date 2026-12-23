import 'package:flutter/material.dart';
import 'package:pebble_routines/core/ui/readable_colors.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pebble_routines/core/theme/pebble_fonts.dart';
import 'package:pebble_routines/core/database/routine_step.dart';
import 'package:pebble_routines/features/routines/composer/models/routine_composer_step_draft.dart';

class RoutineComposerStepRow extends StatelessWidget {
  const RoutineComposerStepRow({
    required this.rowKey,
    required this.index,
    required this.step,
    required this.isPrimaryEntryPoint,
    required this.controller,
    required this.focusNode,
    required this.isExpanded,
    required this.onTap,
    required this.onChanged,
    required this.onSubmitted,
    required this.onDelete,
    required this.onToggleRequiresPhoto,
    required this.onPhotoPromptChanged,
    required this.onToggleAllowSkip,
    required this.onVoiceTip,
    this.aiDescribesPhotos = false,
    super.key,
  });

  final GlobalKey rowKey;
  final int index;
  final RoutineComposerStepDraft step;
  final bool isPrimaryEntryPoint;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isExpanded;
  final ValueChanged<String> onChanged;
  final VoidCallback onTap;
  final VoidCallback onSubmitted;
  final VoidCallback onDelete;
  final VoidCallback onToggleRequiresPhoto;
  final ValueChanged<String> onPhotoPromptChanged;
  final VoidCallback onToggleAllowSkip;
  final VoidCallback onVoiceTip;

  /// AI photo descriptions are on for this routine.
  final bool aiDescribesPhotos;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.translucent,
      child: AnimatedContainer(
        key: rowKey,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.only(bottom: 7),
        child: isExpanded
            ? _buildActiveRow(context)
            : _buildSettledRow(context),
      ),
    );
  }

  Widget _buildSettledRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = step.text.trim();

    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: cs.outline.withValues(alpha: 0.14)),
        ),
      ),
      child: Row(
        children: [
          _StepNumber(index: index, active: false),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              text.isEmpty
                  ? (isPrimaryEntryPoint
                        ? 'Start with your first step'
                        : 'Step')
                  : text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                height: 1.35,
                color: text.isEmpty
                    ? context.readableSecondaryText
                    : cs.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 9),
          _StepBadges(step: step),
        ],
      ),
    );
  }

  Widget _buildActiveRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _StepNumber(index: index, active: true),
                const SizedBox(width: 11),
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    onTap: onTap,
                    onChanged: _handleChanged,
                    onSubmitted: (_) => onSubmitted(),
                    textInputAction: TextInputAction.newline,
                    keyboardType: TextInputType.multiline,
                    minLines: 1,
                    maxLines: null,
                    cursorColor: cs.primary,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: cs.onSurface,
                      height: 1.35,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      hintText: isPrimaryEntryPoint
                          ? 'Start with your first step'
                          : 'Step',
                      hintStyle: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: context.readableSecondaryText,
                        height: 1.35,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Delete step',
                  onPressed: onDelete,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                    foregroundColor: context.readableSecondaryText,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(LucideIcons.trash2, size: 17),
                ),
              ],
            ),
          ),
          // The description reads as a quiet second line of the title, not a
          // form field: no box, no label, and the counter only near the limit.
          Padding(
            padding: const EdgeInsets.fromLTRB(47, 0, 14, 10),
            child: TextFormField(
              key: ValueKey('photo-prompt-${step.id}'),
              initialValue: step.photoPrompt,
              onChanged: onPhotoPromptChanged,
              minLines: 1,
              maxLines: 4,
              maxLength: maxStepDescriptionChars,
              buildCounter:
                  (
                    context, {
                    required currentLength,
                    required isFocused,
                    required maxLength,
                  }) => maxLength != null && currentLength >= maxLength - 50
                  ? Text(
                      '$currentLength/$maxLength',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.readableSecondaryText,
                      ),
                    )
                  : null,
              textCapitalization: TextCapitalization.sentences,
              cursorColor: cs.primary,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: cs.onSurface.withValues(alpha: 0.72),
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                hintText: 'Describe this step in detail (optional)',
                hintStyle: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: context.readableSecondaryText,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                _StepOptionAction(
                  tooltip: step.requiresPhoto
                      ? 'A photo will be required to complete this step.'
                      : "This step won't ask for a photo.",
                  icon: step.requiresPhoto
                      ? LucideIcons.check
                      : LucideIcons.camera,
                  label: 'Photo',
                  tone: _StepOptionTone.amber,
                  active: step.requiresPhoto,
                  onPressed: onToggleRequiresPhoto,
                ),
                _StepOptionAction(
                  tooltip: step.allowSkip ? 'Optional step' : 'Required step',
                  icon: step.allowSkip ? LucideIcons.circle : LucideIcons.check,
                  label: step.allowSkip ? 'Optional' : 'Required',
                  tone: _StepOptionTone.sage,
                  active: !step.allowSkip,
                  onPressed: onToggleAllowSkip,
                ),
                _StepOptionAction(
                  tooltip: step.guidanceAudio == null
                      ? 'Add voice tip'
                      : 'Voice tip recorded',
                  icon: step.guidanceAudio == null
                      ? LucideIcons.plus
                      : LucideIcons.check,
                  // The check icon and active tone show it is recorded.
                  label: 'Voice tip',
                  tone: _StepOptionTone.clay,
                  active: step.guidanceAudio != null,
                  onPressed: onVoiceTip,
                ),
              ],
            ),
          ),
          if (step.requiresPhoto) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.info,
                    size: 13,
                    color: cs.onSurface.withValues(alpha: 0.48),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      aiDescribesPhotos
                          ? 'A photo will be required to complete this step. AI uses your description to know what to look for.'
                          : 'A photo will be required to complete this step.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: context.readableSecondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _handleChanged(String value) {
    if (value.contains('\n')) {
      final cleaned = value.replaceAll('\n', '');
      onChanged(cleaned);
      onSubmitted();
      return;
    }
    onChanged(value);
  }
}

class _StepNumber extends StatelessWidget {
  const _StepNumber({required this.index, required this.active});

  final int index;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active ? cs.primary.withValues(alpha: 0.12) : Colors.transparent,
        shape: BoxShape.circle,
      ),
      child: Text(
        '${index + 1}',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: active
              ? context.readableAccentText(cs.primary)
              : context.readableSecondaryText,
        ),
      ),
    );
  }
}

class _StepBadges extends StatelessWidget {
  const _StepBadges({required this.step});

  final RoutineComposerStepDraft step;

  @override
  Widget build(BuildContext context) {
    final badges = <Widget>[
      if (step.requiresPhoto)
        const _StepBadge(icon: LucideIcons.camera, tone: _StepOptionTone.amber),
      if (step.allowSkip)
        const _StepBadge(
          icon: LucideIcons.circle,
          tone: _StepOptionTone.neutral,
        ),
      if (step.guidanceAudio != null)
        const _StepBadge(icon: LucideIcons.volume2, tone: _StepOptionTone.clay),
    ];

    if (badges.isEmpty) return const SizedBox.shrink();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < badges.length; index += 1) ...[
          if (index > 0) const SizedBox(width: 5),
          badges[index],
        ],
      ],
    );
  }
}

class _StepBadge extends StatelessWidget {
  const _StepBadge({required this.icon, required this.tone});

  final IconData icon;
  final _StepOptionTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = _StepToneColors.resolve(context, tone, active: true);
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 13, color: colors.foreground),
    );
  }
}

class _StepOptionAction extends StatelessWidget {
  const _StepOptionAction({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.tone,
    required this.active,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final _StepOptionTone tone;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = _StepToneColors.resolve(context, tone, active: active);
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        hint: tooltip,
        onTap: onPressed,
        excludeSemantics: true,
        child: TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 15),
          label: Text(label),
          style: TextButton.styleFrom(
            foregroundColor: colors.foreground,
            backgroundColor: colors.background,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            minimumSize: const Size(48, 48),
            textStyle: PebbleFonts.sans(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
            shape: const StadiumBorder(),
          ),
        ),
      ),
    );
  }
}

enum _StepOptionTone { neutral, amber, sage, clay }

class _StepToneColors {
  const _StepToneColors({required this.foreground, required this.background});

  final Color foreground;
  final Color background;

  static _StepToneColors resolve(
    BuildContext context,
    _StepOptionTone tone, {
    required bool active,
  }) {
    final cs = Theme.of(context).colorScheme;
    if (!active || tone == _StepOptionTone.neutral) {
      return _StepToneColors(
        foreground: context.readableSecondaryText,
        background: Colors.transparent,
      );
    }

    final color = switch (tone) {
      _StepOptionTone.amber => cs.primary,
      _StepOptionTone.sage => cs.secondary,
      // Red is reserved for destructive actions (DESIGN_DIRECTION.md §3.5).
      _StepOptionTone.clay => cs.secondary,
      _StepOptionTone.neutral => cs.onSurface,
    };

    final background = color.withValues(alpha: 0.11);
    final wash = Color.alphaBlend(
      cs.primary.withValues(alpha: 0.055),
      cs.surface,
    );
    return _StepToneColors(
      foreground: ensureContrast(
        color,
        backgrounds: [Color.alphaBlend(background, wash), cs.surface],
        strongest: cs.onSurface,
      ),
      background: background,
    );
  }
}
