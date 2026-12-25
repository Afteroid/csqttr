// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../service/browser.dart';
import '../../service/update.dart';
import '../modals/mobile_settings_dialogs.dart';
import '../widgets/v2_card.dart';
import '../widgets/v2_hero_card.dart';
import '../widgets/v2_icons.dart';
import '../widgets/v2_tokens.dart';
import '../widgets/v2_top_bar.dart';
import '../widgets/v2_top_blur.dart';

class MobileAboutScreen extends StatelessWidget {
  const MobileAboutScreen({
    super.key,
    required this.version,
    required this.onBack,
  });

  final String version;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2ScrollHeaderScaffold(
      topBar: V2TopBar(onBack: onBack, title: S.mobAboutTitle),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          V2Sizes.screenPadding,
          V2Sizes.topBarHeight + 8,
          V2Sizes.screenPadding,
          V2Spacing.xxl,
        ),
        children: [
          V2HeroCard(
            title: S.mobAppName,
            version: version,
            showGithub: true,
            onBadgeClick: () => showMobileVersionSheet(context, version),
            onGithubClick: () =>
                UrlService.openInBrowser(UpdateService.releasesPage),
          ),
          const SizedBox(height: V2Spacing.sm),
          V2Card(
            color: c.bottomSurface,
            borderRadius: V2Radii.card,
            padding: const EdgeInsets.all(V2Spacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.mobWorkedOnProject,
                  style: TextStyle(
                    fontFamily: V2Fonts.display,
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: V2Spacing.md),
                _AuthorCard(
                  name: 'amurcanov',
                  username: 'amurcanov',
                  description: S.mobAuthorAmurcanovDesc,
                  url: 'https://github.com/amurcanov',
                ),
                const SizedBox(height: V2Spacing.sm),
                _AuthorCard(
                  name: 'Sanity Protocol',
                  username: 'SanityProtocol',
                  description: S.mobAuthorCsqttrDevDesc,
                  url: 'https://github.com/SanityProtocol',
                ),
                const SizedBox(height: V2Spacing.sm),
                _AuthorCard(
                  name: 'Fikisq',
                  username: 'Fikisq',
                  description: S.mobAuthorCsqttrDesignDesc,
                  url: 'https://github.com/Fikisq',
                ),
                const SizedBox(height: V2Spacing.sm),
                _AuthorCard(
                  name: 'luminescq',
                  username: 'luminescq',
                  description: S.mobAuthorLuminescqDesc,
                  url: 'https://github.com/luminescq',
                ),
                const SizedBox(height: V2Spacing.sm),
                _AuthorCard(
                  name: 'Endlad7373',
                  username: 'Endlad2',
                  description: S.mobAuthorCsqttrDevDesc,
                  url: 'https://github.com/Endlad2/',
                ),
                const SizedBox(height: V2Spacing.sm),
                _AuthorCard(
                  name: 'w3struk',
                  username: 'w3struk',
                  description: S.mobAuthorCsqttrDevDesc,
                  url: 'https://github.com/w3struk',
                ),
                const SizedBox(height: V2Spacing.sm),
                _AuthorCard(
                  name: 'Afteroid (S)',
                  username: 'Afteroid',
                  description: S.mobAuthorAfteroidDesc,
                  url: 'https://github.com/Afteroid',
                ),
                const SizedBox(height: V2Spacing.sm),
                _AuthorCard(
                  name: 'ttrroyy',
                  username: 'ttrroyy',
                  description: S.mobAuthorCsqttrDevDesc,
                  url: 'https://github.com/ttrroyy',
                ),
              ],
            ),
          ),
          const SizedBox(height: V2Spacing.xl),
          Text(
            S.mobDesignBy,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: V2Fonts.accent,
              color: c.textMuted,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _AuthorCard extends StatelessWidget {
  const _AuthorCard({
    required this.name,
    required this.username,
    required this.description,
    required this.url,
  });

  final String name;
  final String? username;
  final String description;
  final String url;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2Card(
      onTap: () => UrlService.openInBrowser(url),
      color: c.surfaceElevated,
      borderRadius: V2Radii.row,
      padding: const EdgeInsets.all(V2Spacing.md),
      child: Row(
        children: [
          _AuthorAvatar(username: username, fallback: name.substring(0, 1)),
          const SizedBox(width: V2Spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontFamily: V2Fonts.display,
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(color: c.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: V2Spacing.sm),
          V2SvgIcon(
            svg: V2Icons.github,
            size: V2Sizes.iconLarge,
            color: c.textPrimary,
          ),
        ],
      ),
    );
  }
}

class _AuthorAvatar extends StatelessWidget {
  const _AuthorAvatar({required this.username, required this.fallback});

  final String? username;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    final letter = fallback.toUpperCase();
    return Container(
      width: V2Sizes.avatar,
      height: V2Sizes.avatar,
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: username != null
          ? Image.network(
              'https://github.com/$username.png?size=128',
              width: V2Sizes.avatar,
              height: V2Sizes.avatar,
              cacheWidth: 128,
              cacheHeight: 128,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Text(
                letter,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          : Text(
              letter,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}
