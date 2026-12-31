// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'package:flutter/material.dart';

import '../../l10n/app_locale.dart';
import '../../service/update.dart';
import '../widgets/v2_buttons.dart';
import '../widgets/v2_tokens.dart';
import 'v2_dialog_container.dart';

class UpdateModal extends StatelessWidget {
  const UpdateModal({super.key, required this.update});

  final UpdateAvailable update;

  static Future<bool> show(BuildContext context, UpdateAvailable update) async {
    final result = await showV2Dialog<bool>(
      context: context,
      builder: (_) => UpdateModal(update: update),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = V2ThemeScope.of(context);
    return V2DialogContainer(
      title: S.updateAvailable,
      subtitle: 'v${update.version}',
      actions: Row(
        children: [
          Expanded(
            child: V2PillButton(
              text: S.skipVersion,
              style: V2PillStyle.outline,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: V2PillButton(
              text: S.downloadReleases,
              style: V2PillStyle.primary,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.field,
              borderRadius: BorderRadius.circular(V2Radii.row),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      S.installed,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      update.currentVersion,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      S.available,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      update.version,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (update.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              S.changelog,
              style: TextStyle(
                color: c.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.field,
                borderRadius: BorderRadius.circular(V2Radii.row),
              ),
              child: Text(
                update.notes,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
