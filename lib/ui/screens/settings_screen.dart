import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_constants.dart';
import '../../config/flavor.dart';
import '../../data/models/social_link.dart';
import '../../data/services/ad_service.dart';
import '../../data/services/review_service.dart';
import '../../data/services/social_links_service.dart';
import '../../data/services/sound_service.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gallery_provider.dart';
import '../responsive.dart';
import '../theme/app_style.dart';
import '../widgets/transitions.dart';
import '../widgets/email_auth_sheet.dart';
import 'more_apps_screen.dart';
import 'onboarding_screen.dart';
import 'paywall_screen.dart';

/// Full-screen Settings screen.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final flavor = FlavorConfig.current;

    final settingsTitle = l10n?.settings ?? 'Settings';
    final hapticTitle = l10n?.hapticFeedback ?? 'Vibration & Haptics';
    final soundTitle = l10n?.soundEffects ?? 'Sound Effects';
    final langTitle = l10n?.language ?? 'Language';
    final rateUsTitle = 'Write Review';
    final privacyTitle = l10n?.privacyPolicy ?? 'Privacy Policy';
    final termsTitle = l10n?.termsOfService ?? 'Terms of Service';

    AuthProvider? auth;
    try {
      auth = Provider.of<AuthProvider>(context, listen: true);
    } catch (_) {
      auth = null;
    }

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF0F0F1A)
          : const Color(0xFFF7F8FD),
      appBar: AppBar(
        title: Text(
          settingsTitle,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        elevation: 0,
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: isDark ? Colors.white : Colors.black87,
            size: 20,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Consumer<AppSettingsProvider>(
        builder: (context, settings, _) {
          final hPad = Responsive.centeredListHorizontalPadding(
            context,
            maxWidth: 680,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 40),
            children: [
              // Section 0: Cloud Save & Account
              _buildAccountCard(context, isDark, flavor, auth),
              const SizedBox(height: 16),

              // Membership & VIP Status Card (Active VIP/Pro members only; Upgrade to VIP card moved to Profile Screen)
              if (settings.isProUser) ...[
                _buildMembershipCard(context, isDark, settings, flavor),
                const SizedBox(height: 20),
              ],

              // Section 1: Appearance & Display
              _buildSectionHeader(
                'DISPLAY & APPEARANCE',
                isDark,
                flavor.primary,
              ),
              _buildCard(
                isDark: isDark,
                children: [
                  SwitchListTile(
                    secondary: _buildIconCircle(
                      Icons.dark_mode_outlined,
                      const Color(0xFF706FD3),
                      isDark,
                    ),
                    title: const Text(
                      'Dark Mode',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Sleek dark theme for relaxing play',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: settings.isDarkMode,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      settings.toggleDarkMode();
                    },
                  ),
                  _buildDivider(isDark),
                  SwitchListTile(
                    secondary: _buildIconCircle(
                      Icons.visibility_outlined,
                      const Color(0xFF33D9B2),
                      isDark,
                    ),
                    title: const Text(
                      'Colorblind Patterns',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Draw distinct dot patterns on cells by color',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: settings.colorblindMode,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      settings.toggleColorblindMode();
                    },
                  ),
                  _buildDivider(isDark),
                  SwitchListTile(
                    secondary: _buildIconCircle(
                      Icons.auto_awesome_outlined,
                      const Color(0xFFFF9F1A),
                      isDark,
                    ),
                    title: const Text(
                      'Fill Particle Effects',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Play bursts and sparkles when cells are filled',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: settings.fillEffectsEnabled,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      settings.toggleFillEffects();
                    },
                  ),
                  if (settings.fillEffectsEnabled) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: Row(
                        children: [
                          const Text(
                            'Style:',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: SegmentedButton<String>(
                              showSelectedIcon: false,
                              style: SegmentedButton.styleFrom(
                                selectedBackgroundColor: flavor.primary,
                                selectedForegroundColor: Colors.white,
                                backgroundColor: isDark
                                    ? Colors.white.withAlpha(10)
                                    : Colors.black.withAlpha(8),
                                foregroundColor: isDark
                                    ? Colors.white70
                                    : Colors.black87,
                                side: BorderSide(
                                  color: isDark
                                      ? Colors.white12
                                      : Colors.black12,
                                ),
                              ),
                              segments: const [
                                ButtonSegment(
                                  value: 'sparkles',
                                  icon: Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 18,
                                  ),
                                  tooltip: 'Sparkles',
                                ),
                                ButtonSegment(
                                  value: 'stars',
                                  icon: Icon(Icons.star_rounded, size: 18),
                                  tooltip: 'Stars',
                                ),
                                ButtonSegment(
                                  value: 'neon',
                                  icon: Icon(
                                    Icons.blur_circular_rounded,
                                    size: 18,
                                  ),
                                  tooltip: 'Neon',
                                ),
                                ButtonSegment(
                                  value: 'hearts',
                                  icon: Icon(Icons.favorite_rounded, size: 18),
                                  tooltip: 'Hearts',
                                ),
                              ],
                              selected: {settings.particleStyle},
                              onSelectionChanged: (selection) {
                                if (selection.isNotEmpty) {
                                  HapticFeedback.selectionClick();
                                  settings.setParticleStyle(selection.first);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),

              // Section 2: Gameplay & Controls
              _buildSectionHeader(
                'CONTROLS & FEEDBACK',
                isDark,
                flavor.primary,
              ),
              _buildCard(
                isDark: isDark,
                children: [
                  SwitchListTile(
                    secondary: _buildIconCircle(
                      Icons.center_focus_strong_outlined,
                      const Color(0xFF00F0FF),
                      isDark,
                    ),
                    title: const Text(
                      'Auto-Navigate to Next Cell',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Move camera smoothly when next number is off-screen',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: settings.autoMoveEnabled,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      settings.toggleAutoMove();
                    },
                  ),
                  _buildDivider(isDark),
                  SwitchListTile(
                    secondary: _buildIconCircle(
                      Icons.search_rounded,
                      const Color(0xFF00E676),
                      isDark,
                    ),
                    title: const Text(
                      'Magnifying Glass',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Show zoomed bubble over finger while painting',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: settings.magnifierEnabled,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      settings.toggleMagnifier();
                    },
                  ),
                  _buildDivider(isDark),
                  SwitchListTile(
                    secondary: _buildIconCircle(
                      Icons.vibration,
                      const Color(0xFFFF5252),
                      isDark,
                    ),
                    title: Text(
                      hapticTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Tactile response on taps and completions',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: settings.hapticsEnabled,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      settings.toggleHaptics();
                    },
                  ),
                  if (settings.hapticsEnabled) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: Row(
                        children: [
                          const Text(
                            'Intensity:',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: SegmentedButton<String>(
                              showSelectedIcon: false,
                              style: SegmentedButton.styleFrom(
                                selectedBackgroundColor: flavor.primary,
                                selectedForegroundColor: Colors.white,
                                backgroundColor: isDark
                                    ? Colors.white.withAlpha(10)
                                    : Colors.black.withAlpha(8),
                                foregroundColor: isDark
                                    ? Colors.white70
                                    : Colors.black87,
                                side: BorderSide(
                                  color: isDark
                                      ? Colors.white12
                                      : Colors.black12,
                                ),
                              ),
                              segments: const [
                                ButtonSegment(
                                  value: 'soft',
                                  label: Text(
                                    'Soft',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                ButtonSegment(
                                  value: 'medium',
                                  label: Text(
                                    'Medium',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                ButtonSegment(
                                  value: 'heavy',
                                  label: Text(
                                    'Heavy',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                              selected: {settings.hapticIntensity},
                              onSelectionChanged: (selection) {
                                if (selection.isNotEmpty) {
                                  settings.setHapticIntensity(selection.first);
                                  HapticFeedback.mediumImpact();
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),

              // Section 3: Audio & Soundscapes
              _buildSectionHeader('AUDIO', isDark, flavor.primary),
              _buildCard(
                isDark: isDark,
                children: [
                  SwitchListTile(
                    secondary: _buildIconCircle(
                      Icons.volume_up_outlined,
                      const Color(0xFF2ED573),
                      isDark,
                    ),
                    title: Text(
                      soundTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Delightful pop sounds while coloring',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: settings.soundsEnabled,
                    onChanged: (_) {
                      HapticFeedback.lightImpact();
                      settings.toggleSounds();
                    },
                  ),
                  _buildDivider(isDark),
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.multitrack_audio_rounded,
                      const Color(0xFFBD93F9),
                      isDark,
                    ),
                    title: const Text(
                      'Ambient Soundscape',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _getAmbientName(settings.ambientTrack),
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _showAmbientPicker(context, settings),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Section 4: Help, Language & Preferences
              _buildSectionHeader('GUIDE & LANGUAGE', isDark, flavor.primary),
              _buildCard(
                isDark: isDark,
                children: [
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.school_outlined,
                      const Color(0xFFFF793F),
                      isDark,
                    ),
                    title: const Text(
                      'How to Play (Guide)',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Interactive tutorial on tools, zoom & bombs',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).push(
                        fadeThroughRoute(
                          const OnboardingScreen(isReplay: true),
                          name: 'onboarding_guide',
                        ),
                      );
                    },
                  ),
                  _buildDivider(isDark),
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.language_outlined,
                      const Color(0xFF34ACE0),
                      isDark,
                    ),
                    title: Text(
                      langTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _getLanguageName(settings.appLocale, l10n),
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _showLanguagePicker(context, settings, l10n),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Section 4.5: Eye-Catching More Games & Apps Hero Card
              _buildEyeCatchingDiscoverAppsCard(context, isDark, flavor),
              const SizedBox(height: 20),

              // Section 4.8: Dynamic Community & Social Links (Managed via Admin App)
              _buildSocialLinksSection(context, isDark, flavor),

              // Section 5: Legal & Version
              _buildSectionHeader('ABOUT', isDark, flavor.primary),
              _buildCard(
                isDark: isDark,
                children: [
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.share_rounded,
                      const Color(0xFF2ED573),
                      isDark,
                    ),
                    title: const Text(
                      'Share with Friends',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Invite friends to relax and color together',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      final appName = FlavorConfig.current.appName;
                      final shareUrl = FlavorConfig.current.appShareUrl;
                      await Share.share(
                        'Hey! Check out $appName - Color by Number! 🎨✨ Relax and color beautiful artworks:\n$shareUrl',
                        subject: 'Play $appName with me!',
                      );
                    },
                  ),
                  _buildDivider(isDark),
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.star_rounded,
                      const Color(0xFFFFB300),
                      isDark,
                    ),
                    title: Text(
                      rateUsTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Rate your experience on Google Play',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      try {
                        await ReviewService().openStoreListing();
                      } catch (_) {
                        try {
                          final info = await PackageInfo.fromPlatform();
                          final uri = Uri.parse(
                            'market://details?id=${info.packageName}',
                          );
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          } else {
                            final webUri = Uri.parse(
                              'https://play.google.com/store/apps/details?id=${info.packageName}',
                            );
                            await launchUrl(
                              webUri,
                              mode: LaunchMode.externalApplication,
                            );
                          }
                        } catch (_) {}
                      }
                    },
                  ),
                  _buildDivider(isDark),
                  FutureBuilder<bool>(
                    future: AdService().isPrivacyOptionsRequired(),
                    builder: (context, snapshot) {
                      if (snapshot.data != true) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: _buildIconCircle(
                              Icons.security_outlined,
                              const Color(0xFF6C5CE7),
                              isDark,
                            ),
                            title: const Text(
                              'Ad Privacy Choices',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: const Text(
                              'Manage your advertising consent choices',
                              style: TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () async {
                              HapticFeedback.lightImpact();
                              await AdService().showPrivacyOptionsForm();
                            },
                          ),
                          _buildDivider(isDark),
                        ],
                      );
                    },
                  ),
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.privacy_tip_outlined,
                      Colors.grey,
                      isDark,
                    ),
                    title: Text(
                      privacyTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => _openUrl(AppConstants.privacyPolicyUrl),
                  ),
                  _buildDivider(isDark),
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.description_outlined,
                      Colors.grey,
                      isDark,
                    ),
                    title: Text(
                      termsTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => _openUrl(AppConstants.termsUrl),
                  ),
                  _buildDivider(isDark),
                  ListTile(
                    leading: _buildIconCircle(
                      Icons.subscriptions_outlined,
                      const Color(0xFF10B981),
                      isDark,
                    ),
                    title: const Text(
                      'Manage Subscriptions',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Cancel or manage plan in Google Play',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: _openManageSubscriptions,
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Section 5: Account Actions (Logout & Delete Account)
              if (auth != null && auth.isAuthenticated) ...[
                _buildSectionHeader('ACCOUNT', isDark, Colors.redAccent),
                _buildCard(
                  isDark: isDark,
                  children: [
                    ListTile(
                      leading: _buildIconCircle(
                        Icons.logout_rounded,
                        isDark ? Colors.white70 : const Color(0xFF4A4E69),
                        isDark,
                      ),
                      title: const Text(
                        'Log Out',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Sign out of ${auth.email ?? auth.displayName ?? 'your account'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                      ),
                      onTap: () =>
                          _showLogoutConfirmDialog(context, auth!, isDark),
                    ),
                    _buildDivider(isDark),
                    ListTile(
                      leading: _buildIconCircle(
                        Icons.delete_forever_rounded,
                        Colors.redAccent,
                        isDark,
                      ),
                      title: const Text(
                        'Delete Account',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.redAccent,
                        ),
                      ),
                      subtitle: const Text(
                        'Permanently delete account and cloud backup',
                        style: TextStyle(fontSize: 12, color: Colors.redAccent),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: Colors.redAccent,
                      ),
                      onTap: () => _showDeleteAccountDialog(context, auth!),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
              ],

              // App Version Badge
              FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (context, snapshot) {
                  final info = snapshot.data;
                  return Text(
                    info == null
                        ? flavor.appName
                        : '${flavor.appName} v${info.version} (${info.buildNumber})',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSectionHeader(String title, bool isDark, Color brandColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
          color: isDark ? Colors.white54 : brandColor.withAlpha(200),
        ),
      ),
    );
  }

  Widget _buildCard({required bool isDark, required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 30 : 10),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: isDark ? const Color(0xFF18172B) : Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isDark
                ? Colors.white.withAlpha(16)
                : Colors.black.withAlpha(10),
          ),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }

  Widget _buildDivider(bool isDark) {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 58,
      endIndent: 16,
      color: isDark ? Colors.white10 : Colors.black.withAlpha(10),
    );
  }

  Widget _buildIconCircle(IconData icon, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withAlpha(isDark ? 35 : 25),
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }

  Widget _buildSocialLeadingIcon(SocialLink link, bool isDark) {
    if (link.isInstagram) {
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [Color(0xFF833AB4), Color(0xFFFD1D1D), Color(0xFFFCB045)],
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
          ),
        ),
        child: const Icon(
          Icons.camera_alt_rounded,
          color: Colors.white,
          size: 20,
        ),
      );
    }
    return _buildIconCircle(link.resolvedIcon, link.resolvedColor, isDark);
  }

  Widget _buildEyeCatchingDiscoverAppsCard(
    BuildContext context,
    bool isDark,
    FlavorConfig flavor,
  ) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [
                  const Color(0xFF1E1035),
                  const Color(0xFF2C1654),
                  const Color(0xFF16082F),
                ]
              : [
                  const Color(0xFF6C5CE7),
                  const Color(0xFF5A49E0),
                  const Color(0xFF4834D4),
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? const Color(0xFF9D4EDD).withAlpha(100)
              : Colors.white.withAlpha(80),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6C5CE7).withAlpha(isDark ? 90 : 60),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () {
            HapticFeedback.mediumImpact();
            Navigator.push(context, fadeThroughRoute(const MoreAppsScreen()));
          },
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Tag Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(35),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white24, width: 0.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Icon(
                            Icons.auto_awesome_rounded,
                            color: Color(0xFFFFD700),
                            size: 14,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'CROSS-GAME REWARDS',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF3366), Color(0xFFFF6B6B)],
                        ),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFF3366).withAlpha(80),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Text(
                        'NEW TITLES 🔥',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Main Content & Avatar Stack
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            'Discover Other Apps & Games',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.3,
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            'Explore anime manga, divine devotional, sparkling diamond painting & cozy stitch worlds.',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Overlapping Avatar Stack
                    SizedBox(
                      width: 86,
                      height: 50,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: 0,
                            top: 4,
                            child: _buildMiniAppIcon(
                              'assets/icons/cross_stitch.png',
                              42,
                            ),
                          ),
                          Positioned(
                            left: 22,
                            top: 2,
                            child: _buildMiniAppIcon(
                              'assets/icons/devotional.png',
                              44,
                            ),
                          ),
                          Positioned(
                            left: 44,
                            top: 0,
                            child: _buildMiniAppIcon(
                              'assets/icons/anime.png',
                              46,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Action Bar
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(25),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withAlpha(40)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.grid_view_rounded,
                        color: Colors.white,
                        size: 17,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Browse All Coloring & Puzzle Games',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.arrow_forward_rounded,
                          size: 13,
                          color: Color(0xFF6C5CE7),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMiniAppIcon(String assetPath, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(80),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            color: const Color(0xFF9D4EDD),
            child: const Icon(
              Icons.apps_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSocialLinksSection(
    BuildContext context,
    bool isDark,
    FlavorConfig flavor,
  ) {
    return AnimatedBuilder(
      animation: SocialLinksService(),
      builder: (context, _) {
        final service = SocialLinksService();
        final links = service.activeLinks;
        if (!service.isEnabled || links.isEmpty) {
          return const SizedBox.shrink();
        }

        final title = service.sectionTitle.isNotEmpty
            ? service.sectionTitle
            : 'COMMUNITY & SOCIAL';

        final children = <Widget>[];
        for (int i = 0; i < links.length; i++) {
          final link = links[i];
          if (i > 0) {
            children.add(_buildDivider(isDark));
          }
          children.add(
            ListTile(
              leading: _buildSocialLeadingIcon(link, isDark),
              title: Text(
                link.title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: link.subtitle != null && link.subtitle!.isNotEmpty
                  ? Text(link.subtitle!, style: const TextStyle(fontSize: 12))
                  : null,
              trailing: const Icon(
                Icons.open_in_new_rounded,
                size: 18,
                color: Colors.grey,
              ),
              onTap: () async {
                HapticFeedback.lightImpact();
                final success = await service.openLink(link);
                if (!success && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Could not open ${link.title}'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader(title, isDark, flavor.primary),
            _buildCard(isDark: isDark, children: children),
            const SizedBox(height: 20),
          ],
        );
      },
    );
  }

  void _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _openManageSubscriptions() async {
    final pkg = FlavorConfig.current.packageName;
    final uri = Uri.parse(
      'https://play.google.com/store/account/subscriptions?package=$pkg',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await launchUrl(
        Uri.parse('https://play.google.com/store/account/subscriptions'),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  String _getAmbientName(String track) {
    switch (track) {
      case 'rain':
        return 'Soft Rain 🌧️';
      case 'ocean':
        return 'Gentle Waves 🌊';
      case 'zen':
        return 'Zen Chimes 🧘';
      case 'none':
      default:
        return 'Off';
    }
  }

  void _showAmbientPicker(BuildContext context, AppSettingsProvider settings) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        final options = [
          {'key': 'none', 'label': 'Off'},
          {'key': 'rain', 'label': 'Soft Rain 🌧️'},
          {'key': 'ocean', 'label': 'Gentle Waves 🌊'},
          {'key': 'zen', 'label': 'Zen Chimes 🧘'},
        ];

        return AlertDialog(
          title: const Text('Ambient Soundscape'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: options.map((opt) {
              final key = opt['key'] as String;
              final label = opt['label'] as String;
              final isSelected = settings.ambientTrack == key;
              return ListTile(
                title: Text(label),
                leading: Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: isSelected ? AppStyle.primary : Colors.grey,
                ),
                onTap: () {
                  settings.setAmbientTrack(key);
                  context.read<SoundService>().playAmbient(key);
                  Navigator.pop(dialogContext);
                },
              );
            }).toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  String _getLanguageName(Locale? locale, AppLocalizations? l10n) {
    if (locale == null) return l10n?.systemDefault ?? 'System Default';
    switch (locale.languageCode) {
      case 'en':
        return 'English';
      case 'hi':
        return 'हिन्दी (Hindi)';
      case 'ja':
        return '日本語 (Japanese)';
      case 'es':
        return 'Español (Spanish)';
      case 'pt':
        return 'Português (Portuguese)';
      default:
        return locale.languageCode;
    }
  }

  void _showLanguagePicker(
    BuildContext context,
    AppSettingsProvider settings,
    AppLocalizations? l10n,
  ) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        final options = [
          {'locale': null, 'label': l10n?.systemDefault ?? 'System Default'},
          {'locale': const Locale('en'), 'label': 'English'},
          {'locale': const Locale('hi'), 'label': 'हिन्दी (Hindi)'},
          {'locale': const Locale('ja'), 'label': '日本語 (Japanese)'},
          {'locale': const Locale('es'), 'label': 'Español (Spanish)'},
          {'locale': const Locale('pt'), 'label': 'Português (Portuguese)'},
        ];

        return AlertDialog(
          title: Text(l10n?.language ?? 'Language'),
          content: RadioGroup<Locale?>(
            groupValue: settings.appLocale,
            onChanged: (selected) {
              settings.setAppLocale(selected);
              Navigator.pop(dialogContext);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: options.map((opt) {
                final loc = opt['locale'] as Locale?;
                final label = opt['label'] as String;
                final isSelected = settings.appLocale == loc;
                return RadioListTile<Locale?>(
                  title: Text(label),
                  value: loc,
                  selected: isSelected,
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n?.cancel ?? 'Cancel'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMembershipCard(
    BuildContext context,
    bool isDark,
    AppSettingsProvider settings,
    FlavorConfig flavor,
  ) {
    if (settings.isLifetimePro) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? [const Color(0xFF2A2311), const Color(0xFF1E1E2D)]
                : [const Color(0xFFFFF9E6), Colors.white],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFFFFD700).withAlpha(120),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFFD700).withAlpha(20),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFFFD700), Color(0xFFFF9D2E)],
                ),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.workspace_premium_rounded,
                color: Colors.black87,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Lifetime VIP Pass',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF1E1E2D),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFD700),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'ACTIVE 👑',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Permanent access • All artworks & tools unlocked • Ad-free',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else if (settings.isPlusActive) {
      final days = settings.plusDaysRemaining;
      final expiryDate = settings.plusExpiryDate;
      final dateStr = expiryDate != null
          ? DateFormat.yMMMd().format(expiryDate)
          : '';

      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? [const Color(0xFF24143D), const Color(0xFF1E1E2D)]
                : [const Color(0xFFF3EBFF), Colors.white],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFF9D4EDD).withAlpha(120),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF9D4EDD).withAlpha(25),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF9D4EDD), Color(0xFF7B2CBF)],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.stars_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Plus VIP Subscription',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF1E1E2D),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF9D4EDD),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'ACTIVE ✨',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        dateStr.isNotEmpty
                            ? 'Renews or expires on $dateStr ($days days left)'
                            : '$days days remaining',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 36,
              child: OutlinedButton.icon(
                onPressed: _openManageSubscriptions,
                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                label: const Text(
                  'Manage in Google Play',
                  style: TextStyle(fontSize: 12.5),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark
                      ? const Color(0xFFC77DFF)
                      : const Color(0xFF7B2CBF),
                  side: BorderSide(
                    color: const Color(0xFF9D4EDD).withAlpha(100),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    } else if (settings.isRemoveAds) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? [const Color(0xFF122E26), const Color(0xFF1E1E2D)]
                : [const Color(0xFFE8F8F3), Colors.white],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFF10B981).withAlpha(100),
            width: 1.5,
          ),
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: const BoxDecoration(
                color: Color(0xFF10B981),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.shield_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Ad-Free Tier',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF1E1E2D),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'ACTIVE 🛡️',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Banner and interstitial ads permanently removed',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.push(
                  context,
                  fadeThroughRoute(
                    const PaywallScreen(source: 'settings_ad_free_tier'),
                  ),
                );
              },
              child: const Text('Upgrade'),
            ),
          ],
        ),
      );
    } else {
      // Free User - 'Upgrade to VIP Pass' card is placed in Profile Screen per configuration
      return const SizedBox.shrink();
    }
  }

  Widget _buildAccountCard(
    BuildContext context,
    bool isDark,
    FlavorConfig flavor, [
    AuthProvider? authParam,
  ]) {
    AuthProvider? auth = authParam;
    if (auth == null) {
      try {
        auth = Provider.of<AuthProvider>(context, listen: true);
      } catch (_) {
        auth = null;
      }
    }
    if (auth == null) {
      return const SizedBox.shrink();
    }
    final authProvider = auth;

    final cardBg = isDark ? const Color(0xFF1E1E2E) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withAlpha(20)
        : Colors.black.withAlpha(15);
    final textColor = isDark ? Colors.white : const Color(0xFF22223B);
    final subtextColor = isDark ? Colors.white70 : Colors.black54;

    if (authProvider.isAuthenticated) {
      final user = authProvider.user;
      final rawName = user?.displayName?.trim();
      final emailPrefix = (user?.email?.split('@').first ?? '').trim();
      final displayName = (rawName != null && rawName.isNotEmpty)
          ? rawName
          : (emailPrefix.isNotEmpty ? emailPrefix : 'Player');
      final email = user?.email ?? '';

      return Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(isDark ? 30 : 10),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: flavor.primary.withAlpha(40),
                  backgroundImage:
                      (authProvider.photoUrl != null &&
                          authProvider.photoUrl!.isNotEmpty)
                      ? NetworkImage(authProvider.photoUrl!)
                      : null,
                  child:
                      (authProvider.photoUrl == null ||
                          authProvider.photoUrl!.isEmpty)
                      ? Text(
                          displayName.isNotEmpty
                              ? displayName.substring(0, 1).toUpperCase()
                              : 'P',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: flavor.primary,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              displayName,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.green.withAlpha(35),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.cloud_done_rounded,
                                  color: Colors.green,
                                  size: 12,
                                ),
                                SizedBox(width: 3),
                                Text(
                                  'Synced',
                                  style: TextStyle(
                                    color: Colors.green,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (email.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          email,
                          style: TextStyle(fontSize: 12, color: subtextColor),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Divider(height: 1, color: borderColor),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: authProvider.isSyncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.sync_rounded, size: 16, color: flavor.primary),
                label: Text(
                  authProvider.isSyncing ? 'Syncing...' : 'Sync Now',
                  style: TextStyle(
                    fontSize: 13,
                    color: flavor.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: authProvider.isSyncing
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final settings = context.read<AppSettingsProvider>();
                        final gallery = context.read<GalleryProvider>();
                        final res = await authProvider.syncCloudData(
                          settings: settings,
                          gallery: gallery,
                        );
                        if (res != null && res.success) {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Cloud sync completed! ✨'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        }
                      },
              ),
            ),
          ],
        ),
      );
    }

    // Guest / Not signed in
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF1E1E2E), const Color(0xFF26243A)]
              : [Colors.white, const Color(0xFFF3F2FD)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 30 : 10),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: flavor.primary.withAlpha(isDark ? 40 : 25),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.cloud_sync_rounded,
                  color: flavor.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cloud Save & Backup',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Playing as Guest',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.amberAccent
                            : Colors.orange.shade800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Back up your earned diamonds, artwork unlocks, and stats across devices safely.',
            style: TextStyle(fontSize: 12.5, color: subtextColor, height: 1.3),
          ),
          if (authProvider.errorMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              authProvider.errorMessage!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          const SizedBox(height: 14),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? Colors.white : const Color(0xFF1F1F1F),
              foregroundColor: isDark ? Colors.black87 : Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: authProvider.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    Icons.g_mobiledata_rounded,
                    size: 26,
                    color: Colors.blueAccent,
                  ),
            label: Text(
              authProvider.isLoading ? 'Connecting...' : 'Sign In with Google',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            onPressed: authProvider.isLoading
                ? null
                : () {
                    final settings = context.read<AppSettingsProvider>();
                    final gallery = context.read<GalleryProvider>();
                    authProvider.signInWithGoogle(
                      settings: settings,
                      gallery: gallery,
                    );
                  },
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: () => EmailAuthSheet.show(context),
              child: Text(
                'Or use Email & Password',
                style: TextStyle(
                  fontSize: 12,
                  color: flavor.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showDeleteAccountDialog(BuildContext context, AuthProvider auth) {
    HapticFeedback.heavyImpact();
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        icon: Container(
          width: 52,
          height: 52,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.redAccent.withAlpha(30),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.warning_amber_rounded,
            color: Colors.redAccent,
            size: 28,
          ),
        ),
        title: const Text(
          'Delete Account & Cloud Data?',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to delete your account? This action is permanent.',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 10),
            Text(
              '• All your cloud backups, completed artworks, favorites, and synced purchases will be deleted from the server.\n'
              '• You will continue as a guest on this device, but your cloud account cannot be recovered.',
              style: TextStyle(fontSize: 12.5, height: 1.4, color: Colors.grey),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(dialogCtx);
                    final messenger = ScaffoldMessenger.of(context);
                    final success = await auth.deleteAccount();
                    if (context.mounted) {
                      if (success) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Your account and cloud data have been deleted.',
                            ),
                            duration: Duration(seconds: 3),
                          ),
                        );
                      } else {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              auth.errorMessage ??
                                  'Failed to delete account. Please try signing in again first.',
                            ),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                      }
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text(
                    'Delete',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showLogoutConfirmDialog(
    BuildContext context,
    AuthProvider auth,
    bool isDark,
  ) {
    HapticFeedback.mediumImpact();
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        icon: Container(
          width: 50,
          height: 50,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.orangeAccent.withAlpha(30),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.logout_rounded,
            color: Colors.orangeAccent,
            size: 26,
          ),
        ),
        title: const Text(
          'Log Out?',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        content: const Text(
          'Are you sure you want to log out? Your progress, favorites, and completed artworks will remain safely stored in the cloud.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, height: 1.35),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(dialogCtx);
                    final settings = context.read<AppSettingsProvider>();
                    await auth.signOut(settings: settings);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Logged out successfully.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark
                        ? const Color(0xFF2E2B45)
                        : const Color(0xFF1E1E2D),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text(
                    'Log Out',
                    style: TextStyle(fontWeight: FontWeight.bold),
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
