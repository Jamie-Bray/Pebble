import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pebble_routines/core/theme/colors.dart';
import 'package:pebble_routines/core/theme/pebble_fonts.dart';
import 'package:pebble_routines/core/ui/pebble_buttons.dart';
import 'package:pebble_routines/core/ui/readable_colors.dart';
import 'package:pebble_routines/features/routines/list/ui/home_ripple_stone.dart';

/// A static example. Nothing is created, photographed or saved during the tour.
class HowItWorksPage extends StatefulWidget {
  const HowItWorksPage({super.key, required this.onDone, required this.onSkip});

  final VoidCallback onDone;
  final VoidCallback onSkip;

  @override
  State<HowItWorksPage> createState() => _HowItWorksPageState();
}

class _HowItWorksPageState extends State<HowItWorksPage> {
  static const _stops = [
    (
      'One step at a time',
      'A routine shows one step at a time. Here’s an example from a routine for leaving the house.',
    ),
    (
      'Photo steps',
      'If a step asks for a photo, tap “Take photo”. You can look back at it in History.',
    ),
    (
      'Tick it off',
      'Tap “Complete step” when you’re done. Pebble saves the time in History.',
    ),
  ];
  int _stop = 0;

  @override
  Widget build(BuildContext context) {
    final (heading, message) = _stops[_stop];
    final done = _stop == _stops.length - 1;
    final ink = context.darkFoundation.textPrimary;
    final secondary = context.readableSecondaryText;
    final exampleTime = MaterialLocalizations.of(context).formatTimeOfDay(
      const TimeOfDay(hour: 8, minute: 15),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, size) => SingleChildScrollView(
                  key: ValueKey(_stop),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: size.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(26, 12, 26, 10),
                          child: Column(
                            children: [
                              Text(
                                '${_stop + 1} of ${_stops.length}',
                                style: PebbleFonts.sans(
                                  fontSize: 14,
                                  color: secondary,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Semantics(
                                header: true,
                                liveRegion: true,
                                child: Text(
                                  heading,
                                  textAlign: TextAlign.center,
                                  style: PebbleFonts.serif(
                                    fontSize: 34,
                                    height: 1.12,
                                    color: ink,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                message,
                                textAlign: TextAlign.center,
                                style: PebbleFonts.sans(
                                  fontSize: 17,
                                  height: 1.42,
                                  color: secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          children: [
                            if (_stop == 1)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 18,
                                ),
                                child: Icon(
                                  LucideIcons.camera,
                                  size: 54,
                                  color: ink,
                                ),
                              )
                            else
                              HomeRippleStone(
                                color: done
                                    ? context.done
                                    : Theme.of(context).colorScheme.primary,
                                checked: done,
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                26,
                                10,
                                26,
                                22,
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'Stove and oven dials off',
                                    textAlign: TextAlign.center,
                                    style: PebbleFonts.serif(
                                      fontSize: 25,
                                      height: 1.16,
                                      color: ink,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    done
                                        ? 'Example · Checked at $exampleTime'
                                        : _stop == 1
                                        ? 'Example · Photo required'
                                        : 'Example · Step 2 of 4',
                                    textAlign: TextAlign.center,
                                    style: PebbleFonts.sans(
                                      fontSize: 15,
                                      color: secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PebbleButton.primary(
                    label: done ? 'Build your first routine' : 'Next',
                    onPressed: done
                        ? widget.onDone
                        : () => setState(() => _stop++),
                  ),
                  if (!done)
                    PebbleButton.tertiary(
                      label: 'Skip',
                      onPressed: widget.onSkip,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
