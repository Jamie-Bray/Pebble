// lib/features/settings/ui/settings_screen.dart
import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:pebble_routines/core/config/app_version.dart";
import "package:pebble_routines/core/config/legal_links.dart";
import "package:pebble_routines/core/home_widget/home_widget_setup.dart";
import "package:pebble_routines/core/share/pebble_share.dart";
import "package:pebble_routines/core/share/share_messages.dart";
import "package:pebble_routines/core/theme/colors.dart";
import "package:pebble_routines/core/theme/pebble_fonts.dart";
import "package:pebble_routines/core/ui/zen_notifications.dart";
import "package:url_launcher/url_launcher.dart";
import "package:pebble_routines/features/settings/ui/appearance_screen.dart";
import "package:pebble_routines/features/settings/ui/legal_about_screen.dart";
import "package:lucide_icons_flutter/lucide_icons.dart";
import "package:go_router/go_router.dart";
import "package:pebble_routines/core/ui/readable_colors.dart";
import "package:pebble_routines/core/ui/adaptive_layout.dart";
import "package:pebble_routines/core/ui/pebble_navigation.dart";
import "package:pebble_routines/features/settings/data/player_settings_provider.dart";

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Future<void> _emailSupport(BuildContext context) async {
    final opened = await launchUrl(Uri.parse('mailto:$pebbleSupportEmail'));
    if (!opened && context.mounted) {
      ZenNotifications.showInfo(
        context,
        message: 'Email us at $pebbleSupportEmail',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final playerSettings = ref.watch(playerSettingsControllerProvider);
    final foundation = context.darkFoundation;
    return Scaffold(
      backgroundColor: foundation.bgBase,
      body: SafeArea(
        child: AdaptiveContentWidth(
          child: Column(
            children: [
              const PebbleBackChrome(respectSafeArea: false),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(22, 10, 22, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Settings',
                          style: PebbleFonts.serif(
                            fontSize: 34,
                            height: 1.12,
                            color: foundation.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _SettingsRow(
                        icon: LucideIcons.bell,
                        title: 'Reminders',
                        subtitle: 'Manage all your routine reminders',
                        onTap: () {
                          context.push('/reminders');
                        },
                      ),
                      if (supportsHomeScreenWidget) ...[
                        const _Hairline(),
                        _SettingsRow(
                          icon: LucideIcons.layoutGrid,
                          title: 'Home screen widget',
                          subtitle: 'Start a routine from your home screen',
                          onTap: () => showHomeWidgetSetupSheet(context),
                        ),
                      ],
                      const _Hairline(),
                      _SettingsRow.toggle(
                        icon: LucideIcons.focus,
                        title: 'Routine focus guide',
                        subtitle:
                            'Show a visual cue while you move through steps',
                        value: playerSettings.showVisualAnchor,
                        onChanged: (value) {
                          setState(() {
                            playerSettings.showVisualAnchor = value;
                          });
                        },
                      ),
                      const _Hairline(),
                      _SettingsRow.toggle(
                        icon: LucideIcons.vibrate,
                        title: 'Buzz on step complete',
                        subtitle: 'A short vibration when you check off a step',
                        value: playerSettings.stepCompleteHaptic,
                        onChanged: (value) {
                          setState(() {
                            playerSettings.stepCompleteHaptic = value;
                          });
                        },
                      ),
                      const _Hairline(),
                      _SettingsRow.toggle(
                        icon: LucideIcons.volume2,
                        title: 'Sound on step complete',
                        subtitle: 'A soft chime when you check off a step',
                        value: playerSettings.stepCompleteSound,
                        onChanged: (value) {
                          setState(() {
                            playerSettings.stepCompleteSound = value;
                          });
                        },
                      ),
                      const _Hairline(),
                      _SettingsRow(
                        icon: LucideIcons.palette,
                        title: 'Theme & colours',
                        subtitle: 'Choose a colour theme',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const AppearanceScreen(),
                            ),
                          );
                        },
                      ),

                      const _SectionHeading('Account'),
                      _SettingsRow(
                        icon: LucideIcons.userRound,
                        title: 'Your account',
                        subtitle: 'Plan, sign-in and restore purchase',
                        onTap: () => context.push('/account-hub'),
                      ),
                      const _Hairline(),
                      _SettingsRow(
                        icon: LucideIcons.cloud,
                        title: 'Backup',
                        subtitle: 'Cloud backup with Personal Premium',
                        onTap: () => context.push('/cloud-backup'),
                      ),

                      const _SectionHeading('About'),
                      _SettingsRow(
                        icon: LucideIcons.info,
                        title: 'About Pebble',
                        subtitle: _aboutSubtitle(
                          ref.watch(appVersionProvider).valueOrNull,
                        ),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const LegalAboutScreen(),
                            ),
                          );
                        },
                      ),
                      const _Hairline(),
                      _SettingsRow(
                        icon: LucideIcons.rotateCcw,
                        title: 'Replay the intro',
                        subtitle: 'See the welcome and the tips again',
                        onTap: () async {
                          await ref
                              .read(sharedPreferencesProvider)
                              .setBool('has_completed_onboarding', false);
                          if (context.mounted) {
                            context.go('/onboarding?replay=1');
                          }
                        },
                      ),
                      const _Hairline(),
                      Builder(
                        builder: (tileContext) => _SettingsRow(
                          icon: LucideIcons.share,
                          title: 'Tell a friend about Pebble',
                          subtitle: 'Send them a link to the app',
                          onTap: () => ref
                              .read(pebbleShareProvider)
                              .shareText(
                                tileContext,
                                ShareMessages.appInvite,
                                subject: ShareMessages.appInviteSubject,
                              ),
                        ),
                      ),
                      const _Hairline(),
                      _SettingsRow(
                        icon: LucideIcons.mail,
                        title: 'Contact support',
                        subtitle: pebbleSupportEmail,
                        onTap: () => _emailSupport(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: PebbleFonts.serif(
            fontSize: 24,
            height: 1.15,
            color: context.darkFoundation.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required VoidCallback this.onTap,
  }) : value = null,
       onChanged = null;

  const _SettingsRow.toggle({
    required this.icon,
    required this.title,
    required this.subtitle,
    required bool this.value,
    required ValueChanged<bool> this.onChanged,
  }) : onTap = null;

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool? value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foundation = context.darkFoundation;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Icon(
            icon,
            size: 21,
            color: context.readableAccentText(theme.colorScheme.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: PebbleFonts.sans(
                    fontSize: 16,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: foundation.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: PebbleFonts.sans(
                    fontSize: 13,
                    height: 1.35,
                    color: context.readableSecondaryText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (value != null)
            Switch.adaptive(
              value: value!,
              onChanged: onChanged,
              activeTrackColor: theme.colorScheme.primary,
              thumbColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? theme.colorScheme.onPrimary
                    : null,
              ),
            )
          else
            Icon(
              LucideIcons.chevronRight,
              size: 19,
              color: context.readableSecondaryText,
            ),
        ],
      ),
    );
    // Keep each switch and its label together for screen readers.
    if (value != null) return MergeSemantics(child: row);
    return InkWell(onTap: onTap, child: row);
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      indent: 35,
      color: context.darkFoundation.borderSubtle,
    );
  }
}

/// "Version 1.0.0 · Privacy, terms, deletion", using the installed build's
/// version. The version is left out until the platform has reported it.
String _aboutSubtitle(String? appVersion) {
  const links = 'Privacy, terms, deletion';
  if (appVersion == null) return links;
  return 'Version ${appVersion.split('+').first} · $links';
}
