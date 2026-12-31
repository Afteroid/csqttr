// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Архив сохранённых VK-аккаунтов (для переключения между несколькими токенами).
class SavedVkAccounts {
  SavedVkAccounts._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _idsKey = 'saved_vk_account_ids_v1';
  static String _tokenKey(String id) => 'saved_vk_account_${id}_token_v1';

  static bool isValidAccountId(String id) =>
      id.isNotEmpty &&
      id.length <= 20 &&
      id.codeUnits.every((c) => c >= 48 && c <= 57);

  static Future<List<String>> listIds() async {
    try {
      final raw = await _storage.read(key: _idsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result =
          decoded
              .map((e) => e.toString())
              .where(isValidAccountId)
              .toSet()
              .toList()
            ..sort();
      return result;
    } catch (_) {
      return const [];
    }
  }

  static Future<String?> readToken(String id) async {
    if (!isValidAccountId(id)) return null;
    try {
      final token = await _storage.read(key: _tokenKey(id));
      return token != null && token.isNotEmpty ? token : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> remember(String id, String token) async {
    if (!isValidAccountId(id) || token.trim().isEmpty) return;
    await _storage.write(key: _tokenKey(id), value: token.trim());
    final existing = (await listIds()).toSet()..add(id);
    await _storage.write(
      key: _idsKey,
      value: jsonEncode(existing.toList()..sort()),
    );
  }

  static Future<void> forget(String id) async {
    if (!isValidAccountId(id)) return;
    await _storage.delete(key: _tokenKey(id));
    final existing = (await listIds()).toSet()..remove(id);
    await _storage.write(
      key: _idsKey,
      value: jsonEncode(existing.toList()..sort()),
    );
  }
}
