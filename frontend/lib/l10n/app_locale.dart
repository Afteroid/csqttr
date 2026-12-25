// SPDX-FileCopyrightText: 2026 luminescq
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum AppLanguage { russian, english }

/// Текущий язык интерфейса. Значение хранится в файле, а не в Isar,
/// чтобы не менять схему БД ради UI-предпочтения.
class LocaleService extends ChangeNotifier {
  LocaleService._();

  static final LocaleService instance = LocaleService._();

  static AppLanguage _language = AppLanguage.russian;
  static String? _androidSupportDir;

  /// Тест-хук: подменяет каталог хранения выбора языка.
  static Directory? Function()? dirOverrideForTest;

  static AppLanguage get language => _language;

  static bool get isEnglish => _language == AppLanguage.english;

  static File get _file {
    final override = dirOverrideForTest?.call();
    if (override != null) {
      return File('${override.path}${Platform.pathSeparator}language');
    }
    if (Platform.isAndroid && _androidSupportDir != null) {
      return File(
        '$_androidSupportDir${Platform.pathSeparator}csqttr'
        '${Platform.pathSeparator}language',
      );
    }
    final base = Platform.isLinux
        ? (Platform.environment['XDG_DATA_HOME'] ??
              '${Platform.environment['HOME']}/.local/share')
        : (Platform.environment['APPDATA'] ?? Directory.systemTemp.path);
    return File(
      '$base${Platform.pathSeparator}csqttr'
      '${Platform.pathSeparator}language',
    );
  }

  static Future<void> init() async {
    if (Platform.isAndroid && _androidSupportDir == null) {
      try {
        _androidSupportDir = (await getApplicationSupportDirectory()).path;
      } catch (_) {}
    }
    try {
      final value = (await _file.readAsString()).trim();
      if (value == 'en') _language = AppLanguage.english;
    } catch (_) {}
  }

  static Future<void> setLanguage(AppLanguage value) async {
    if (_language == value) return;
    _language = value;
    try {
      final file = _file;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        value == AppLanguage.english ? 'en' : 'ru',
        flush: true,
      );
    } catch (_) {}
    instance.notifyListeners();
  }
}

/// Строки интерфейса. Значения режимов в БД остаются русскими ключами
/// ('Ручной', 'Звонки', 'Авто ВК'...) — переводим только подписи.
abstract final class S {
  static bool get _en => LocaleService.isEnglish;

  // Навигация
  static String get navConnect => _en ? 'Connect' : 'Подключение';
  static String get navLogs => _en ? 'Logs' : 'Логи';
  static String get navInfo => _en ? 'Info' : 'Информация';
  static String get navSettings => _en ? 'Settings' : 'Настройки';

  // Настройки
  static String get settingsTitle => _en ? 'Settings' : 'Настройки';
  static String get accountVk => _en ? 'VK account' : 'Аккаунт ВКонтакте';
  static String get vkStatusAuthorized => _en ? 'Signed in' : 'Авторизован';
  static String get vkStatusGuest => _en ? 'Not signed in' : 'Нет авторизации';
  static String get workMode => _en ? 'Work mode' : 'Режим работы';
  static String get hashes => _en ? 'Hashes' : 'Хеши';
  static String get masking => _en ? 'Masking' : 'Маскировка';
  static String get fingerprint => _en ? 'Fingerprint' : 'Отпечаток';
  static String get extraThreads => _en ? 'Extra threads' : 'Экстра потоки';
  static String get tray => _en ? 'Tray' : 'Трей';
  static String get launchAtStart =>
      _en ? 'Launch at startup' : 'Запуск при старте';
  static String get developerMode =>
      _en ? 'Developer mode' : 'Режим разработчика';
  static String get allowInsecureHttp =>
      _en ? 'Allow HTTP for subscriptions' : 'Разрешить HTTP для подписок';
  static String get allowInsecureHttpWarn => _en
      ? 'HTTP transmits subscription data and passwords in plaintext without TLS encryption. It is vulnerable to interception on untrusted networks.'
      : 'HTTP передаёт данные подписки и пароли в открытом виде без шифрования TLS. Это небезопасно в ненадежных сетях.';
  static String get allowInsecureHttpConfirmTitle =>
      _en ? 'Security Warning' : 'Предупреждение безопасности';
  static String get allowInsecureHttpConfirmButton =>
      _en ? 'Enable anyway' : 'Всё равно включить';
  static String get language => _en ? 'Language' : 'Язык';
  static String get languageRu => 'Русский';
  static String get languageEn => 'English';

  // Маршрутизация
  static String get routingSection => _en ? 'Routing' : 'Маршрутизация';
  static String get routingDesc => _en
      ? 'Direct bypass of selected websites and IPs'
      : 'Прямой обход сайтов и IP без VPN';
  static String get domainRouting =>
      _en ? 'Domain routing' : 'Маршрутизация доменов';
  static String get domainsListButton => _en ? 'Domain list' : 'Список доменов';
  static String get routingDomainsTitle =>
      _en ? 'Domain routing' : 'Маршрутизация доменов';
  static String get ipRouting => _en ? 'IP routing' : 'Маршрутизация IP';
  static String get ipsListButton => _en ? 'IP list' : 'Список IP';
  static String get routingIpsTitle => _en ? 'IP routing' : 'Маршрутизация IP';

  // Пресет РФ
  static String get ruPresetBadge => _en ? 'RU' : 'РФ';
  static String get excludeRuPreset =>
      _en ? 'Bypass Russian services' : 'Исключать сервисы РФ';
  static String get excludeRuPresetHint => _en
      ? 'Zones .ru, .рф, .su, banks, state services and popular resources'
      : 'Зоны .ru, .рф, .su, банки, госуслуги и популярные сервисы';

  // Режим списков
  static String get listMode => _en ? 'List mode' : 'Режим списка';
  static String get modeBlacklist =>
      _en ? 'Bypass (Blacklist)' : 'Исключения (Чёрный список)';
  static String get modeWhitelist =>
      _en ? 'Tunnel only (Whitelist)' : 'Только этот список (Белый список)';

  // Пользовательские списки
  static String get customDomainsLabel =>
      _en ? 'Direct domains (bypass VPN)' : 'Домены напрямую (мимо VPN)';
  static String get customDomainsHint => _en
      ? 'One per line or space-separated, e.g.:\nyandex.ru\n*.company.com'
      : 'По одному на строку или через пробел, например:\nyandex.ru\n*.company.com';
  static String get customIpsLabel => _en
      ? 'Direct IPs and subnets (bypass VPN)'
      : 'IP и подсети напрямую (мимо VPN)';
  static String get customIpsHint => _en
      ? 'One per line or space-separated, e.g.:\n1.2.3.4\n10.0.0.0/8\n192.168.1.0/24'
      : 'По одному на строку или через пробел, например:\n1.2.3.4\n10.0.0.0/8\n192.168.1.0/24';

  static String get excludeRuZones =>
      _en ? 'Exclude RU zones' : 'Исключать RU-зоны';
  static String get templateDomains =>
      _en ? 'Template domains' : 'Шаблонные домены';
  static String get domainWhitelist =>
      _en ? 'Only listed domains' : 'Только список доменов';
  static String get directDomains => _en ? 'Direct domains' : 'Домены напрямую';
  static String get directDomainsHint => _en
      ? 'Direct domains: example.com, *.example.org'
      : 'Домены напрямую: example.com, *.example.org';
  static String get ipWhitelist => _en ? 'Only listed IPs' : 'Только список IP';
  static String get directIps => _en ? 'Direct IPs' : 'IP напрямую';
  static String get directIpsHint => _en
      ? 'Direct IPs: 1.2.3.4, 10.0.0.0/8'
      : 'IP напрямую: 1.2.3.4, 10.0.0.0/8';
  static String get settingsSectionGeneral => _en ? 'General' : 'Основные';
  static String get settingsSectionApp =>
      _en ? 'Application settings' : 'Настройки приложения';

  // Значения режимов (отображение; в БД хранятся русские ключи)
  static String get optCaptcha => _en ? 'Captcha' : 'Капча';
  static String get optCalls => _en ? 'Calls' : 'Звонки';
  static String get optAutoVk => _en ? 'Auto VK' : 'Авто ВК';
  static String get optManual => _en ? 'Manual' : 'Ручной';
  static String get optAutoApi => _en ? 'Auto API' : 'Авто API';
  static String get optMaskSimple => _en ? 'Simple' : 'Простая';
  static String get optMaskMedium => _en ? 'Medium' : 'Средняя';

  static String get warnAutoVkPair => _en
      ? '"Auto VK" work mode only works together with "Auto VK" hashes'
      : 'Режим работы "Авто ВК" работает только в паре с хешами "Авто ВК"';
  static String get warnVkAuthNeeded => _en
      ? '⚠️ This mode requires VK authorization'
      : '⚠️ Для этого режима требуется авторизация ВКонтакте';
  static String get warnHashesVkNeeded => _en
      ? '⚠️ Getting hashes this way requires VK authorization (eternal token)'
      : '⚠️ Для получения хешей этим способом требуется авторизация ВКонтакте (вечный токен)';
  static String get hashHint =>
      _en ? 'Hashes, comma-separated' : 'Хеши через запятую';

  // Логи
  static String get logsTitle => _en ? 'Logs' : 'Логи';
  static String get searchLogs => _en ? 'Search logs' : 'Поиск по логам';
  static String get copy => _en ? 'Copy' : 'Копировать';
  static String get clear => _en ? 'Clear' : 'Очистить';
  static String get logsEmptyTitle => _en ? 'Logs are empty' : 'Логи пусты';
  static String get logsEmptyMessage => _en
      ? 'Nothing to copy yet — the journal is empty'
      : 'Пока нечего копировать — журнал пуст';
  static String get successTitle => _en ? 'Success' : 'Успех';
  static String get logsCopiedMessage =>
      _en ? 'Logs copied!' : 'Логи скопированы!';

  // Импорт
  static String get errorTitle => _en ? 'Error' : 'Ошибка';
  static String get emptyClipboard =>
      _en ? 'Clipboard is empty.' : 'Буфер обмена пуст.';
  static String get readError => _en
      ? 'Failed to read the clipboard.'
      : 'Не удалось прочитать буфер обмена.';
  static String get invalidFormat =>
      _en ? 'No valid links found.' : 'Не найдено ни одной корректной ссылки.';
  static String get saveFailed => _en
      ? 'Links recognized, but an error occurred while saving.'
      : 'Ссылки распознаны, но произошла ошибка при сохранении.';
  static String importedCount(int count) =>
      _en ? 'Profiles imported: $count' : 'Импортировано профилей: $count';
  static String get duplicateHashesOne => _en
      ? 'Server is a duplicate, but hashes were updated'
      : 'Сервер дублируется, но хеши обновлены';
  static String duplicatesHashesMany(int count) => _en
      ? 'Servers are duplicates ($count), but hashes were updated'
      : 'Серверы дублируются ($count), но хеши обновлены';
  static String skippedDuplicates(int count) =>
      _en ? 'Duplicates skipped: $count' : 'Пропущено дубликатов: $count';
  static String get hashesUpdated => _en ? 'Hashes updated' : 'Хеши обновлены';
  static String unrecognizedCount(int count) =>
      _en ? 'Unrecognized links: $count' : 'Нераспознано ссылок: $count';
  static String get noNewTitle => _en ? 'Nothing new' : 'Новых профилей нет';
  static String profileAdded(String name) =>
      _en ? 'Profile "$name" added' : 'Профиль «$name» добавлен';
  static String profileUpdated(String name) =>
      _en ? 'Profile "$name" saved' : 'Профиль «$name» сохранён';
  static String get deletedTitle => _en ? 'Deleted' : 'Удалено';
  static String profileDeleted(String name) =>
      _en ? 'Profile "$name" deleted' : 'Профиль «$name» удалён';

  // Deep-link импорт
  static String get linkNotOpened =>
      _en ? 'Link not opened' : 'Ссылка не открыта';
  static String get linkNotRecognized => _en
      ? 'The link is not recognized as a csqttr profile.'
      : 'Ссылка не распознана как профиль csqttr.';
  static String get importProfileTitle =>
      _en ? 'Profile import' : 'Импорт профиля';
  static String get confirmImportTitle =>
      _en ? 'Confirm server import' : 'Подтвердите импорт сервера';
  static String get confirmImportDesc => _en
      ? 'The profile will be added from the link. Password and hashes are not shown.'
      : 'Профиль будет добавлен из ссылки. Пароль и хеши не показываются.';
  static String get serverData => _en ? 'Server data' : 'Данные сервера';
  static String get address => _en ? 'Address' : 'Адрес';
  static String get port => _en ? 'Port' : 'Порт';
  static String get hashesWillUpdate =>
      _en ? 'Hashes will be updated' : 'Хеши будут обновлены';
  static String get duplicateWarning => _en
      ? 'Server already added — profile will not be created'
      : 'Сервер уже добавлен — профиль не создастся';
  static String get importButton => _en ? 'Import' : 'Импортировать';
  static String get cancelButton => _en ? 'Cancel' : 'Отмена';
  static String get dismiss => _en ? 'Dismiss' : 'Закрыть';

  // Подписки
  static String get addFromSubscription =>
      _en ? 'From subscription (URL)' : 'Из подписки (URL)';
  static String get subscriptionImportTitle =>
      _en ? 'Subscription import' : 'Импорт подписки';
  static String get subscriptionUrlHint =>
      _en ? 'Subscription URL' : 'Адрес подписки';
  static String get subscriptionUrlRequired =>
      _en ? 'Enter subscription URL' : 'Укажите адрес подписки';
  static String get subscriptionImportHint => _en
      ? 'The server returns a list of nodes; existing nodes are updated.'
      : 'Сервер вернёт список узлов; существующие узлы обновятся.';
  static String subscriptionImportedCount(int count) =>
      _en ? 'Nodes added: $count' : 'Добавлено узлов: $count';
  static String subscriptionUpdatedCount(int count) =>
      _en ? 'Nodes updated: $count' : 'Обновлено узлов: $count';
  static String subscriptionSkippedCount(int count) =>
      _en ? 'Nodes skipped: $count' : 'Пропущено узлов: $count';
  static String get subscriptionNothingNew =>
      _en ? 'Subscription is up to date' : 'Подписка не изменилась';
  static String get subscriptionHashesApplied => _en
      ? 'Call hashes from the subscription applied to settings'
      : 'Хеши звонков из подписки применены в настройках';
  static String get subscriptionDefaultTitle =>
      _en ? 'Subscription' : 'Подписка';
  static String get subscriptionDefaultNodeName => _en ? 'Node' : 'Узел';
  static String get subscriptionDefaultServerName => _en ? 'Server' : 'Сервер';
  static String get subscriptionInvalidUrl =>
      _en ? 'Invalid subscription URL' : 'Некорректный адрес URL подписки';
  static String get subscriptionHttpDisabled => _en
      ? 'Insecure HTTP is disabled in settings for security'
      : 'Использование незащищенного протокола HTTP отключено в настройках для безопасности';
  static String subscriptionServerStatus(int code) =>
      _en ? 'Server returned HTTP $code' : 'Сервер вернул статус HTTP $code';
  static String get subscriptionEmptyResponse =>
      _en ? 'Server returned an empty response' : 'Сервер вернул пустой ответ';
  static String get subscriptionInsecureRedirect => _en
      ? 'The server redirected the subscription to insecure HTTP. '
            'Enable "Allow HTTP for subscriptions" if this is intentional'
      : 'Сервер перенаправил подписку на незащищенный HTTP. '
            'Включите «Разрешить HTTP для подписок», если это осознанное решение';
  static String subscriptionUntrustedCertificate(String details) => _en
      ? 'The server TLS certificate is not trusted by the system store. '
            'Check the subscription address and system certificates. ($details)'
      : 'TLS-сертификат сервера не доверен системным хранилищем. '
            'Проверьте адрес подписки и системные сертификаты. ($details)';
  static String subscriptionCertificateError(String details) => _en
      ? 'Certificate verification error: $details'
      : 'Ошибка проверки сертификата: $details';
  static String subscriptionNetworkError(String details) =>
      _en ? 'Network error: $details' : 'Ошибка сети: $details';
  static String get subscriptionTimeout => _en
      ? 'The server response timed out'
      : 'Превышено время ожидания ответа сервера';
  static String get subscriptionFetchFailed => _en
      ? 'Failed to fetch subscription data from the server'
      : 'Не удалось получить данные подписки от сервера';
  static String get subscriptionUnsupportedScheme => _en
      ? 'Unsupported subscription URL scheme'
      : 'Неподдерживаемая схема адреса подписки';
  static String get subscriptionRedirectWithoutLocation => _en
      ? 'The server returned a redirect without a Location header'
      : 'Сервер вернул перенаправление без заголовка Location';
  static String get subscriptionTooManyRedirects => _en
      ? 'Too many redirects while loading the subscription'
      : 'Слишком много перенаправлений при загрузке подписки';
  static String get subscriptionBodyTooLarge => _en
      ? 'The subscription response exceeded the 2 MB limit'
      : 'Размер ответа подписки превысил допустимый лимит (2 МБ)';
  static String get subscriptionRejected => _en
      ? 'The server rejected the subscription request'
      : 'Сервер отклонил запрос подписки';
  static String subscriptionNoNodesInGroup(String group) => _en
      ? 'The "$group" subscription has no available nodes'
      : 'В подписке "$group" отсутствуют доступные узлы';
  static String get subscriptionNoDecryptableNodes => _en
      ? 'None of the subscription nodes could be decrypted or parsed'
      : 'Ни один узел из подписки не удалось расшифровать или разобрать';
  static String get subscriptionNoLink => _en
      ? 'The subscription does not contain a server link'
      : 'В подписке отсутствует ссылка на сервер';
  static String get subscriptionNodeDecryptFailed => _en
      ? 'Failed to decrypt the subscription node link'
      : 'Не удалось расшифровать ссылку узла подписки';
  static String get subscriptionHtmlDecryptFailed => _en
      ? 'Failed to decrypt the subscription link from the HTML page'
      : 'Не удалось расшифровать ссылку подписки из HTML-страницы';
  static String get subscriptionBadNodeLink => _en
      ? 'The subscription link has an invalid node format'
      : 'Ссылка подписки имеет некорректный формат узла';
  static String get subscriptionReadFailed => _en
      ? 'Failed to read the current profiles from the database'
      : 'Не удалось прочитать текущие профили из базы данных';
  static String get subscriptionSaveFailed => _en
      ? 'Failed to save subscription profiles to the database'
      : 'Ошибка записи профилей подписки в базу данных';
  static String get subscriptionDeleteFailed =>
      _en ? 'Failed to delete the subscription' : 'Не удалось удалить подписку';

  static String get subscriptionNameLabel =>
      _en ? 'Subscription name' : 'Название подписки';
  static String get subscriptionNameRequired =>
      _en ? 'Enter a subscription name' : 'Введите название подписки';
  static String get renameSubscription =>
      _en ? 'Rename subscription' : 'Переименовать подписку';
  static String get refreshSubscription =>
      _en ? 'Refresh subscription' : 'Обновить подписку';
  static String get deleteSubscription =>
      _en ? 'Delete subscription' : 'Удалить подписку';
  static String subscriptionDeleteConfirm(String name) => _en
      ? 'Delete subscription "$name" and all of its profiles?'
      : 'Удалить подписку «$name» и все её профили?';
  static String subscriptionDeleted(String name) =>
      _en ? 'Subscription "$name" deleted' : 'Подписка «$name» удалена';

  static String get editSubscription =>
      _en ? 'Edit subscription' : 'Редактировать подписку';
  static String get subscriptionSettings =>
      _en ? 'Subscription settings' : 'Настройки подписки';
  static String get subscriptionDetailsTitle =>
      _en ? 'Subscription' : 'Подписка';
  static String get subscriptionNameSection => _en ? 'Name' : 'Название';
  static String get subscriptionUrlSection =>
      _en ? 'Subscription URL' : 'Ссылка на подписку';
  static String get copied => _en ? 'Copied!' : 'Скопировано!';
  static String get autoUpdateSection => _en ? 'Auto-update' : 'Автообновление';
  static String get autoUpdateOff => _en ? 'Off' : 'Отключено';
  static String get intervalLabel => _en ? 'Interval' : 'Интервал';
  static String get neverUpdated => _en ? 'Never updated' : 'Не обновлялось';
  static String get updatedJustNow => _en ? 'Just now' : 'Только что';
  static String updatedMinutesAgo(int minutes) =>
      _en ? '$minutes min ago' : '$minutes мин назад';
  static String updatedHoursAgo(int hours) =>
      _en ? '$hours h ago' : '$hours ч назад';
  static String updatedAt(String when) =>
      _en ? 'Updated: $when' : 'Обновлено: $when';
  static String serversCount(int count) =>
      _en ? 'Servers: $count' : 'Серверов: $count';
  static String get refreshButton => _en ? 'Refresh' : 'Обновить';
  static String get subscriptionDeleteTitle =>
      _en ? 'Delete subscription?' : 'Удалить подписку?';
  static String subscriptionDeleteBody(int count) => _en
      ? 'All $count subscription servers will be deleted.'
      : 'Все серверы подписки ($count шт.) будут удалены.';
  static String get subscriptionUrlInvalid => _en
      ? 'Enter a valid http(s) subscription URL'
      : 'Укажите корректную http(s)-ссылку подписки';
  static String subscriptionUpdatedLog(String title, int added, int updated) =>
      _en
      ? 'Subscription "$title" updated: $added new, $updated changed'
      : 'Подписка «$title» обновлена: новых $added, обновлено $updated';
  static String subscriptionUpdateFailedLog(String title) => _en
      ? 'Subscription "$title" update failed'
      : 'Ошибка обновления подписки «$title»';
  static String subscriptionHashesLog(String title) => _en
      ? 'Subscription "$title": call hashes applied'
      : 'Подписка «$title»: применены хеши звонков';
  static String get subscriptionUrlChangedLog =>
      _en ? 'Subscription URL changed' : 'Ссылка подписки изменена';

  static String subscriptionIntervalLabel(int minutes) {
    switch (minutes) {
      case 0:
        return autoUpdateOff;
      case 2:
        return _en ? '2 minutes' : '2 минуты';
      case 30:
        return _en ? '30 min' : '30 минут';
      case 60:
        return _en ? '1 hour' : '1 час';

      case 120:
        return _en ? '2 hours' : '2 часа';

      case 360:
        return _en ? '6 hours' : '6 часов';
      case 720:
        return _en ? '12 hours' : '12 часов';
      case 1440:
        return _en ? '24 hours' : '24 часа';
      default:
        return _en ? '$minutes min' : '$minutes мин';
    }
  }

  // Шаблоны разбора HTML подписки. Кириллица обязана жить в l10n (i18n-guard),
  // хотя это не UI-строки, а часть регулярных выражений.
  static final RegExp subscriptionTitlePattern = RegExp(
    r'<title>(?:Подписка|Subscription):\s*([^<]+)</title>',
    caseSensitive: false,
  );
  static final RegExp subscriptionHeadingPattern = RegExp(
    r'<h2[^>]*>(?:Подписка|Subscription):\s*([^<]+)</h2>',
    caseSensitive: false,
  );

  // Подключение
  static String get statusConnect => _en ? 'Connect' : 'Подключиться';
  static String get statusConnecting =>
      _en ? 'Connecting...' : 'Подключение...';
  static String get statusDisconnecting =>
      _en ? 'Disconnecting...' : 'Отключение...';
  static String get statusConnected => _en ? 'Connected' : 'Подключено';
  static String get unnamedProfile => _en ? 'Unnamed' : 'Без имени';
  static String get noProfiles => _en ? 'No profiles' : 'Нет профилей';
  static String get addManually => _en ? 'Manually' : 'Вручную';
  static String get addFromClipboard =>
      _en ? 'From clipboard (links)' : 'Из буфера (ссылки)';
  static String get clipboardReadFailed =>
      _en ? 'Failed to read the clipboard' : 'Не удалось прочитать буфер';

  // Профили
  static String get profileData => _en ? 'Profile data' : 'Данные профиля';
  static String get addProfile => _en ? 'Add profile' : 'Добавить профиль';
  static String get editProfile =>
      _en ? 'Edit profile' : 'Редактировать профиль';
  static String get profileNameHint => _en ? 'Profile name' : 'Имя профиля';
  static String get ipHint => _en ? 'IP address' : 'IP-адрес';
  static String get passwordHint => _en ? 'Profile password' : 'Пароль профиля';
  static String get power => _en ? 'Power' : 'Мощность';
  static String threadsCount(int n) => _en ? '$n threads' : '$n потоков';
  static String get save => _en ? 'Save' : 'Сохранить';
  static String get delete => _en ? 'Delete' : 'Удалить';
  static String get errIpRequired => _en ? 'Enter IP' : 'Укажите IP';
  static String get errPortRange => _en ? 'Port: 1–65535' : 'Порт: 1–65535';
  static String get errPassRequired =>
      _en ? 'Enter password' : 'Укажите пароль';
  static String defaultNodeName(int n) => _en ? 'Node #$n' : 'Узел #$n';

  // Обновление
  static String get updateAvailable =>
      _en ? 'Update available' : 'Доступно обновление';
  static String get version => _en ? 'Version' : 'Версия';
  static String get installed => _en ? 'Installed' : 'Установлена';
  static String get available => _en ? 'Available' : 'Доступна';
  static String get changelog => _en ? 'Changelog' : 'Список изменений';
  static String get downloadReleases =>
      _en ? 'Download on the releases page' : 'Скачать на странице релизов';
  static String get skipVersion =>
      _en ? "Don't remind about this version" : 'Не напоминать про эту версию';

  static String get devModeLogsOn => _en
      ? '── Developer mode: full logs ──'
      : '── Режим разработчика: полные логи ──';
  static String get normalLogsOn =>
      _en ? '── Normal logs mode ──' : '── Обычный режим логов ──';

  // Информация
  static String get browserOpenFailed =>
      _en ? 'Failed to open the browser' : 'Не удалось открыть браузер';
  static String get okTitle => _en ? 'Okay' : 'Хорошо';
  static String reminderHidden(String version) => _en
      ? 'Reminder about $version hidden'
      : 'Напоминание про $version скрыто';
  static String get noUpdatesTitle => _en ? 'No updates' : 'Обновлений нет';
  static String upToDateMessage(String version) => _en
      ? 'Up-to-date version installed ($version)'
      : 'Установлена актуальная версия ($version)';
  static String noReleasesMessage(String version) => _en
      ? 'Installed $version. No published releases on GitHub yet — check back later.'
      : 'Установлена $version. Публикованных релизов '
            'на GitHub ещё нет — загляни позже.';
  static String get checkFailedTitle =>
      _en ? 'Check failed' : 'Проверка не удалась';
  static String get infoTitle => _en ? 'Info' : 'Информация';
  static String get sourceCode =>
      _en ? 'Application source code' : 'Исходный код приложения';
  static String get report => _en ? 'Report' : 'Отчет';
  static String get reportSubtitle => _en ? 'Bug report' : 'Отчет о багах';
  static String get reportCopied =>
      _en ? 'Report copied to clipboard!' : 'Отчет скопирован в буфер обмена!';
  static String get reportIssue =>
      _en ? 'Report a problem' : 'Сообщить о проблеме';
  static String get updateSection => _en ? 'Update' : 'Обновление';
  static String updateStatusHidden(String installed, String? available) => _en
      ? 'Installed $installed · available $available (reminder hidden)'
      : 'Установлена $installed · доступна $available '
            '(напоминание скрыто)';
  static String updateStatusAvailable(String installed, String? available) =>
      _en
      ? 'Installed $installed · available $available'
      : 'Установлена $installed · доступна $available';
  static String updateStatusInstalled(String installed) =>
      _en ? 'Installed $installed' : 'Установлена $installed';

  // Логи и сервисные сообщения. Теги [СТАТУС]/[ЯДРО]/[КОННЕКТ]/[TUN]/[ВК] —
  // стабильные коды, по ним работает фильтр логов, поэтому не переводим.
  static String get logConnecting =>
      _en ? '[STATUS] Connecting...' : '[STATUS] Подключение...';
  static String logConnected(int workers) => _en
      ? '[STATUS] Connected · streams $workers'
      : '[STATUS] Подключено · потоков $workers';
  static String get logDisconnecting =>
      _en ? '[STATUS] Disconnecting...' : '[STATUS] Отключение...';
  static String get logDisconnected =>
      _en ? '[STATUS] Disconnected' : '[STATUS] Отключено';
  static String connectWatchdog(int sec) => _en
      ? 'Failed to connect in $sec s — check your internet '
            'or disable another VPN'
      : 'Не удалось подключиться за $sec с — проверьте интернет '
            'или отключите другой VPN';
  static String get logCoreNoCancel => _en
      ? '[CONNECT] Core did not respond to cancel — state reset'
      : '[CONNECT] Ядро не ответило на отмену — состояние сброшено';
  static String logCoreNoStop(int sec) => _en
      ? '[CONNECT] Core did not confirm shutdown in $sec s — state reset'
      : '[CONNECT] Ядро не подтвердило остановку за $sec с — состояние сброшено';
  static String logLogStreamError(Object e) =>
      _en ? '[CORE] Log stream error: $e' : '[CORE] Ошибка потока логов: $e';
  static String get logLogStreamClosed =>
      _en ? '[CORE] Log stream closed' : '[CORE] Поток логов закрыт';
  static String get logBridgeReady =>
      _en ? '[CORE] Bridge initialized' : '[CORE] Мост инициализирован';
  static String errStartFailed(Object e) =>
      _en ? 'Start failed: $e' : 'Ошибка запуска: $e';
  static String get errNoProfile => _en
      ? 'Add and select a server profile first'
      : 'Сначала добавьте и выберите профиль сервера';
  static String errProfileIncomplete(String? name) => _en
      ? 'Profile "$name" is missing address or port'
      : 'В профиле «$name» не заполнены адрес или порт';
  static String errNoPassword(String? name) => _en
      ? 'Profile "$name" has no password'
      : 'В профиле «$name» не указан пароль';
  static String get errAdminRequired => _en
      ? 'Run the app as administrator '
            '(TUN adapter creation requires elevation)'
      : 'Запустите приложение от имени администратора '
            '(нужны права на создание TUN-адаптера)';
  static String errVkTokenIssue(String issue) =>
      _en ? 'VK token unavailable: $issue' : 'Токен ВК недоступен: $issue';
  static String get errVkLoginRequired => _en
      ? 'VK login required (Settings → VK account)'
      : 'Требуется вход ВКонтакте (Настройки → Аккаунт ВКонтакте)';
  static String get errManualHashesRequired => _en
      ? 'Fill in hashes for manual mode (Settings → Hashes)'
      : 'Для ручного режима заполните хеши (Настройки → Хеши)';
  static String logCallCreated(int created, int total) => _en
      ? '[AUTO API] Call created: $created/$total'
      : '[AUTO API] Звонок создан: $created/$total';
  static String logWorkersCapped(int workers, int maxByHashes) => _en
      ? '[CLIENT] Workers capped by hashes: $workers → $maxByHashes'
      : '[КЛИЕНТ] Потоки ограничены хешами: $workers → $maxByHashes';
  static String get errVkTokenInvalid => _en
      ? 'VK token is invalid — log in again'
      : 'Токен ВК недействителен — выполните вход заново';
  static String get errVkCallsCreateFailed => _en
      ? 'Failed to create VK calls — check your internet and try again'
      : 'Не удалось создать звонки VK — проверь интернет и попробуй ещё раз';
  static String get clientStoppedReason =>
      _en ? 'client stopped' : 'клиент остановлен';
  static String get logCoreStopped =>
      _en ? '[CORE] Core stopped' : '[CORE] Ядро остановлено';
  static String logFinishingCalls(int n) => _en
      ? '[AUTO API] Finishing calls ($n)...'
      : '[AUTO API] Завершаю звонки ($n)...';
  static String logCoreError(bool fatal, int code, String message) => _en
      ? '[CORE] ${fatal ? 'FATAL' : 'Error'} ($code) $message'
      : '[CORE] ${fatal ? 'ФАТАЛЬНО' : 'Ошибка'} ($code) $message';
  static String get errCoreGeneric => _en ? 'Core error' : 'Ошибка ядра';
  static String tunConfig(String ip, String dns) => _en
      ? '[TUN] Network config received: $ip (DNS: $dns)'
      : '[TUN] Конфиг сети получен: $ip (DNS: $dns)';
  static String get logServerRestart => _en
      ? '[CORE] Server restarted by panel'
      : '[CORE] Сервер перезапущен панелью';

  static String get workerReadyLine =>
      _en ? '[WORKER] Worker ready ✓' : '[WORKER] Поток готов ✓';
  static String networkStatsLine(int active, String upMb, String downMb) => _en
      ? '[NET] Active streams: $active | Traffic: ↑$upMb ↓$downMb MB'
      : '[NET] Активных потоков: $active | Трафик: ↑$upMb ↓$downMb МБ';
  static String get wintunCreatedLine =>
      _en ? '[TUN] Wintun adapter created ✓' : '[TUN] Wintun-адаптер создан ✓';
  static String get tunAdapterReadyLine => _en
      ? '[TUN] Network adapter configured (IP/DNS/routes) ✓'
      : '[TUN] Сетевой адаптер настроен (IP/DNS/маршруты) ✓';
  static String get tunRoutesReadyLine => _en
      ? '[TUN] Routes and DNS applied ✓'
      : '[TUN] Маршрутизация и DNS применены ✓';
  static String get vkAuthPassedLine => _en
      ? '[CALLS] VK authorization passed ✓'
      : '[CALLS] Авторизация VK пройдена ✓';
  static String callsFailedLine(String tail) =>
      _en ? '[CALLS] Calls failed $tail' : '[CALLS] Звонки не прошли $tail';
  static String get captchaSolvedLine =>
      _en ? '[CAPTCHA] Captcha solved ✓' : '[CAPTCHA] Капча успешно решена ✓';
  static String get captchaSolvingLine =>
      _en ? '[CAPTCHA] Solving captcha...' : '[CAPTCHA] Решение капчи...';
  static String get serverRestartedByPanel => _en
      ? '[SERVER] Server restarted by panel'
      : '[SERVER] Сервер перезапущен панелью';

  static String get wintunExtracted =>
      _en ? '[TUN] wintun.dll extracted: ' : '[TUN] wintun.dll распакован: ';
  static String wintunExtractFailed(Object e) => _en
      ? '[TUN] Failed to extract wintun.dll: $e'
      : '[TUN] Не удалось распаковать wintun.dll: $e';

  static String get vkWebviewUnavailableLog => _en
      ? '[VK] WebView is not available on this machine'
      : '[VK] WebView недоступен на этой машине';
  static String get vkWebviewUnavailableMsg => _en
      ? 'WebView is not available on this machine '
            '(on Windows: install WebView2 Runtime)'
      : 'WebView недоступен на этой машине '
            '(на Windows: установи WebView2 Runtime)';
  static String get vkTokenSaved =>
      _en ? '[VK] Token saved' : '[VK] Токен сохранён';
  static String vkSecretFallback(String issue) => _en
      ? '[VK] Secret Service unavailable ($issue) — '
            'token saved to an unencrypted file'
      : '[VK] Secret Service недоступен ($issue) — '
            'токен сохранён в файл без шифрования';
  static String get vkTokenTimeout => _en
      ? '[VK] Timed out waiting for token'
      : '[VK] Тайм-аут ожидания токена';
  static String vkTokenSaveFailed(Object e) =>
      _en ? '[VK] Token not saved: $e' : '[VK] Токен не сохранён: $e';
  static String get vkTokenMoved => _en
      ? '[VK] Token moved from file to secure storage'
      : '[VK] Токен перенесён из файла в защищённое хранилище';
  static String vkTokenUnavailable(String issue) =>
      _en ? '[VK] Token unavailable: $issue' : '[VK] Токен недоступен: $issue';
  static String vkTokenDeleteFailed(String issue) => _en
      ? '[VK] Failed to delete token: $issue'
      : '[VK] Не удалось удалить токен: $issue';
  static String get vkKeyringLocked => _en
      ? 'storage is locked — unlock the keyring '
            '(the password is usually entered at system login)'
      : 'хранилище заблокировано — разблокируй keyring '
            '(пароль обычно вводится при входе в систему)';
  static String get vkNoSecretService => _en
      ? 'no Secret Service — install gnome-keyring '
            '(works in KDE too, unlike KWallet)'
      : 'нет Secret Service — установи gnome-keyring '
            '(работает и в KDE, в отличие от KWallet)';
  static String get vkSecretNotFound =>
      _en ? 'entry not found' : 'запись не найдена';
  static String get vkNoDescription => _en ? 'no description' : 'без описания';
  static String get vkFallbackNotice => _en
      ? 'Token saved to an unencrypted file: this system has no Secret '
            'Service (KDE without gnome-keyring or a Live session). '
            'Install gnome-keyring and log in again — the token will move '
            'to secure storage.'
      : 'Токен сохранён в файл без шифрования: на этой системе '
            'нет Secret Service (KDE без gnome-keyring или Live-сессия). '
            'Установи gnome-keyring, войди заново — токен переедет в '
            'защищённое хранилище.';

  static String windowSetupFailed(Object e) => _en
      ? '[WINDOW] Failed to configure window: $e'
      : '[WINDOW] Не удалось настроить окно: $e';
  static String windowCloseLog(int ms) => _en
      ? '[CONNECT] Window close: destroy (${ms}ms)'
      : '[CONNECT] Закрытие окна: destroy ($msмс)';

  // Трей
  static String get statusDisconnected => _en ? 'Disconnected' : 'Отключено';
  static String get trayOpen => _en ? 'Open csqttr' : 'Открыть csqttr';
  static String get trayDisconnect => _en ? 'Disconnect' : 'Отключиться';
  static String get trayExit => _en ? 'Exit' : 'Выход';
  static String trayIconError(Object e) => _en
      ? '[TRAY] Failed to set icon: $e'
      : '[TRAY] Ошибка установки иконки: $e';
  static String get trayMinimizedLog =>
      _en ? '[STATUS] Minimized to tray' : '[STATUS] Свёрнуто в трей';
  static String get trayExitStartLog =>
      _en ? '[CONNECT] Exit: start' : '[CONNECT] Выход: старт';
  static String trayExitHiddenLog(int ms) => _en
      ? '[CONNECT] Exit: UI hidden ($ms ms)'
      : '[CONNECT] Выход: интерфейс скрыт ($ms мс)';
  static String trayExitCoreStoppedLog(int ms) => _en
      ? '[CONNECT] Exit: core stopped ($ms ms)'
      : '[CONNECT] Выход: ядро остановлено ($ms мс)';
  static String trayExitTeardownLog(int ms) => _en
      ? '[CONNECT] Exit: teardown done ($ms ms)'
      : '[CONNECT] Выход: teardown завершён ($ms мс)';

  // Капча
  static String captchaBadRequest(String line) => _en
      ? '[CAPTCHA] Bad request from core: $line'
      : '[CAPTCHA] Некорректный запрос от ядра: $line';
  static String get captchaClientStoppedLog => _en
      ? '[CAPTCHA] Client stopped — not opening the window'
      : '[CAPTCHA] Клиент остановлен — окно не открываю';
  static String get captchaAlreadyOpenLog => _en
      ? '[CAPTCHA] Window already open — parallel request rejected'
      : '[CAPTCHA] Окно уже открыто, параллельный запрос отклонён';
  static String captchaOpeningLog(String mode, int sec) => _en
      ? '[CAPTCHA] WebView($mode): opening solve window (${sec}s)...'
      : '[CAPTCHA] WebView($mode): открываю окно решения (${sec}s)...';
  static String captchaAcceptedLog(String reason) => _en
      ? '[CAPTCHA] Result accepted by core ($reason)'
      : '[CAPTCHA] Результат передан в ядро ($reason)';
  static String captchaRejectedLog(String reason) => _en
      ? '[CAPTCHA] Core rejected the result ($reason) — stale or client stopped'
      : '[CAPTCHA] Ядро не приняло результат ($reason) — устарел или клиент остановлен';
  static String get captchaWindowTitle =>
      _en ? 'Confirm you are not a robot' : 'Подтвердите, что вы не робот';
  static String get captchaReasonClosed =>
      _en ? 'window closed by user' : 'окно закрыто пользователем';
  static String get captchaReasonCaptured =>
      _en ? 'success_token captured' : 'success_token перехвачен';
  static String captchaReasonTimeout(int sec) =>
      _en ? 'timeout $sec s' : 'таймаут ${sec}s';
  static String captchaOpenFailed(Object e) => _en
      ? '[CAPTCHA] Failed to open WebView: $e'
      : '[CAPTCHA] Не удалось открыть WebView: $e';
  static String get captchaReasonWebview =>
      _en ? 'webview error' : 'ошибка WebView';

  // Автозапуск
  static String autostartStateReadError(Object e) => _en
      ? '[AUTOSTART] Failed to read state: $e'
      : '[AUTOSTART] Ошибка чтения состояния: $e';
  static String get autostartUnsupportedLog => _en
      ? '[AUTOSTART] Autostart is not supported on this platform'
      : '[AUTOSTART] На этой платформе автозапуск не поддерживается';
  static String autostartTaskCreateFailed(int code) => _en
      ? '[AUTOSTART] Failed to create task (code $code)'
      : '[AUTOSTART] Не удалось создать задачу (код $code)';
  static String get autostartTaskCreatedLog => _en
      ? '[AUTOSTART] Task created (elevated run)'
      : '[AUTOSTART] Задача создана (запуск от админа)';
  static String autostartEnableError(Object e) => _en
      ? '[AUTOSTART] Failed to enable: $e'
      : '[AUTOSTART] Ошибка включения: $e';
  static String autostartTaskDeleteFailed(int code) => _en
      ? '[AUTOSTART] Failed to delete task (code $code)'
      : '[AUTOSTART] Не удалось удалить задачу (код $code)';
  static String get autostartTaskDeletedLog =>
      _en ? '[AUTOSTART] Task deleted' : '[AUTOSTART] Задача удалена';
  static String get autostartEntryDeletedLog =>
      _en ? '[AUTOSTART] Entry deleted' : '[AUTOSTART] Запись удалена';
  static String autostartDisableError(Object e) => _en
      ? '[AUTOSTART] Failed to disable: $e'
      : '[AUTOSTART] Ошибка выключения: $e';
  static String get autostartNoHomeLog => _en
      ? '[AUTOSTART] No HOME/XDG_CONFIG_HOME — nowhere to write the entry'
      : '[AUTOSTART] Нет HOME/XDG_CONFIG_HOME — некуда писать запись';
  static String autostartEntryCreated(String path) => _en
      ? '[AUTOSTART] Entry created: $path'
      : '[AUTOSTART] Запись создана: $path';
  static String get autostartGrantHintLog => _en
      ? '[AUTOSTART] Before the first autostart, run csqttr from the menu '
            'and confirm the TUN permission grant (once)'
      : '[AUTOSTART] Перед первым автозапуском запусти csqttr из меню '
            'и подтверди выдачу права туннеля (однократно)';
  static String autostartRunFailed(int code) => _en
      ? 'Failed to start the process (GetLastError: $code)'
      : 'Не удалось запустить процесс (GetLastError: $code)';
  static String autostartWaitTimeout(int timeoutMs, int wait) => _en
      ? 'Process did not exit within ${timeoutMs}ms (wait code $wait)'
      : 'Процесс не завершился за $timeoutMs мс (код ожидания $wait)';
  static String get autostartExitCodeFailed =>
      _en ? 'GetExitCodeProcess failed' : 'GetExitCodeProcess не удался';

  // Браузер
  static String browserOnlyHttp(String url) => _en
      ? 'only http/https with an explicit host: $url'
      : 'только http/https с указанным хостом: $url';
  static String browserPrivateHost(String url) => _en
      ? 'private/reserved host: $url'
      : 'приватный/зарезервированный хост: $url';
  static String get browserUnsupportedLog => _en
      ? '[SERVICE] Opening the browser is not supported on this OS'
      : '[SERVICE] Открытие браузера на этой ОС не поддержано';
  static String browserRejectedLog(String msg) => _en
      ? '[SERVICE] Link rejected: $msg'
      : '[SERVICE] Ссылка отклонена: $msg';
  static String browserOpenFailedLog(Object e) => _en
      ? '[SERVICE] Browser did not open: $e'
      : '[SERVICE] Браузер не открылся: $e';

  // Авто API (VK)
  static String get vkApiNoResponse =>
      _en ? 'no response from VK API' : 'нет ответа VK API';
  static String get vkNoResponseField => _en
      ? 'no response in the calls.start reply'
      : 'нет response в ответе calls.start';
  static String get vkEmptyCallId => _en
      ? 'empty call_id/hash in the calls.start reply'
      : 'пустой call_id/hash в ответе calls.start';
  static String callNotCreatedCode(int code, String msg) => _en
      ? '[AUTO API] Call not created · code=$code $msg'
      : '[AUTO API] Звонок не создан · код=$code $msg';
  static String callNotCreated(String reason) => _en
      ? '[AUTO API] Call not created · $reason'
      : '[AUTO API] Звонок не создан · $reason';
  static String get vkTokenInvalidLog => _en
      ? '[AUTO API] Token is invalid · log in again'
      : '[AUTO API] Токен недействителен · войдите снова';
  static String callsDistributed(int created, int count) => _en
      ? '[AUTO API] Calls $created/$count · workers distributed'
      : '[AUTO API] Звонки $created/$count · потоки распределены';
  static String callsFinished(int finished, int total) => _en
      ? '[AUTO API] Calls finished $finished/$total'
      : '[AUTO API] Звонки завершены $finished/$total';
  static String callUnavailableLine(int code) => _en
      ? '[CALLS] Error: call hash unavailable (code $code)'
      : '[ЗВОНКИ] Ошибка: хеш звонка недоступен (код $code)';

  static String get autostartVerifyPresentOk => _en
      ? '[AUTOSTART] Verified: task is present ✓'
      : '[AUTOSTART] Проверено: задача есть ✓';
  static String get autostartVerifyPresentFail => _en
      ? '[AUTOSTART] Verified: task is MISSING (expected present)'
      : '[AUTOSTART] Проверено: задачи НЕТ (ожидалась)';
  static String get autostartVerifyAbsentOk => _en
      ? '[AUTOSTART] Verified: task is absent ✓'
      : '[AUTOSTART] Проверено: задачи нет ✓';
  static String get autostartVerifyAbsentFail => _en
      ? '[AUTOSTART] Verified: task is STILL present (expected absent)'
      : '[AUTOSTART] Проверено: задача ВСЁ ЕЩЁ есть (ожидалось отсутствие)';
  static String get autostartVerifyUnknown => _en
      ? '[AUTOSTART] Verified: task state unknown (query failed)'
      : '[AUTOSTART] Проверено: состояние задачи неизвестно (ошибка запроса)';

  // Обновление
  static String get updateFromCache => _en ? 'cache' : 'кэш';
  static String get updateReleaseNoTag =>
      _en ? 'release without a version tag' : 'релиз без тега версии';
  static String updateAvailableLog(String tag, String current) => _en
      ? '[UPDATE] Version $tag available (installed $current)'
      : '[ОБНОВЛЕНИЕ] Доступна версия $tag (установлена $current)';
  static String updateBadJson(String detail) => _en
      ? 'server returned invalid JSON: $detail'
      : 'сервер вернул некорректный JSON: $detail';
  static String updateServerError(String msg) =>
      _en ? 'server replied: $msg' : 'сервер ответил: $msg';
  static String updateNoNetwork(String msg) =>
      _en ? 'no network: $msg' : 'нет сети: $msg';
  static String get updateTimeout => _en
      ? 'server did not respond within 15 seconds'
      : 'сервер не ответил за 15 секунд';
  static String updateCheckFailedMsg(Object e) =>
      _en ? 'check failed: $e' : 'проверка не удалась: $e';
  static String get updateNotJsonObject =>
      _en ? 'response is not a JSON object' : 'ответ не является JSON-объектом';

  // TUN-права (Linux)
  static String get tunNoWrapperLog => _en
      ? '[TUN] No permission, no csqttr-tun wrapper nearby'
      : '[TUN] Права нет, обёртки csqttr-tun нет рядом';
  static String get tunNoWrapperIssue => _en
      ? 'No tunnel permission (cap_net_admin) and no csqttr-tun wrapper '
            'next to the app. Run the app via csqttr.sh'
      : 'Нет права на туннель (cap_net_admin) и рядом с приложением '
            'нет обёртки csqttr-tun. Запусти приложение через csqttr.sh';
  static String get tunGrantDisabledLog => _en
      ? '[TUN] No permission, grant disabled (CSQTTR_NO_GRANT)'
      : '[TUN] Права нет, выдача отключена (CSQTTR_NO_GRANT)';
  static String get tunGrantDisabledIssue => _en
      ? 'No tunnel permission (cap_net_admin). Run the app via csqttr.sh '
            'or without the CSQTTR_NO_GRANT variable'
      : 'Нет права на туннель (cap_net_admin). Запусти приложение '
            'через csqttr.sh или без переменной CSQTTR_NO_GRANT';
  static String tunGrantErrorLog(Object e) =>
      _en ? '[TUN] Grant failed: $e' : '[TUN] Выдача права не удалась: $e';
  static String get tunGrantedLog => _en
      ? '[TUN] Permission granted (csqttr-tun) — restarting the app'
      : '[TUN] Право выдано (csqttr-tun) — перезапускаю приложение';
  static String tunPkexecCancelled(int code) => _en
      ? 'TUN permission grant cancelled or failed (pkexec, code $code)'
      : 'Выдача права TUN отменена или не удалась (pkexec, код $code)';
  static String tunPkexecFailed(String stderr) => _en
      ? 'TUN permission grant failed: $stderr'
      : 'Выдача права TUN не удалась: $stderr';
  static String tunPkexecUnavailable(String wrapper, Object e) => _en
      ? 'pkexec unavailable — grant manually in a terminal:\n'
            'sudo setcap cap_net_admin+ep "$wrapper"\n($e)'
      : 'pkexec недоступен — выдай право вручную в терминале:\n'
            'sudo setcap cap_net_admin+ep "$wrapper"\n($e)';
  static String tunRestartFailed(Object e) =>
      _en ? '[TUN] Restart failed: $e' : '[TUN] Перезапуск не удался: $e';

  // VK-токен и разное
  static String get vkResetConfirmTitle =>
      _en ? 'Reset authorization?' : 'Сбросить авторизацию?';
  static String get vkResetConfirmBody => _en
      ? 'Auto API and Auto VK modes will stop working until you log in again.'
      : 'Режимы «Авто API» и «Авто ВК» перестанут работать до повторного входа.';
  static String get cancelButton2 => _en ? 'Cancel' : 'Отмена';
  static String get resetButton => _en ? 'Reset' : 'Сбросить';
  static String get vkTokenDeleteFailedShort =>
      _en ? '[VK] Failed to delete the token' : '[VK] Не удалось удалить токен';
  static String vkLoginFailedLog(String error) => _en
      ? '[VK] Login not completed: $error'
      : '[VK] Вход не завершён: $error';
  static String get vkLoginFailedTitle =>
      _en ? 'Login not completed' : 'Вход не завершён';
  static String get vkLoginWithNoticeTitle => _en
      ? 'Authorization completed (with a caveat)'
      : 'Авторизация пройдена (с оговоркой)';
  static String get vkLoginOkMessage =>
      _en ? 'VK authorization completed' : 'Авторизация ВКонтакте пройдена';
  static String get vkResetButton => _en ? 'Reset VK' : 'Сброс ВК';
  static String get vkLoginButton => _en ? 'Log in' : 'Логин';

  static String reportStateLine(String state) =>
      _en ? '- State: $state' : '- Состояние: $state';

  static String get vkAuthWindowTitle =>
      _en ? 'VK authorization' : 'Авторизация ВКонтакте';
  static String get vkWindowClosedEarly => _en
      ? 'window closed before login completed'
      : 'окно закрыто до завершения входа';
  static String vkLoginTimeoutMsg(int minutes) => _en
      ? 'no token after $minutes min — the window was closed'
      : 'токен не получен за $minutes мин — окно закрыто';
  static String get vkSilentTokenFailed => _en
      ? 'VK issued a silent token instead of an access token. '
            'Try logging in again.'
      : 'ВК выдал silent_token вместо access_token. Попробуй войти ещё раз.';
  static String get vkFloodControl => _en
      ? 'VK is limiting login attempts (Flood control). '
            'Wait from an hour to a day, then try once.'
      : 'ВК ограничил попытки входа (Flood control). '
            'Подожди от часа до суток и попробуй один раз.';
  static String get vkPasskeyUnsupported => _en
      ? 'This account requires a passkey, and the built-in browser cannot '
            'use it. Sign in via the official VK app or a regular browser.'
      : 'Для этого аккаунта требуется вход по электронному ключу (passkey), '
            'встроенный браузер его не поддерживает. Войди через официальное '
            'приложение ВК или обычный браузер.';
  static String get vkAccountBlocked => _en
      ? 'Your VK page is blocked. Restore access on vk.com, then sign in again.'
      : 'Страница ВК заблокирована. Восстанови доступ на vk.com и войди заново.';
  static String vkApiError(int code, String text) {
    final detail = text.isEmpty ? '' : ': $text';
    return _en ? 'VK API error $code$detail' : 'Ошибка VK API $code$detail';
  }

  static String vkOAuthError(String error, String description) {
    final detail = description.isEmpty ? error : '$error: $description';
    return _en
        ? 'VK rejected the login ($detail)'
        : 'ВК отклонил вход ($detail)';
  }

  static String get vkCodeInsteadOfToken => _en
      ? 'VK returned an authorization code instead of a token'
      : 'ВК вернул код авторизации вместо токена';
  static String vkSaveFailedMsg(Object e) =>
      _en ? 'failed to save the token: $e' : 'не удалось сохранить токен: $e';
  static String serverProfileName(int n) => _en ? 'Server #$n' : 'Сервер #$n';
  static String get dbNotInitialized =>
      _en ? 'DbService.init() was not called' : 'DbService.init() не вызван';

  // Диагностический отчёт
  static String reportAutostartLine(String state) =>
      _en ? 'Autostart: $state' : 'Автозапуск: $state';
  static String reportAutostartState(bool? enabled) => enabled == null
      ? (_en
            ? 'not supported on this platform'
            : 'не поддерживается на этой платформе')
      : (enabled
            ? (_en ? 'enabled' : 'включён')
            : (_en ? 'disabled' : 'выключен'));
  static String get reportLinuxEnv =>
      _en ? 'Linux environment:' : 'Linux-окружение:';
  static String get reportConnectionSection =>
      _en ? 'Connection:' : 'Подключение:';
  static String reportStreamsLine(int workers, String up, String down) => _en
      ? '- Streams: $workers | Sent: $up | Received: $down'
      : '- Потоки: $workers | Отдано: $up | Получено: $down';
  static String reportLastErrorLine(String e) =>
      _en ? '- Last error: $e' : '- Последняя ошибка: $e';
  static String reportProfilesLine(int n) =>
      _en ? 'Profiles: $n' : 'Профили: $n';
  static String reportProfile(
    String name,
    String ip,
    String port,
    String power,
    bool isActive,
  ) => _en
      ? '- ${isActive ? "[active] " : ""}$name: $ip:$port, streams: $power'
      : '- ${isActive ? "[активный] " : ""}$name: $ip:$port, потоков: $power';
  static String get reportActiveFirst => _en
      ? 'The active profile is listed first.'
      : 'Активный профиль указан первым.';
  static String reportLogTail(int n) =>
      _en ? 'Journal (last $n lines):' : 'Журнал (последние $n строк):';
  static String get reportTunMissing => _en
      ? '/dev/net/tun: missing (tun kernel module not loaded?)'
      : '/dev/net/tun: отсутствует (модуль ядра tun не загружен?)';
  static String reportTunPresent(String mode) =>
      _en ? '/dev/net/tun: present ($mode)' : '/dev/net/tun: есть ($mode)';
  static String reportCapsLine(String v) =>
      _en ? 'Permissions: $v' : 'Права: $v';
  static String get reportLauncherYes => _en
      ? 'Launcher: yes (library checks and TUN permission were performed)'
      : 'Лаунчер: да (проверки библиотек и права TUN выполнялись)';
  static String get reportLauncherNo => _en
      ? 'Launcher: no — the binary was started directly, run csqttr.sh'
      : 'Лаунчер: нет — запущен бинарник напрямую, запускай csqttr.sh';
  static String get reportDnsResolved => _en
      ? 'DNS: systemd-resolved (switching via resolvectl)'
      : 'DNS: systemd-resolved (переключение через resolvectl)';
  static String get reportDnsPlain => _en
      ? 'DNS: without systemd-resolved (/etc/resolv.conf will be overwritten)'
      : 'DNS: без systemd-resolved (будет перезаписан /etc/resolv.conf)';
  static String get reportUnknownValue => _en ? 'unknown' : 'неизвестен';
  static String get reportGnomeHint => _en
      ? ' — AppIndicator extension is required for the tray'
      : ' — для трея нужно расширение AppIndicator';
  static String reportDesktopLine(
    String desktop,
    String session,
    String hint,
  ) => _en
      ? 'Desktop: $desktop, session $session$hint'
      : 'Рабочий стол: $desktop, сессия $session$hint';
  static String get reportCapsRoot =>
      _en ? 'root — tunnel available' : 'root — туннель доступен';
  static String get reportCapsGranted => _en
      ? 'CAP_NET_ADMIN present (via csqttr-tun/launcher) — tunnel available'
      : 'CAP_NET_ADMIN есть (через csqttr-tun/лаунчер) — туннель доступен';
  static String reportCapsUser(int uid) => _en
      ? 'regular user (uid $uid), no CAP_NET_ADMIN — run via csqttr.sh '
            '(it grants the csqttr-tun permission)'
      : 'обычный пользователь (uid $uid), CAP_NET_ADMIN нет — запусти через '
            'csqttr.sh (выдаст право на csqttr-tun)';
  static String get reportCapsUnknown => _en
      ? 'unknown — /proc/self/status not read'
      : 'неизвестны — /proc/self/status не прочитан';
  static String reportKernel(String raw) => _en ? 'kernel $raw' : 'ядро $raw';
  static String get unitB => _en ? 'B' : 'Б';
  static String get unitKB => _en ? 'KB' : 'КБ';
  static String get unitMB => _en ? 'MB' : 'МБ';
  static String get unitGB => _en ? 'GB' : 'ГБ';

  // Мобильный клиент (Android)
  static String get errVpnPermissionDenied => _en
      ? 'Android VPN permission was denied.'
      : 'Android не выдал разрешение на VPN.';
  static String errVpnStartFailed(Object detail) =>
      _en ? 'VPN start failed: $detail' : 'Ошибка запуска VPN: $detail';
  static String get logVpnRevoked => _en
      ? '[VPN] System revoked VPN permission — stopping tunnel'
      : '[VPN] Система отозвала VPN-разрешение — остановка туннеля';
  static String get logVpnReady => _en
      ? '[VPN] Android TUN interface is ready'
      : '[VPN] Android TUN-интерфейс готов';

  static String get mobStatusDisconnected => _en ? 'Disconnected' : 'Отключено';
  static String get mobStatusConnecting =>
      _en ? 'Connecting...' : 'Подключение...';
  static String get mobStatusConnected => _en ? 'Connected' : 'Подключено';
  static String get mobStatusDisconnecting =>
      _en ? 'Disconnecting...' : 'Отключение...';
  static String get mobHintTapToConnect =>
      _en ? 'Tap to connect' : 'Нажмите для подключения';
  static String get mobHintConnecting =>
      _en ? 'Establishing tunnel...' : 'Установка соединения...';
  static String get mobHintDisconnecting =>
      _en ? 'Stopping tunnel...' : 'Остановка туннеля...';
  static String get mobHintCheckProfile => _en
      ? 'Select or configure a profile before connecting'
      : 'Выберите или настройте профиль перед подключением';
  static String mobHintActive(String duration) =>
      _en ? 'Active: $duration' : 'Активно: $duration';

  static String get mobNoProfile => _en ? 'No profiles' : 'Нет профилей';
  static String get mobSelectProfile =>
      _en ? 'Select profile' : 'Выбор профиля';
  static String get mobAddProfile => _en ? 'Add profile' : 'Добавить профиль';
  static String get mobFromClipboard =>
      _en ? 'From clipboard' : 'Из буфера обмена';
  static String get mobNoClipboardLink => _en
      ? 'Clipboard does not contain a csqtt:// link'
      : 'В буфере нет ссылки csqtt://';
  static String get mobClipboardAdded =>
      _en ? 'Profile added from clipboard' : 'Профиль добавлен из буфера';
  static String get mobStopTunnelFirst => _en
      ? 'Stop the tunnel before editing'
      : 'Остановите туннель перед изменением';
  static String get mobProfilesEmptyHint => _en
      ? 'Tap + at the top right to add a server or subscription'
      : 'Нажмите + в правом верхнем углу, чтобы добавить сервер или подписку';

  static String get mobTabConnection => _en ? 'Connection' : 'Подключение';
  static String get mobTabLogs => _en ? 'Logs' : 'Логи';
  static String get mobTabRouting => _en ? 'Routing' : 'Роутинг';
  static String get mobSettingsTitle => _en ? 'Settings' : 'Настройки';
  static String get mobAboutTitle => _en ? 'About' : 'О проекте';
  static String get mobGuideTitle => _en ? 'Setup guide' : 'Инструкция';
  static String get mobGuideSubtitle => _en
      ? 'How to sign in and create call links'
      : 'Вход, ссылки и настройка сервисов';
  static String get mobGuideSelectService =>
      _en ? 'Use this service' : 'Выбрать этот сервис';
  static String get mobGuideAlreadySelected =>
      _en ? 'Currently selected' : 'Уже выбран';
  static String mobGuideSelectedToast(String name) =>
      _en ? 'Selected: $name' : 'Выбран сервис: $name';
  static String get mobGuideBadgeAuth =>
      _en ? 'Account sign-in' : 'Вход в аккаунт';
  static String get mobGuideBadgeGuest =>
      _en ? 'No account needed' : 'Без входа';
  static String get mobGuideBadgeAuthOrLink =>
      _en ? 'Account or call link' : 'Аккаунт или ссылка';
  static String get mobGuideBadgeAuthAndChat =>
      _en ? 'Account + chat/group' : 'Аккаунт + чат';

  static String get mobGuideVkCallsSummary => _en
      ? 'Works via VK account sign-in (auto-creates call link) or manually via a link/hash from vk.com/calls.'
      : 'Работает через вход в аккаунт ВКонтакте (ссылка создаётся сама) или вручную по ссылке из vk.com/calls.';
  static String get mobGuideVkCallsStep1Title =>
      _en ? 'Choose connection mode' : 'Выберите способ';
  static String get mobGuideVkCallsStep1Body => _en
      ? 'In Settings → Hash mode pick «Auto VK» or «Auto API» to sign into VK, or «Manual» to connect without signing in.'
      : 'В Настройках → «Способ хэшей» выберите «Авто ВК» или «Авто API» для входа, либо «Ручной» — если хотите подключаться без аккаунта.';
  static String get mobGuideVkCallsStep2Title =>
      _en ? 'Sign in (Auto modes)' : 'Вход в аккаунт (авто-режим)';
  static String get mobGuideVkCallsStep2Body => _en
      ? 'Tap «Sign in» on the main screen or in Settings and log in to VK. The app will automatically obtain a token and create calls.'
      : 'Нажмите «Войти» на главном экране или в Настройках и авторизуйтесь во ВКонтакте — токен и звонки создадутся автоматически.';
  static String get mobGuideVkCallsStep3Title =>
      _en ? 'Create a link (Manual mode)' : 'Создание ссылки (ручной режим)';
  static String get mobGuideVkCallsStep3Body => _en
      ? 'Open vk.com/calls (or the VK app), start a call and copy its link (https://vk.com/call/join/...) or the hash after /join/. Paste one or more hashes in Settings → Manual hashes.'
      : 'Откройте vk.com/calls (или приложение VK), создайте звонок, скопируйте ссылку вида https://vk.com/call/join/... (или только код после /join/) и добавьте её в «Хэши вручную» в Настройках.';
  static String get mobGuideVkCallsStep4Title =>
      _en ? 'Captcha handling' : 'Если появляется капча';
  static String get mobGuideVkCallsStep4Body => _en
      ? 'If VK asks for verification, a window opens automatically — complete the check to continue connecting.'
      : 'При запросе проверки откроется встроенное окно — пройдите капчу, и подключение продолжится само.';

  static String get mobGuideVkWorkspaceSummary => _en
      ? 'Guest TURN connection with no VK account or manual call links required.'
      : 'Гостевое подключение без входа в аккаунт и без создания ссылок.';
  static String get mobGuideVkWorkspaceStep1Title =>
      _en ? 'No sign-in required' : 'Аккаунт не нужен';
  static String get mobGuideVkWorkspaceStep1Body => _en
      ? 'Select «VK WorkSpace» as the TURN provider — no login, password, or manual hash is needed.'
      : 'Выберите провайдер «VK WorkSpace» — входить в аккаунт или вставлять ссылки не требуется.';
  static String get mobGuideVkWorkspaceStep2Title =>
      _en ? 'Select server & connect' : 'Выберите сервер и подключитесь';
  static String get mobGuideVkWorkspaceStep2Body => _en
      ? 'Return to the main screen, pick a profile and tap Connect. Both UDP and TCP/TLS transports are supported.'
      : 'Вернитесь на главный экран, выберите сервер и нажмите кнопку подключения. Работают оба транспорта: UDP и TCP/TLS.';

  static String get mobGuideDionSummary => _en
      ? 'Requires a Dion account (dion.vc). You do not need to create or paste a conference link manually.'
      : 'Нужен вход в аккаунт Дион (dion.vc). Создавать или копировать ссылку на встречу вручную не нужно.';
  static String get mobGuideDionStep1Title =>
      _en ? 'Sign in to Dion' : 'Войдите в аккаунт Дион';
  static String get mobGuideDionStep1Body => _en
      ? 'Tap «Sign in» on the main screen or in Settings and log in to your dion.vc account in the modal window.'
      : 'Нажмите «Войти» на главном экране или в Настройках и авторизуйтесь в своём аккаунте dion.vc во всплывающем окне.';
  static String get mobGuideDionStep2Title =>
      _en ? 'Room is created automatically' : 'Комната создаётся сама';
  static String get mobGuideDionStep2Body => _en
      ? 'Once signed in, the app automatically obtains credentials and starts a room on connect. If the session expires later, simply sign in again.'
      : 'После входа приложение само получает данные доступа и поднимает комнату при подключении. Если сессия устареет, достаточно заново войти.';

  static String get mobGuideMaxSummary => _en
      ? 'Requires a MAX account and any chat or group inside MAX — no external link needs to be pasted.'
      : 'Нужен аккаунт MAX и любой чат или группа внутри него — вставлять ссылки вручную не требуется.';
  static String get mobGuideMaxStep1Title => _en
      ? 'Prepare a chat or group in MAX'
      : 'Подготовьте чат или группу в MAX';
  static String get mobGuideMaxStep1Body => _en
      ? 'Before or during sign-in, make sure you have at least one group or chat in MAX (you can create an empty private group just for yourself).'
      : 'Убедитесь, что в MAX есть хотя бы одна группа или чат — подойдёт даже пустая закрытая группа, созданная для себя.';
  static String get mobGuideMaxStep2Title =>
      _en ? 'Sign in and open the group' : 'Войдите и откройте группу';
  static String get mobGuideMaxStep2Body => _en
      ? 'Tap «Sign in», log in to web.max.ru, and DO NOT close the window right away — click into any group/chat inside MAX so the app captures its group ID and closes automatically.'
      : 'Нажмите «Войти», авторизуйтесь на web.max.ru и НЕ закрывайте окно сразу: откройте внутри MAX нужную группу или чат, чтобы приложение запомнило group_id и закрыло окно само.';
  static String get mobGuideMaxStep3Title =>
      _en ? 'Connect from main screen' : 'Подключайтесь с главного экрана';
  static String get mobGuideMaxStep3Body => _en
      ? 'After the group is saved, you only need to tap Connect on the main tab. You can switch the group anytime by signing out and back in.'
      : 'После привязки группы достаточно нажимать кнопку подключения на главном экране. Чтобы сменить группу, выйдите и войдите снова.';

  static String get mobLogsEmpty => _en ? 'Logs are empty' : 'Логи пусты';
  static String get mobLogsEmptyHint => _en
      ? 'Connect to see tunnel events'
      : 'Подключитесь, чтобы увидеть события';
  static String get mobLogsClearTitle => _en ? 'Clear logs?' : 'Очистить логи?';
  static String get mobLogsClearSubtitle => _en
      ? 'Cleared entries cannot be restored.'
      : 'Удалённые записи нельзя восстановить.';
  static String get mobLogsClearAction => _en ? 'Clear' : 'Очистить';
  static String get mobLogsCopied =>
      _en ? 'Logs copied to clipboard' : 'Логи скопированы в буфер';
  static String mobLogsNothingFound(String query) => _en
      ? 'Nothing found for "$query"'
      : 'Ничего не найдено по запросу «$query»';

  static String get mobRoutingAppsTitle =>
      _en ? 'App routing' : 'Маршрутизация приложений';
  static String get mobRoutingIpsTitle =>
      _en ? 'IP routing' : 'Маршрутизация по IP';
  static String get mobRoutingDomainsTitle =>
      _en ? 'Domain routing' : 'Маршрутизация по доменам';
  static String mobRoutingAppsCountWhite(int n) =>
      _en ? '$n apps in tunnel' : 'В туннеле $n прил.';
  static String mobRoutingAppsCountBlack(int n) =>
      _en ? '$n apps excluded' : 'Исключено $n прил.';
  static String mobRoutingIpsCount(int n) =>
      _en ? '$n IP rules configured' : 'Настроено $n IP';
  static String mobRoutingDomainsCountWhite(int n) =>
      _en ? '$n domains in tunnel' : 'В туннеле $n доменов';
  static String mobRoutingDomainsCountBlack(int n) =>
      _en ? '$n domains direct' : 'Настроено $n доменов';
  static String get mobRoutingModeBlacklist =>
      _en ? 'Exclude (blacklist)' : 'Исключения (чёрный)';
  static String get mobRoutingModeWhitelist =>
      _en ? 'Only selected (whitelist)' : 'Только выбранные (белый)';
  static String get mobRoutingSearchApps =>
      _en ? 'Search apps...' : 'Поиск приложений...';
  static String get mobRoutingShowSystem =>
      _en ? 'System apps' : 'Системные приложения';
  static String get mobRoutingLoadingApps =>
      _en ? 'Loading installed apps...' : 'Загрузка приложений...';
  static String get mobRoutingNoApps =>
      _en ? 'Nothing found' : 'Ничего не найдено';
  static String get mobRoutingSaved =>
      _en ? 'Routing rules saved' : 'Правила маршрутизации сохранены';
  static String get mobRoutingRestartHint => _en
      ? 'Reconnect the tunnel to apply app changes'
      : 'Переподключите туннель для применения правил приложений';
  static String get mobRoutingAppsDisabledNote => _en
      ? 'Active tunnel: reconnect after saving to update per-app VPN rules'
      : 'Туннель активен: после сохранения переподключитесь для обновления';
  static String get mobRoutingRuPresets =>
      _en ? 'Popular RU apps' : 'Популярные RU-приложения';
  static String get mobRoutingRuPresetsApplied =>
      _en ? 'RU presets added' : 'RU-пресеты добавлены';
  static String get mobRoutingSelectAll =>
      _en ? 'Clear selection' : 'Сбросить выбор';

  static String get mobSectionConnection => _en ? 'CONNECTION' : 'ПОДКЛЮЧЕНИЕ';
  static String get mobSectionApp => _en ? 'APPLICATION' : 'ПРИЛОЖЕНИЕ';
  static String get mobVkSignIn => _en ? 'VK Sign-in' : 'VK авторизация';
  static String get mobVkSignedIn => _en ? 'Authorized' : 'Выполнен вход';
  static String get mobVkSignInAction => _en ? 'Sign in' : 'Войти';
  static String get mobVkLogout => _en ? 'Reset VK token' : 'Сбросить VK токен';
  static String get mobVkLogoutAction => _en ? 'Reset' : 'Сбросить';
  static String get mobVkLogoutConfirm => _en
      ? 'Are you sure you want to remove the saved VK access token?'
      : 'Удалить сохранённый токен VK?';
  static String get mobManualHashes =>
      _en ? 'Manual VK hashes' : 'Ручные VK хеши';
  static String mobManualHashesCount(int n) => n > 0
      ? (_en ? 'Configured: $n' : 'Заполнено: $n')
      : (_en ? 'Configure' : 'Настроить');
  static String get mobManualHashesHint => _en
      ? 'Enter call links or hashes (one per line or comma-separated)'
      : 'Вставьте ссылки на звонки или хеши (по одному на строку или через запятую)';
  static String get mobLanguage => _en ? 'Language' : 'Язык';
  static String get mobDesignBy => 'design by luminescq';
  static String get mobWorkedOnProject =>
      _en ? 'Contributors' : 'Над проектом работали';
  static String get mobVersionLabel => _en ? 'Version' : 'Версия';
  static String get mobClose => _en ? 'Close' : 'Закрыть';
  static String get mobOpen => _en ? 'Open' : 'Открыть';
  static String get mobConfirm => _en ? 'Confirm' : 'Подтвердить';
  static String get mobOk => 'OK';
  static String get mobAppName => 'csqttr';
  static String get mobAuthorAmurcanovDesc => _en
      ? 'Creator and developer of the original csqtt project.'
      : 'Создатель и разработчик оригинального проекта csqtt.';
  static String get mobAuthorLuminescqDesc => _en
      ? 'Author of csqttr client and UI designer.'
      : 'Автор клиента и дизайна csqttr.';
  static String get mobAuthorCsqttrDevDesc => _en
      ? 'Community member and csqttr developer.'
      : 'Участник сообщества и один из разработчиков csqttr.';
  static String get mobAuthorCsqttrDesignDesc => _en
      ? 'Community member. Designed the UI for csqttr.'
      : 'Участник сообщества. Рисовал дизайн для приложения csqttr.';
  static String get mobAuthorAfteroidDesc => _en
      ? 'Community member. Founder of the csqttr team.'
      : 'Участник сообщества. Создатель команды csqttr.';

  // --- Новые фичи (Afteroid/csqttr + PR #14 CSQTT 2.6) ---
  static String get mobProviderTitle =>
      _en ? 'TURN Provider' : 'Провайдер TURN';
  static String get mobProviderVkCalls => _en ? 'VK Calls' : 'VK Звонки';
  static String get mobProviderVkWorkspace => 'VK Workspace';
  static String get mobProviderDion => _en ? 'Dion' : 'Дион';
  static String get mobProviderMax => 'MAX';

  static String get mobTurnTransport =>
      _en ? 'TURN Transport' : 'Транспорт TURN';
  static String get mobTurnTransportUdp => 'UDP';
  static String get mobTurnTransportTcpTls => 'TCP / TLS';

  static String get mobGoobyTitle => 'Gooby';
  static String get mobGoobySubtitle => _en
      ? 'Built-in DPI bypass for TURN TCP/TLS'
      : 'Встроенный обход DPI для TURN TCP/TLS';
  static String get mobGoobyStrategy =>
      _en ? 'Gooby Strategy' : 'Стратегия Gooby';
  static String get mobGoobyStrategyCurrent => _en ? 'Current' : 'Текущая';
  static String get mobGoobyStrategyGentle => _en ? 'Gentle' : 'Мягкая';
  static String get mobGoobyStrategyExtended =>
      _en ? 'Extended' : 'Расширенная';

  static String get mobTurnSubnetsTitle =>
      _en ? 'TURN Subnets' : 'Подсети TURN';
  static String get mobTurnSubnetsAuto =>
      _en ? 'Auto (default)' : 'Авто (по умолчанию)';
  static String get mobTurnSubnetsPing => _en ? 'Check RTT' : 'Замерить пинг';
  static String get mobTurnSubnetsCustom => _en ? 'Custom IPs' : 'Свои IP';
  static String get mobTurnSubnetsLimitAll => _en ? 'All' : 'Все';

  static String get mobWebTurnSignedIn => _en ? 'Signed in' : 'Вход выполнен';
  static String get mobWebTurnNotSignedIn =>
      _en ? 'Not signed in' : 'Не выполнен вход';
  static String get mobWebTurnSignIn => _en ? 'Sign in' : 'Войти';
  static String get mobWebTurnSignOut => _en ? 'Sign out' : 'Выйти';
  static String mobErrWebTurnPrepare(String provider, Object e) => _en
      ? '$provider preparation failed: $e'
      : 'Ошибка подготовки $provider: $e';

  static String get mobWifiAutoPauseTitle =>
      _en ? 'Wi-Fi Auto-pause' : 'Автопауза Wi-Fi';
  static String get mobWifiModeAll => _en ? 'On any Wi-Fi' : 'На любом Wi-Fi';
  static String get mobWifiModeBlacklist =>
      _en ? 'Selected networks only' : 'Только в выбранных сетях';
  static String get mobWifiModeWhitelist =>
      _en ? 'All except selected' : 'Во всех, кроме выбранных';
  static String get mobWifiSavedNetworks =>
      _en ? 'Saved networks' : 'Сохранённые сети';
  static String mobWifiPausedBanner(String? ssid) => ssid != null
      ? (_en ? 'Auto-paused · $ssid' : 'Автопауза · $ssid')
      : (_en ? 'Auto-paused · Wi-Fi' : 'Автопауза · Wi-Fi');
  static String get mobWifiPausedLog => _en
      ? '[WIFI] Tunnel paused by Wi-Fi rule'
      : '[WIFI] Туннель на паузе по правилу Wi-Fi';
  static String get mobWifiResumedLog => _en
      ? '[WIFI] Tunnel resumed after leaving Wi-Fi'
      : '[WIFI] Туннель возобновлён после ухода с Wi-Fi';

  static String get mobVpnDnsTitle => _en ? 'VPN DNS' : 'DNS туннеля';
  static String get mobVpnDnsDefault => _en ? 'Server default' : 'По умолчанию';
  static String get mobVpnDnsCloudflare => 'Cloudflare (1.1.1.1)';
  static String get mobVpnDnsGoogle => 'Google (8.8.8.8)';
  static String get mobVpnDnsQuad9 => 'Quad9 (9.9.9.9)';
  static String get mobVpnDnsCustom => _en ? 'Custom' : 'Свой DNS';
  static String get mobVpnDnsCustomTitle =>
      _en ? 'Custom tunnel DNS' : 'Свой DNS туннеля';
  static String get mobVpnDnsCustomSub => _en
      ? 'Enter 1 to 4 IPv4 DNS addresses separated by commas'
      : 'Укажите от 1 до 4 IPv4-адресов DNS через запятую';
  static String get mobVpnDnsCustomHint => '1.1.1.1, 8.8.8.8';
  static String get mobVpnDnsCustomInvalid => _en
      ? 'Enter valid IPv4 addresses (e.g. 1.1.1.1 or 1.1.1.1, 8.8.8.8)'
      : 'Введите корректные IPv4-адреса (например: 1.1.1.1 или 1.1.1.1, 8.8.8.8)';
  static String get mobVpnDnsAddressTitle =>
      _en ? 'Custom DNS address' : 'Адрес своего DNS';
  static String get mobVpnDnsAddressEmpty => _en ? 'Not set' : 'Не задан';

  static String get mobBatterySaverTitle =>
      _en ? 'Battery saver' : 'Экономия батареи';
  static String get mobBatterySaverSubtitle => _en
      ? 'Disable CPU wake lock while connected'
      : 'Отключить удержание CPU при работе туннеля';

  static String get mobDiagnosticsTitle =>
      _en ? 'Stream & traffic diagnostics' : 'Диагностика потоков и трафика';

  static String get mobResourcesTitle => _en ? 'Resources' : 'Замер ресурсов';
  static String get mobTrafficUnitB => _en ? 'B' : 'Б';
  static String get mobTrafficUnitKb => _en ? 'KB' : 'КБ';
  static String get mobTrafficUnitMb => _en ? 'MB' : 'МБ';
  static String get mobTrafficUnitGb => _en ? 'GB' : 'ГБ';
  static String get mobTrafficUnitTb => _en ? 'TB' : 'ТБ';
  static String get mobTrafficPerSec => _en ? '/s' : '/с';
  static String mobTrafficTotal(String rx, String tx) =>
      _en ? 'Received $rx · Sent $tx' : 'Принято $rx · Отправлено $tx';

  static String mobStreamDiagFormat(
    int worker,
    String stamp,
    int attempt,
    String turn,
    String transport,
    String stage,
    String status,
    int elapsedMs,
    String reason,
  ) {
    final base = _en
        ? '[STREAM #$worker] $stamp · Attempt ID: $attempt\nTURN=$turn · $transport\n$stage: $status · $elapsedMs ms'
        : '[ПОТОК #$worker] $stamp · ID подключения: $attempt\nTURN=$turn · $transport\n$stage: $status · $elapsedMs мс';
    return reason.isEmpty ? base : '$base\n$reason';
  }

  static String mobTrafficDiagFormat({
    required String stamp,
    required int ms,
    required int active,
    required String upMbps,
    required String downMbps,
    required int dispatchBytes,
    required int udpSocketBytes,
    required int udpSocketPackets,
    required int relayBytes,
    required int relayPackets,
    required int turnQueueFull,
    required int turnQueueWaitUs,
    required int udpWouldBlock,
    required int udpWaitUs,
    required int turnQueueWaitMaxUs,
    required int udpWaitMaxUs,
    required int noWorkerDrops,
    required int wrapDrops,
    required int fragmentPoolDrops,
    required int turnEnqueueErrors,
    required int udpSendDrops,
    required int udpClosingDrops,
    required int turnClosingDrops,
    required int relayQueueDrops,
    required int relayPoolDrops,
    required int authDrops,
    required int replayDrops,
    required int nonRtpDrops,
    required int nonIpDrops,
    required int downlinkQueueDrops,
    required int tunWriteDrops,
    required int tunWouldBlock,
    required int tunTransientErrors,
  }) {
    if (_en) {
      return '[TRAFFIC] $stamp · window $ms ms · streams $active\n'
          'Apps ↑$upMbps ↓$downMbps Mbps; dispatched $dispatchBytes B\n'
          'UDP → socket: $udpSocketBytes B / $udpSocketPackets pkts; relay → client: $relayBytes B / $relayPackets pkts\n'
          'TURN queue: full $turnQueueFull, wait $turnQueueWaitUs us; socket WouldBlock $udpWouldBlock, wait $udpWaitUs us\n'
          'Max wait: queue $turnQueueWaitMaxUs / socket $udpWaitMaxUs us\n'
          'Local drops: no-worker $noWorkerDrops; wrap $wrapDrops; frag/pool $fragmentPoolDrops; TURN enqueue $turnEnqueueErrors; UDP send $udpSendDrops; closing UDP/queue $udpClosingDrops/$turnClosingDrops\n'
          'Inbound: relay queue $relayQueueDrops; pool $relayPoolDrops; auth $authDrops; replay $replayDrops; non-RTP/IP $nonRtpDrops/$nonIpDrops\n'
          'To apps: evicted $downlinkQueueDrops; TUN drops $tunWriteDrops, WouldBlock $tunWouldBlock, transient $tunTransientErrors';
    }
    return '[ПЕРЕДАЧА] $stamp · окно $ms мс · потоков $active\n'
        'Приложения ↑$upMbps ↓$downMbps Мбит/с; в туннель $dispatchBytes Б\n'
        'UDP → сокет: $udpSocketBytes Б / $udpSocketPackets пак.; relay → клиент: $relayBytes Б / $relayPackets пак.\n'
        'Очередь TURN: полна $turnQueueFull, ожидание $turnQueueWaitUs мкс; сокет WouldBlock $udpWouldBlock, ожидание $udpWaitUs мкс\n'
        'Макс. ожидание за подключение: очередь $turnQueueWaitMaxUs / сокет $udpWaitMaxUs мкс\n'
        'Локальные сбросы: нет потока $noWorkerDrops; wrap $wrapDrops; фрагменты/буферы $fragmentPoolDrops; передача в TURN $turnEnqueueErrors; UDP send $udpSendDrops; закрытие UDP/очереди $udpClosingDrops/$turnClosingDrops\n'
        'Приём: очередь relay $relayQueueDrops; буферы $relayPoolDrops; auth $authDrops; replay $replayDrops; не RTP/IP $nonRtpDrops/$nonIpDrops\n'
        'В приложения: вытеснения $downlinkQueueDrops; TUN сбросы $tunWriteDrops, WouldBlock $tunWouldBlock, временные ошибки $tunTransientErrors';
  }

  static String mobServerNotice(String text) =>
      _en ? '[SERVER NOTICE] $text' : '[УВЕДОМЛЕНИЕ СЕРВЕРА] $text';

  static String get mobTunnelPingFailed =>
      _en ? 'Failed to probe tunnel' : 'Не удалось проверить туннель';
  static String mobTunnelPingOk(int ms) => '$ms ms';

  // --- Перенос UI v2 из mobile/ ---
  static String get mobVersionSheetTitle =>
      _en ? 'Installed' : 'У вас установлена';
  static String get mobWhatsNewIn => _en ? "What's new in" : 'Что нового в';
  static List<String> get mobChangelogItems => _en
      ? const [
          'Complete V2 UI: bottom-sheet editors, rotating version badge, and stepped power slider.',
          'CSQTT 2.6 protocol support, additional TURN providers (VK Workspace, Dion, MAX), and built-in Gooby DPI bypass.',
          'TURN subnet selector with RTT probe, Wi-Fi auto-pause rules, DNS & battery saver, and resource monitor.',
        ]
      : const [
          'Полный V2 интерфейс: нижние шторки, вращающийся бейдж версии и пошаговый слайдер мощности.',
          'Поддержка протокола CSQTT 2.6, новые провайдеры TURN (VK Workspace, Dion, MAX) и встроенный обход Gooby.',
          'Выбор TURN подсетей с замером пинга, автопауза на Wi-Fi, настройки DNS, экономии батареи и замер ресурсов.',
        ];

  static String get mobAddManuallySub => _en
      ? 'Configure connection parameters'
      : 'Настроить параметры подключения';
  static String get mobAddFromClipboardSub =>
      _en ? 'Import csqtt:// link' : 'Импорт ссылки csqtt://';
  static String get mobAddSubscriptionSub =>
      _en ? 'Load list from URL' : 'Загрузить список по ссылке';
  static String mobSubsNodesCount(int n) => _en ? 'Nodes: $n' : 'Узлов: $n';

  static String get mobNewProfileTitle => _en ? 'New profile' : 'Новый профиль';
  static String get mobEditProfileTitle => _en ? 'Editing' : 'Редактирование';
  static String get mobEditProfileSubtitle =>
      _en ? 'Fill in connection parameters' : 'Заполните параметры подключения';
  static String get mobEditProfileOwnerSub =>
      _en ? 'Owner profile' : 'Профиль владельца';
  static String get mobEditProfileSubNode =>
      _en ? 'Subscription node' : 'Узел подписки';
  static String get mobShowPassword =>
      _en ? 'Show password' : 'Показать пароль';
  static String get mobHidePassword => _en ? 'Hide password' : 'Скрыть пароль';
  static String get mobDeleteProfile =>
      _en ? 'Delete profile' : 'Удалить профиль';
  static String get mobDeleteProfileConfirmTitle =>
      _en ? 'Delete profile?' : 'Удалить профиль?';
  static String mobDeleteProfileConfirmBody(String name) => _en
      ? 'Configuration for "$name" will be deleted.'
      : 'Конфигурация профиля «$name» будет удалена.';
  static String get mobPowerInfoTitle =>
      _en ? 'Stream settings' : 'Настройка потоков';
  static String get mobPowerInfoBody => _en
      ? '• Each TURN stream provides ~2 Mbps throughput.\n'
            '• Choose stream count based on your internet speed:\n'
            '  — 10 streams: for 20 Mbps\n'
            '  — 20 streams: for 40 Mbps\n'
            '  — 30 streams: for 60 Mbps\n'
            '  — 50 streams: for 100 Mbps'
      : '• Каждый поток TURN имеет пропускную способность около 2 Мбит/с.\n'
            '• Рекомендуется выбирать количество потоков исходя из скорости интернета:\n'
            '  — 10 потоков: для 20 Мбит/с\n'
            '  — 20 потоков: для 40 Мбит/с\n'
            '  — 30 потоков: для 60 Мбит/с\n'
            '  — 50 потоков: для 100 Мбит/с';
  static String get mobGotIt => _en ? 'Got it' : 'Понятно';

  static String get mobThemeTitle => _en ? 'Theme' : 'Тема оформления';
  static String get mobThemeSystem => _en ? 'System' : 'Системная';
  static String get mobThemeDark => _en ? 'Dark' : 'Тёмная';
  static String get mobThemeLight => _en ? 'Light' : 'Светлая';
  static String get mobLoggingTitle => _en ? 'Logs' : 'Логи';
  static String get mobHashModeTitle => _en ? 'Hash mode' : 'Режим хешей';
  static String get mobConfigureAction => _en ? 'Configure' : 'Настроить';
  static String get mobCheckAction => _en ? 'Check' : 'Проверить';
  static String get mobPasteAction => _en ? 'Paste' : 'Вставить';
  static String get mobClearAction => _en ? 'Clear' : 'Очистить';
  static String get mobDoneAction => _en ? 'Done' : 'Готово';
  static String get mobOpenAction => _en ? 'Open' : 'Открыть';

  static String get mobWorkModeInfoBody => _en
      ? '• Captcha — legacy method of obtaining credentials, not recommended for regular use.\n\n'
            '• Calls — guest mode via VK Calls, usually requires no captcha (up to 100 streams).\n\n'
            '• Auto VK — uses an authorized VK account via get_conversation_params.'
      : '• Капча — старый метод получения credentials, не советуется к штатному использованию.\n\n'
            '• Звонки — гостевой режим через VK Calls, почти всегда не требует капчи (до 100 потоков).\n\n'
            '• Авто ВК — получение credentials через get_conversation_params с авторизованным аккаунтом ВК.';
  static String get mobHashModeInfoBody => _en
      ? '• Manual — manually pasted VK call links or hashes (up to 6).\n\n'
            '• Auto API — uses your VK token to create calls via calls.start and cleans them up on disconnect.\n\n'
            '• Auto VK — uses browser API chain with an authorized VK account.'
      : '• Ручной — вы сами создаёте звонки в VK и вставляете хеши (до 6 штук).\n\n'
            '• Авто API — использует VK токен для создания звонков через calls.start и завершает их при отключении.\n\n'
            '• Авто ВК — использует браузерную цепочку API с авторизованным аккаунтом ВК.';
  static String get mobExtraThreadsInfoBody => _en
      ? '• Raises maximum stream count from 50 to 100.\n'
            '• Values scale in steps of 10 streams.\n'
            '• Disabled in Auto VK mode.'
      : '• Повышает максимальное количество потоков с 50 до 100.\n'
            '• Значения выбираются кратно 10 потокам.\n'
            '• В режиме «Авто ВК» функция недоступна.';
  static String get mobTurnTransportInfoBody => _en
      ? 'UDP is the default and recommended transport: lowest latency and best throughput.\n\n'
            'TCP / TLS is useful when your ISP blocks or throttles UDP traffic. TCP is only used between your device and TURN; TURN to VPS always uses UDP.'
      : 'UDP — основной и рекомендуемый путь до TURN: наименьшая задержка и лучшая стабильность.\n\n'
            'TCP / TLS нужен, если оператор режет UDP. TCP действует только между устройством и TURN; между TURN и VPS всегда идёт UDP.';
  static String get mobWifiAutoPauseInfoBody => _en
      ? 'Automatically pauses the tunnel when connected to Wi-Fi (or only selected Wi-Fi networks) and resumes when leaving.'
      : 'Автоматически ставит туннель на паузу при подключении к Wi-Fi (или только к выбранным сетям) и возобновляет при уходе с Wi-Fi.';

  static String get mobTurnSubnetsDesc => _en
      ? 'Select a subnet to distribute streams. If none selected, default addresses from the provider are used.'
      : 'Выберите подсеть для распределения потоков. Если все выключены — используются адреса по умолчанию.';
  static String mobTurnSubnetsPoolCount(int n) {
    if (_en) return '$n servers in pool';
    if (n % 10 == 1 && n % 100 != 11) return '$n сервер в пуле';
    if (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) {
      return '$n сервера в пуле';
    }
    return '$n серверов в пуле';
  }

  static String get mobTurnSubnetsIpLimit =>
      _en ? 'IP count limit' : 'Кол-во используемых IP';
  static String get mobTurnSubnetsCheckPing =>
      _en ? 'Check ping' : 'Проверить пинг';
  static String get mobTurnSubnetsPinging => _en ? 'Pinging...' : 'Пинг...';
  static String get mobTurnSubnetsCustomHint => _en
      ? 'Custom TURN IPs (comma or newline separated)'
      : 'Свои TURN IP (через запятую или с новой строки)';

  static String get mobWifiNetworksPauseTitle =>
      _en ? 'Networks for auto-pause' : 'Сети для паузы';
  static String get mobWifiNetworksDialogTitle =>
      _en ? 'Auto-pause Wi-Fi networks' : 'Сети для автопаузы';
  static String get mobWifiNetworksDialogSub => _en
      ? 'Pause rule by Wi-Fi network name'
      : 'Управление автопаузой по имени Wi-Fi';
  static String get mobWifiModeLabel => _en ? 'Rule mode' : 'Режим правила';
  static String get mobWifiAllLabel => _en ? 'All Wi-Fi' : 'Все Wi-Fi';
  static String get mobWifiCurrentNetwork =>
      _en ? 'Current network' : 'Текущая сеть';
  static String get mobWifiNoConnection =>
      _en ? 'Not connected' : 'Нет подключения';
  static String get mobWifiNeedLocation =>
      _en ? 'Location permission required' : 'Нужен доступ к геоданным';
  static String get mobWifiAllowLocation => _en ? 'Allow' : 'Разрешить';
  static String get mobWifiLocationHint => _en
      ? 'Android hides the Wi-Fi name without fine location permission. You can also enter the SSID manually below.'
      : 'Android скрывает имя Wi-Fi сети без разрешения на местоположение. Сеть можно добавить вручную ниже.';
  static String get mobWifiAddBtn => _en ? 'Add' : 'Добавить';
  static String get mobWifiAdded => _en ? 'Added' : 'Добавлена';
  static String get mobWifiSsidPlaceholder =>
      _en ? 'Network name (SSID)' : 'Имя сети (SSID)';
  static String get mobWifiAddNetwork => _en ? 'Add network' : 'Добавить сеть';

  static String get mobRoutingImportExportTitle =>
      _en ? 'Import & export rules' : 'Импорт и экспорт правил';
  static String get mobRoutingImportExportSub => _en
      ? 'Backup and transfer routing settings'
      : 'Резервное копирование и перенос настроек';
  static String get mobRoutingExcludeRuApps =>
      _en ? 'Exclude RU apps' : 'Исключить RU приложения';
  static String mobRoutingExcludeRuAppsCount(int n) =>
      _en ? 'All $n apps excluded' : 'Все $n приложений в исключениях';
  static String get mobRoutingExcludeRuAppsSub => _en
      ? 'Bypass tunnel for Yandex, Sber, Ozon and others'
      : 'Обход туннеля для Яндекса, Сбера, Ozon и других';
  static String get mobRoutingSystemShown => _en ? 'System' : 'Системные';
  static String get mobRoutingSystemHidden =>
      _en ? 'No system' : 'Без системных';
  static String get mobRoutingSelectAllApps =>
      _en ? 'Select all' : 'Выбрать все';
  static String get mobRoutingClearAllApps => _en ? 'Clear all' : 'Снять все';
  static String mobRoutingSelectedInTunnel(int n) =>
      _en ? 'Selected: $n (in tunnel)' : 'Выбрано: $n (в туннеле)';
  static String mobRoutingSelectedExcluded(int n) =>
      _en ? 'Selected: $n (excluded)' : 'Выбрано: $n (исключено)';
  static String get mobRoutingReadyRuDomains =>
      _en ? 'Built-in RU domains list' : 'Готовый список RU доменов';
  static String mobRoutingRuTemplateBadge(int n) =>
      _en ? 'RU template: $n domains' : 'RU-шаблон: $n доменов';
  static String mobRoutingParsedCount(int n) =>
      _en ? 'Recognized: $n' : 'Распознано: $n';
  static String get mobRoutingDomainsExample => _en
      ? 'Enter domains by line, comma or space:\nyandex.ru, mail.ru\nkinopoisk.ru'
      : 'Введите домены списком, через запятую или пробел:\nyandex.ru, mail.ru\nkinopoisk.ru';
  static String get mobRoutingIpsExample =>
      '1.2.3.4/32\n1.2.3.4\n1.2.3.4-1.2.3.255';
  static String get mobRoutingTransferTitle =>
      _en ? 'Rules transfer' : 'Перенос правил';
  static String get mobRoutingTransferApps => _en ? 'Apps' : 'Приложения';
  static String get mobRoutingTransferDomains => _en ? 'Domains' : 'Домены';
  static String get mobRoutingTransferIps =>
      _en ? 'IP & subnets' : 'IP и подсети';
  static String get mobRoutingExportClipboard =>
      _en ? 'Export to clipboard' : 'Экспорт в буфер';
  static String get mobRoutingImportClipboard =>
      _en ? 'Import from clipboard' : 'Импорт из буфера';
  static String get mobRoutingExported => _en
      ? 'Rules exported to clipboard'
      : 'Правила экспортированы в буфер обмена';
  static String get mobRoutingImported => _en
      ? 'Rules imported from clipboard'
      : 'Правила импортированы из буфера обмена';
  static String get mobRoutingImportInvalid => _en
      ? 'Invalid JSON rules in clipboard'
      : 'Некорректный JSON правил в буфере';
  static String get mobRoutingPickOneSection =>
      _en ? 'Select at least one section' : 'Выберите хотя бы один пункт';

  static String get mobImportExportTitle =>
      _en ? 'Import & export' : 'Импорт и экспорт';
  static String get mobImportExportSub => _en
      ? 'Export or import settings and profiles via clipboard'
      : 'Перенос настроек, правил и профилей через буфер обмена';
  static String get mobExportTab => _en ? 'Export' : 'Экспорт';
  static String get mobImportTab => _en ? 'Import' : 'Импорт';
  static String get mobImportExportProfiles =>
      _en ? 'Profiles & hashes' : 'Профили и хеши';
  static String get mobImportExportRouting =>
      _en ? 'Routing rules' : 'Маршрутизация и списки';
  static String get mobImportExportAppSettings =>
      _en ? 'App settings' : 'Общие настройки приложения';
  static String get mobImportExportCopied =>
      _en ? 'Config copied to clipboard' : 'Конфиг скопирован в буфер';
  static String get mobImportExportSuccess =>
      _en ? 'Config imported' : 'Конфигурация успешно импортирована';
  static String get mobImportExportBadJson => _en
      ? 'Invalid configuration JSON'
      : 'Ошибка импорта: неверный формат JSON';
  static String get mobCopyToClipboard =>
      _en ? 'Copy to clipboard' : 'Копировать в буфер';
  static String get mobImportFromClipboard =>
      _en ? 'From clipboard' : 'Из буфера';

  static String get mobAuthorCsqttrTitle => _en ? 'CSQTTR Core' : 'Ядро CSQTTR';
  static String get mobAuthorCsqttrDesc => _en
      ? 'Core updates above 2.5.0 come from Afteroid/csqttr: mobile fork with extended transport and provider support.'
      : 'Обновления ядра выше 2.5.0 — репозиторий Afteroid/csqttr: форк ядра с расширенной поддержкой транспортов и провайдеров.';

  static String get mobVkAccountsTitle =>
      _en ? 'Saved VK accounts' : 'Сохранённые аккаунты VK';
  static String mobVkAccountLabel(String id) => 'VK ID $id';
  static String get mobVkAccountActive => _en ? 'Active' : 'Активен';
  static String get mobVkAccountSwitch => _en ? 'Use' : 'Выбрать';
  static String get mobVkAddAccount =>
      _en ? 'Add VK account' : 'Добавить аккаунт VK';

  static String get mobResourcesCpu => 'CPU';
  static String get mobResourcesRam => 'RAM';
  static String get mobResourcesSpeed => _en ? 'Speed' : 'Скорость';
  static String get mobResourcesStreams => _en ? 'Streams' : 'Потоки';
  static String get mobResourcesBreakdown =>
      _en ? 'Memory breakdown (PSS)' : 'Разбивка памяти (PSS)';
  static String get mobDionCloseConf =>
      _en ? 'Close Dion conference' : 'Закрыть конференцию Dion';
  static String get mobWebTurnRelogin => _en ? 'Switch' : 'Сменить';
  static String mobMaxBoundGroup(String groupId) =>
      _en ? 'Chat: $groupId' : 'Чат: $groupId';
  static String get mobProviderInfoBody => _en
      ? '• VK Calls — default mode via VK calls (supports auto hashes, VK Auth, or manual hashes).\n'
            '• VK Workspace — guest TURN via VK Teams without VK login or hashes.\n'
            '• Dion — uses your Dion account and conference TURN servers (ignores VK TURN subnets).\n'
            '• MAX — uses web.max.ru; after signing in, open any chat/group so the client can bind it.'
      : '• VK Звонки — основной режим через звонки VK (поддерживает автохеши, Авто ВК и ручные хеши).\n'
            '• VK Workspace — гостевой TURN через VK Teams без аккаунта и хешей.\n'
            '• Дион — использует аккаунт Диона и серверы конференции (подсети TURN VK игнорируются).\n'
            '• MAX — после входа в web.max.ru нужно открыть любой чат или группу для привязки.';
  static String mobWebTurnAuthNeeded(String providerLabel) => _en
      ? '$providerLabel: sign in via Settings before connecting'
      : '$providerLabel: выполните вход перед подключением';
  static String get mobVkAuthNeededBanner => _en
      ? 'VK account sign-in is required for the selected mode'
      : 'Для выбранного режима требуется вход в аккаунт VK';
  static String mobLogWebTurnRefreshed(String provider) => _en
      ? '[TURN] Refreshed $provider session credentials'
      : '[TURN] Учётные данные $provider обновлены';
  static String mobLogWebTurnRefreshFailed(String provider, Object e) => _en
      ? '[TURN] Failed to refresh $provider credentials: $e'
      : '[TURN] Не удалось обновить данные $provider: $e';

  // --- Деплой / Серверы ---
  static String get mobTabDeploy => _en ? 'Deploy' : 'Деплой';
  static String get mobDeployTopTitle => _en ? 'Server' : 'Сервер';
  static String get mobDeployLoginDataSection =>
      _en ? 'Login credentials' : 'Данные входа';
  static String get mobDeployManageSection => _en ? 'Management' : 'Управление';
  static String get mobDeployMediaTitle =>
      _en ? 'Server cover' : 'Обложка сервера';
  static String get mobDeployMediaSub => _en
      ? 'Image, GIF or looping video'
      : 'Изображение, GIF или зацикленное видео';
  static String get mobDeployMediaPick =>
      _en ? 'Choose photo or video' : 'Выбрать фото или видео';
  static String get mobDeployMediaRemove =>
      _en ? 'Reset to icon' : 'Убрать обложку';
  static String get mobDeployMediaError => _en
      ? 'Failed to load selected file'
      : 'Не удалось загрузить выбранный файл';
  static String get mobDeployCredsSummaryEmpty => _en
      ? 'Tap to enter SSH credentials'
      : 'Нажмите, чтобы указать данные SSH';
  static String get mobDeployConnectAction =>
      _en ? 'Connect to server' : 'Подключиться к серверу';
  static String get mobDeployConnectSub => _en
      ? 'Select profile and start tunnel'
      : 'Выбрать профиль и запустить туннель';
  static String get mobDeployConnectNeedPass => _en
      ? 'Set tunnel password in Auth settings first'
      : 'Сначала задайте пароль туннеля в «Авторизации»';
  static String get mobDeployConnectedSwitched => _en
      ? 'Profile selected — starting tunnel'
      : 'Профиль выбран — запускаем туннель';
  static String get mobDeployProfileActivated => _en
      ? 'Linked client profile activated'
      : 'Привязанный профиль активирован';
  static String get mobDeployShareLinkTitle =>
      _en ? 'Share csqtt:// link' : 'Поделиться ссылкой csqtt://';
  static String get mobDeployShareLinkSub => _en
      ? 'Copy connection link with power limit'
      : 'Скопировать ссылку подключения с лимитом потоков';
  static String get mobDeployShareEncrypted =>
      _en ? 'Encrypted link' : 'Зашифрованная ссылка';
  static String get mobDeployCopyLinkAction =>
      _en ? 'Copy link' : 'Скопировать ссылку';
  static String get mobDeployServiceStart => _en ? 'Start' : 'Запустить';
  static String get mobDeployServiceStop => _en ? 'Stop' : 'Остановить';
  static String get mobDeployServiceRestartShort => _en ? 'Restart' : 'Рестарт';
  static String get mobDeployArchLabel => _en ? 'Arch' : 'Архитектура';
  static String get mobDeployPingLabel => _en ? 'Ping' : 'Пинг';
  static String get mobDeployCpuLabel => _en ? 'CPU load' : 'Нагрузка CPU';
  static String get mobDeployRamLabel => _en ? 'RAM' : 'Память RAM';
  static String get mobDeployDiskLabel =>
      _en ? 'Disk free' : 'Свободно на диске';
  static String get mobDeployUptimeLabel => _en ? 'Uptime' : 'Аптайм';
  static String get mobDeployTrafficLabel => _en ? 'Traffic' : 'Трафик VPS';
  static String get mobDeployTlsLabel => _en ? 'TLS cert' : 'TLS-сертификат';
  static String get mobDeployDiskShort => _en ? 'Disk' : 'Диск';
  static String get mobDeployDiskFreeShort => _en ? 'free' : 'своб.';
  static String get mobDeployTlsPrefix => _en ? 'TLS' : 'TLS';
  static String mobDeployFormatTlsDate(DateTime dt) {
    const monthsEn = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const monthsRu = [
      'янв',
      'фев',
      'мар',
      'апр',
      'май',
      'июн',
      'июл',
      'авг',
      'сен',
      'окт',
      'ноя',
      'дек',
    ];
    final m = _en ? monthsEn[dt.month - 1] : monthsRu[dt.month - 1];
    return _en ? '$m ${dt.day}, ${dt.year}' : '${dt.day} $m ${dt.year}';
  }

  static String mobDeployDaysLeft(int days) => _en ? '${days}d' : '$days дн.';
  static String get mobDeployTlsExpired => _en ? 'expired' : 'истёк';
  static String get mobDeployLogsTitle => _en ? 'VPS logs' : 'Логи сервера';
  static String get mobDeployLogsSub => _en
      ? 'View journalctl / Docker / install logs'
      : 'Просмотр логов службы и установки';
  static String get mobDeployLogsTabService => _en ? 'Service' : 'Служба';
  static String get mobDeployLogsTabInstall => _en ? 'Install' : 'Установка';
  static String get mobDeployLogsEmpty => _en ? 'No log output' : 'Логи пусты';
  static String get mobDeployPortsCheckTitle =>
      _en ? 'Check ports' : 'Проверка портов';
  static String get mobDeployPortsCheckSub => _en
      ? 'Check Peer, Web, HTTP ports and firewall'
      : 'Проверить порты Peer, Web, 80 и фаервол';
  static String get mobDeployPortFree => _en ? 'Free' : 'Свободен';
  static String mobDeployPortBusy(String holder) => _en
      ? 'Busy${holder.isNotEmpty ? ': $holder' : ''}'
      : 'Занят${holder.isNotEmpty ? ': $holder' : ''}';
  static String get mobDeployFirewallLabel => _en ? 'Firewall' : 'Фаервол';
  static String get mobDeployPortsRuntimeTitle =>
      _en ? 'Ports & runtime' : 'Порты и режим работы';
  static String mobDeployPortsRuntimeSub(int peer, int web, bool docker) => _en
      ? 'Peer $peer · Web $web · ${docker ? 'Docker' : 'systemd'}'
      : 'Peer $peer · Web $web · ${docker ? 'Docker' : 'systemd'}';
  static String get mobDeploySecretsMenuTitle =>
      _en ? 'Passwords & panel' : 'Пароли и веб-панель';
  static String get mobDeploySecretsMenuSub => _en
      ? 'Tunnel password and web panel credentials'
      : 'Пароль туннеля и вход в веб-панель';
  static String get mobDeployRenewTlsTitle =>
      _en ? 'Renew TLS certificate' : 'Обновить TLS-сертификат';
  static String get mobDeployRenewTlsSub => _en
      ? 'Run Let’s Encrypt check on VPS'
      : 'Запустить проверку/продление Let’s Encrypt';
  static String get mobDeployBackupExportTitle =>
      _en ? 'Export VPS backup' : 'Экспорт бэкапа VPS';
  static String get mobDeployBackupExportSub => _en
      ? 'Save /etc/csqtt archive to device'
      : 'Сохранить архив /etc/csqtt на телефон';
  static String get mobDeployBackupSaved =>
      _en ? 'Backup saved' : 'Бэкап сохранён';
  static String get mobDeployBackupFailed =>
      _en ? 'Failed to export backup' : 'Не удалось создать бэкап';
  static String get mobDeployBackupRestoreTitle =>
      _en ? 'Restore from backup' : 'Восстановить из бэкапа';
  static String get mobDeployBackupRestoreSub => _en
      ? 'Upload .tar.gz archive back to VPS'
      : 'Загрузить .tar.gz архив обратно на сервер';
  static String get mobDeployBackupRestoreConfirm => _en
      ? 'Archive contents will overwrite /etc/csqtt on the server and restart the service.'
      : 'Содержимое архива перезапишет /etc/csqtt на сервере и перезапустит службу.';
  static String get mobDeployResetHostKeyTitle =>
      _en ? 'Reset SSH host key' : 'Сбросить отпечаток SSH';
  static String get mobDeployResetHostKeySub => _en
      ? 'Clear saved TOFU fingerprint after OS reinstall'
      : 'Очистить сохранённый ключ хоста после переустановки ОС';
  static String get mobDeployResetHostKeyToast => _en
      ? 'Saved SSH host fingerprint cleared'
      : 'Отпечаток SSH-ключа хоста сброшен';
  static String get mobDeployDefaultServerName =>
      _en ? 'csqttr Server' : 'Сервер csqttr';
  static String get mobDeployNoServersTitle =>
      _en ? 'No server added' : 'Сервер не добавлен';
  static String get mobDeployNoServersSub => _en
      ? 'Add VPS details to deploy and manage'
      : 'Добавьте данные VPS для деплоя и управления';
  static String get mobDeployAddServer =>
      _en ? 'Add server' : 'Добавить сервер';
  static String get mobDeployAddServerSub =>
      _en ? 'New server and profile' : 'Новый сервер и профиль';
  static String get mobDeployCurrentBadge => _en ? 'current' : 'текущий';
  static String get mobDeployIpNotSet => _en ? 'IP not set' : 'IP не указан';
  static String get mobDeployStatusDeployed => _en ? 'Deployed' : 'Развёрнут';
  static String get mobDeployStatusNotDeployed =>
      _en ? 'Not deployed' : 'Не развёрнут';
  static String get mobDeployWebPanel => _en ? 'Web panel' : 'Веб-панель';
  static String get mobDeployPanelUnavailable =>
      _en ? 'Panel unavailable' : 'Панель недоступна';
  static String get mobDeploySshPolling => _en ? 'SSH polling…' : 'Опрос SSH…';
  static String mobDeployConnectFailed(String msg) =>
      _en ? 'Connection failed: $msg' : 'Не удалось подключиться: $msg';
  static String get mobDeployStateTitle => _en ? 'State' : 'Состояние';
  static String get mobDeployUpdateAvailable =>
      _en ? 'update available' : 'доступно обновление';
  static String get mobDeployServiceLabel => _en ? 'Service' : 'Служба';
  static String get mobDeployServiceSystemd =>
      _en ? 'systemd active' : 'systemd активна';
  static String get mobDeployServiceDocker =>
      _en ? 'Docker active' : 'Docker активен';
  static String get mobDeployServiceProcess =>
      _en ? 'process running' : 'процесс запущен';
  static String get mobDeployServiceInactive =>
      _en ? 'not running' : 'не запущена';
  static String get mobDeployVersionLabel => _en ? 'Version' : 'Версия';
  static String get mobDeployVersionUnknown => _en ? 'unknown' : 'неизвестна';
  static String get mobDeployCheckedLabel => _en ? 'Checked' : 'Проверено';
  static String get mobDeployPanelLabel => _en ? 'Panel' : 'Панель';
  static String get mobDeployNotSet => _en ? 'not set' : 'не задана';
  static String get mobDeployBtnDeploying => _en ? 'Deploying…' : 'Деплой…';
  static String get mobDeployBtnPlanning =>
      _en ? 'Analyzing server…' : 'Анализ сервера…';
  static String get mobDeployBtnInspecting => _en ? 'Checking…' : 'Проверка…';
  static String get mobDeployBtnChangingPath =>
      _en ? 'Changing path…' : 'Смена пути…';
  static String get mobDeployBtnInstall => _en ? 'Install' : 'Установить';
  static String mobDeployBtnUpdateTo(String v) =>
      _en ? 'Update to v$v' : 'Обновить до v$v';
  static String get mobDeployBtnUpdate => _en ? 'Update' : 'Обновить';
  static String get mobDeployBtnCheckServer =>
      _en ? 'Check server' : 'Проверка сервера';
  static String get mobDeployMenuCheck =>
      _en ? 'Check server' : 'Проверить сервер';
  static String get mobDeployMenuCheckSub =>
      _en ? 'Refresh status and version' : 'Обновить состояние и версию';
  static String get mobDeployMenuInstallSub => _en
      ? 'Inspect server and install csqttr'
      : 'Проверить сервер и установить csqttr';
  static String get mobDeployMenuUpdateSub => _en
      ? 'Inspect plan and replace binary'
      : 'Проверить план и заменить бинарник';
  static String get mobDeployMenuReinstall =>
      _en ? 'Reinstall' : 'Переустановить';
  static String get mobDeployMenuReinstallSub => _en
      ? 'Wipe database and install fresh'
      : 'Удалить базу и установить заново';
  static String get mobDeployMenuChangePath =>
      _en ? 'Change panel path' : 'Сменить путь панели';
  static String get mobDeployMenuChangePathSub => _en
      ? 'Apply new secret path on server'
      : 'Применить новый путь на сервере';
  static String get mobDeployMenuRestart =>
      _en ? 'Restart service' : 'Перезапустить службу';
  static String get mobDeployMenuRestartSub => _en
      ? 'Restart csqttr daemon on VPS'
      : 'Перезапустить сервис csqttr на VPS';
  static String get mobDeployMenuParams =>
      _en ? 'Server settings' : 'Параметры сервера';
  static String get mobDeployMenuParamsSub => _en
      ? 'Edit name, IP, login or password'
      : 'Изменить название, IP, логин или пароль';
  static String get mobDeployMenuUninstall =>
      _en ? 'Remove csqttr from server' : 'Удалить csqttr с сервера';
  static String get mobDeployMenuUninstallSub => _en
      ? 'Full service uninstall from VPS'
      : 'Полная деинсталляция службы с VPS';
  static String get mobDeployBgNote => _en
      ? 'You can minimize the screen — install runs in background'
      : 'Можно свернуть экран — установка идёт в фоне';
  static String get mobDeployDoneTitle => _en ? 'Done' : 'Готово';
  static String get mobDeployDoneBody => _en
      ? 'Operation completed. Server state updated.'
      : 'Операция завершена. Состояние сервера обновлено.';
  static String get mobDeployCancelledTitle => _en ? 'Cancelled' : 'Отменено';
  static String get mobDeployErrorTitle =>
      _en ? 'Deploy error' : 'Ошибка установки';
  static String get mobDeployIpCopied => _en ? 'IP copied' : 'IP скопирован';
  static String get mobDeployLinkCopied =>
      _en ? 'Link copied' : 'Ссылка скопирована';
  static String get mobDeploySavedToast =>
      _en ? 'Server details saved' : 'Данные сервера сохранены';
  static String get mobDeployDeletedAppToast => _en
      ? 'Server and saved secrets removed from app'
      : 'Сервер и сохранённые секреты удалены из приложения';
  static String get mobDeployDeleteAppTitle =>
      _en ? 'Remove from app?' : 'Удалить из приложения?';
  static String get mobDeployDeleteAppSub =>
      _en ? 'Remove saved server data' : 'Удаление сохранённых данных сервера';
  static String get mobDeployDeleteAppBody => _en
      ? 'Saved IP, login, SSH keys, passwords, ports, and panel path will be removed. The service and files on the server itself will not be affected.'
      : 'Будут удалены сохранённые IP, логин, SSH-ключи, пароли, порты и путь панели. Служба и файлы на самом сервере затронуты не будут.';
  static String get mobDeployChangePathConfirmTitle =>
      _en ? 'Change panel path' : 'Смена пути панели';
  static String get mobDeployChangePathConfirmSub =>
      _en ? 'Restart service on server' : 'Перезапуск службы на сервере';
  static String get mobDeployChangePathConfirmBody => _en
      ? 'The new path will be applied on the server and csqttr will restart. The old panel link will stop working. Continue?'
      : 'Новый путь будет применён на сервере, служба csqttr перезапустится. Старая ссылка на панель перестанет работать. Продолжить?';
  static String get mobDeployChangeAction => _en ? 'Change' : 'Сменить';
  static String get mobDeployStopTunnelToast => _en
      ? 'Stop tunnel before switching server'
      : 'Остановите туннель перед сменой сервера';
  static String get mobDeployErrNoHost =>
      _en ? 'Enter server IP address' : 'Укажите IP-адрес сервера';
  static String get mobDeployErrNoSsh => _en
      ? 'Enter SSH credentials for server'
      : 'Укажите данные SSH для подключения к серверу';
  static String get mobDeployErrBadPorts =>
      _en ? 'Check port numbers (1–65535)' : 'Проверьте правильность портов';
  static String get mobDeployErrPass16 => _en
      ? 'Tunnel password must be exactly 16 characters [0-9A-Za-z]'
      : 'Пароль туннеля должен содержать ровно 16 символов [0-9A-Za-z]';
  static String get mobDeployErrWebCreds => _en
      ? 'Enter web panel login and password'
      : 'Укажите логин и пароль web-панели';
  static String get mobDeployNotDeployedToast =>
      _en ? 'Server is not deployed yet' : 'Сервер ещё не развёрнут';
  static String get mobDeployPanelDownToast => _en
      ? 'Panel unavailable on last check'
      : 'Панель недоступна по последней проверке';
  static String mobDeployCheckFailToast(String msg) => _en
      ? 'Failed to check server: $msg'
      : 'Не удалось проверить сервер: $msg';
  static String mobDeployServerNewerToast(String remote, String local) => _en
      ? 'Server version v$remote is newer than bundled v$local'
      : 'На сервере версия v$remote новее встроенной v$local';
  static String get mobDeployPanelManagedToast => _en
      ? 'This server is managed by swg-panel — reinstall is disabled'
      : 'Этим сервером управляет swg-panel — переустановка недоступна';
  static String get mobDeployNoInstallFoundToast => _en
      ? 'No csqttr installation found on server'
      : 'На сервере не найдена установка csqttr';
  static String get mobDeployForeignBlockedToast => _en
      ? 'Reinstall would stop an external csqtt server on this VPS — stop it first'
      : 'Переустановка остановит сторонний сервер csqtt на этом VPS — сначала остановите его';
  static String get mobDeployUninstalledToast =>
      _en ? 'csqttr removed from server' : 'csqttr успешно удалён с сервера';
  static String get mobDeploySshConfigConnection =>
      _en ? 'Connection' : 'Подключение';
  static String get mobDeployServerNameHint =>
      _en ? 'Server name' : 'Название сервера';
  static String get mobDeployHostHint =>
      _en ? 'IP address or domain' : 'IP-адрес или домен';
  static String get mobDeployLoginHint => _en ? 'Login (root)' : 'Логин (root)';
  static String get mobDeploySshPassHint => _en ? 'SSH password' : 'Пароль SSH';
  static String get mobDeploySshKeySet =>
      _en ? 'SSH key set' : 'SSH ключ задан';
  static String get mobDeploySshKeyPick =>
      _en ? 'Set SSH key' : 'Указать SSH ключ';
  static String get mobDeployAuthBtn => _en ? 'Auth' : 'Авторизация';
  static String get mobDeploySshKeyRequired =>
      _en ? 'Provide SSH key to connect' : 'Укажите SSH-ключ для подключения';
  static String get mobDeploySshKeysMode =>
      _en ? 'SSH keys instead of password' : 'SSH ключи вместо пароля';
  static String mobDeploySshPortHint(int def) =>
      _en ? 'SSH port $def' : 'SSH порт $def';
  static String get mobDeployOptReinstallTitle =>
      _en ? 'Reinstall options' : 'Параметры переустановки';
  static String get mobDeployOptInstallTitle =>
      _en ? 'Install options' : 'Параметры установки';
  static String get mobDeployManualPorts =>
      _en ? 'Manual ports (Peer, Web)' : 'Ручные порты (Peer, Web)';
  static String get mobDeployManualPeerPort =>
      _en ? 'Manual peer port' : 'Ручной порт туннеля';
  static String get mobDeployWebPanelSwitch =>
      _en ? 'Install web panel' : 'Установить веб-панель';
  static String get mobDeployWebPanelDisabledNote => _en
      ? 'Server will run headless without a web panel or TLS port — management stays in this app.'
      : 'Сервер установится без веб-панели, порта 46002 и TLS-сертификата — управление останется в приложении.';
  static String get mobDeployDockerInstall =>
      _en ? 'Install in Docker' : 'Установить в Docker';
  static String get mobDeployAuthReady =>
      _en ? 'Auth configured' : 'Авторизация настроена';
  static String get mobDeployAuthNeeded =>
      _en ? 'Auth required' : 'Нужна авторизация';
  static String get mobDeployEditBtn => _en ? 'Edit' : 'Изменить';
  static String get mobDeploySetupBtn => _en ? 'Configure' : 'Настроить';
  static String mobDeployAuthSummary(bool mainOk, bool webOk) => _en
      ? 'Tunnel password: ${mainOk ? "set" : "missing"} · Web panel: ${webOk ? "set" : "missing"}'
      : 'Пароль туннеля: ${mainOk ? "задан" : "не задан"} · Web-панель: ${webOk ? "задана" : "не задана"}';
  static String mobDeployTunnelOnlySummary(bool mainOk) => _en
      ? 'Tunnel password: ${mainOk ? "set" : "missing"} · Web panel: disabled'
      : 'Пароль туннеля: ${mainOk ? "задан" : "не задан"} · Web-панель: отключена';
  static String get mobDeployReinstallWarn => _en
      ? 'Reinstall will delete the database, config and certificates on the server.'
      : 'Переустановка удалит базу, конфигурацию и сертификаты на сервере.';
  static String get mobDeployPlanTitle => _en ? 'On server' : 'На сервере';
  static String get mobDeployPlanClean => _en
      ? 'csqttr not found — server is clean'
      : 'csqttr не найден — сервер чистый';
  static String get mobDeployPlanFound => _en ? 'Found' : 'Найдено';
  static String get mobDeployPlanActions => _en ? 'Actions' : 'Действия';
  static String get mobDeployPlanEmpty => _en
      ? 'No available actions — see notes above.'
      : 'Нет доступных действий — смотрите заметки выше.';
  static String get mobDeployRemovalTitle =>
      _en ? 'Remove from server' : 'Удаление с сервера';
  static String get mobDeployRemovalNothing => _en
      ? 'No removable csqttr installations found on server.'
      : 'На сервере не найдено установок csqttr, которые можно удалить.';
  static String get mobDeployRemovalWhat =>
      _en ? 'What to remove' : 'Что удалить';
  static String get mobDeploySecretsSub => _en
      ? 'Web panel login/password and tunnel password — Latin letters and digits.'
      : 'Логин и пароль web-панели и пароль туннеля — латиница и цифры.';
  static String get mobDeployTunnelPassLabel =>
      _en ? 'Tunnel connection password' : 'Пароль подключения к туннелю';
  static String get mobDeployTunnelPassHint =>
      _en ? 'Tunnel password (16 chars)' : 'Пароль туннеля (16 символов)';
  static String get mobDeployWebCredsLabel =>
      _en ? 'Web panel credentials' : 'Данные доступа к web панели';
  static String get mobDeployWebLoginHint =>
      _en ? 'Web login (create one)' : 'Логин WEB (придумайте)';
  static String get mobDeployWebPassHint =>
      _en ? 'Web password (create one)' : 'Пароль WEB (придумайте)';
  static String get mobDeployAllowedAlphaNum => _en
      ? 'Allowed: Latin letters and digits only'
      : 'Допустимы только латинские буквы и цифры';
  static String get mobDeployPrefilledFromServer => _en
      ? 'Loaded current credentials from server'
      : 'Подставлены текущие данные с сервера';
  static String get mobDeploySshKeysTitle => _en ? 'SSH Keys' : 'Ключи SSH';
  static String get mobDeploySshKeysDesc => _en
      ? 'A single private key is enough — the app detects the format automatically. Passphrase and OpenSSH certificate are only needed if the key is encrypted or uses a cert.'
      : 'Для входа достаточно одного приватного ключа — приложение само определит его формат. Пароль и сертификат нужны только если ключ зашифрован или используется сертификат OpenSSH.';
  static String get mobDeploySshPrivateKeyLabel =>
      _en ? 'Private SSH key *' : 'Приватный SSH-ключ *';
  static String get mobDeploySshPassphraseLabel => _en
      ? 'Key passphrase (if encrypted)'
      : 'Пароль от ключа (если зашифрован)';
  static String get mobDeploySshCertLabel => _en
      ? 'OpenSSH certificate (optional)'
      : 'Сертификат OpenSSH (необязательно)';
  static String get mobDeployKeyInvalid => _en
      ? 'Could not recognize private SSH key'
      : 'Не удалось распознать приватный SSH-ключ';
  static String get mobDeployKeyX509 => _en
      ? 'This is an X.509/TLS cert. SSH requires a private SSH key or OpenSSH cert (ssh-*-cert-v01@openssh.com).'
      : 'Это X.509/TLS-сертификат. Для SSH требуется приватный SSH-ключ или сертификат OpenSSH вида ssh-*-cert-v01@openssh.com.';
  static String get mobDeployKeyPublicInserted => _en
      ? 'Public key pasted, private key is required'
      : 'Вставлен публичный ключ, но требуется приватный';
  static String get mobDeployKeyEncryptedNoPass => _en
      ? 'Key is encrypted. Enter the key passphrase.'
      : 'Ключ зашифрован. Укажите пароль ключа.';
  static String get mobDeployCertInvalid => _en
      ? 'Certificate must look like ssh-*-cert-v01@openssh.com'
      : 'Сертификат должен быть вида ssh-*-cert-v01@openssh.com';
  static String get mobDeployDockerTitle =>
      _en ? 'Install in Docker' : 'Установка в Docker';
  static String get mobDeployDockerP1 => _en
      ? 'When enabled, csqttr is installed and run in a dedicated Docker container instead of csqtt.service. If Docker is missing, the installer installs and starts Docker automatically.'
      : 'Если включено, csqttr устанавливается и запускается в отдельном Docker-контейнере вместо службы csqtt.service. Если Docker отсутствует, установщик загрузит актуальную стабильную версию и запустит Docker автоматически.';
  static String get mobDeployDockerP2 => _en
      ? 'When disabled, the classic native systemd service install is used.'
      : 'Если выключено, используется обычная установка в виде нативной службы systemd.';
  static String get mobDeployUninstallConfirmPrompt => _en
      ? 'Type «yes» or «да» to confirm'
      : 'Введите «да» или «yes» для подтверждения';
  static String get mobDeployUninstallHint => _en ? 'yes / да' : 'да / yes';
  static String get mobDeployPlanInstall => _en ? 'Install' : 'Установить';
  static String get mobDeployPlanInstallNext =>
      _en ? 'Install side-by-side' : 'Установить рядом';
  static String get mobDeployPlanReplace => _en ? 'Replace' : 'Заменить';
  static String get mobDeployPlanReinstall =>
      _en ? 'Reinstall' : 'Переустановить';
  static String mobDeployPlanReinstallPort(int port) =>
      _en ? 'Reinstall: port $port' : 'Переустановить: порт $port';
  static String mobDeployPlanUpdatePort(int port) =>
      _en ? 'Update: port $port' : 'Обновить: порт $port';
  static String get mobDeployPlanPanelManagedNote => _en
      ? 'This server is managed by swg-panel — install and update csqtt from the panel'
      : 'Этим сервером управляет swg-panel — устанавливайте и обновляйте csqtt из панели';
  static String mobDeployPlanBusyPortNote(int port, String holder) => _en
      ? 'Port $port is busy: $holder. Choose other ports ("Manual ports")'
      : 'Порт $port занят: $holder. Укажите другие порты («Ручные порты»)';
  static String mobDeployPlanTakenPortNote(int port) => _en
      ? 'Port $port is used by another csqtt server. Choose other ports ("Manual ports")'
      : 'Порт $port занят другим сервером csqtt. Укажите другие порты («Ручные порты»)';
  static String mobDeployPlanReinstallBinaryDetail(String ver) => _en
      ? 'Binary v$ver will be replaced while keeping configuration and database.'
      : 'Бинарник v$ver будет заменён с сохранением конфигурации и базы.';
  static String mobDeployPlanDowngradeNote(String local, String remote) => _en
      ? 'Bundled build v$local is older than installed v$remote — update unavailable.'
      : 'Встроенная сборка v$local старее установленной v$remote — обновление недоступно.';
  static String mobDeployReinstallConfirmTitle(bool isUninstall) => isUninstall
      ? (_en ? 'Remove csqttr' : 'Удаление csqttr')
      : (_en ? 'Reinstall server' : 'Переустановка сервера');
  static String mobDeployUninstallConfirmBody(int port, String name) => _en
      ? 'csqttr on port $port ($name) will be removed. Service, binary and config will be deleted.\n\nThis action is irreversible.'
      : 'Будет удалён csqttr на порту $port ($name). Служба, бинарник и конфигурация будут удалены.\n\nЭто действие необратимо.';
  static String get mobDeployStoppedService =>
      _en ? 'Stopped csqttr service' : 'Остановленная служба csqttr';
  static String get mobDeployLeftoverInstall => _en
      ? 'Leftovers from previous csqttr install'
      : 'Остатки прежней установки csqttr';
  static String get mobDeployUnknownVerParen =>
      _en ? '(unknown version)' : '(версия неизвестна)';
  static String get mobDeploySideLabel =>
      _en ? 'second server (csqtt25)' : 'второй сервер (csqtt25)';
  static String get mobDeploySwgManagedLabel =>
      _en ? 'managed by swg-panel' : 'управляет swg-panel';
  static String mobDeployOtherLabel(String name) => _en
      ? 'installed outside app: $name'
      : 'установлен не этим приложением: $name';
  static String get mobDeployRuntimeSystemd =>
      _en ? 'systemd service' : 'служба systemd';
  static String get mobDeployRuntimeDocker => 'Docker';
  static String get mobDeployRuntimeProcess => _en ? 'process' : 'процесс';
  static String mobDeployPortLabel(int port) =>
      _en ? 'port $port' : 'порт $port';
  static String get mobDeployStateRunning => _en ? 'running' : 'работает';
  static String get mobDeployStateStopped => _en ? 'stopped' : 'остановлен';
  static String get mobDeployProfileConnLabel =>
      _en ? 'profile connection' : 'подключение профиля';
  static String mobDeployOtherServerNote(
    String name,
    int? port,
    bool hasLiveStandard,
  ) {
    final portSuffix = port != null ? ', ${mobDeployPortLabel(port)}' : '';
    final block = hasLiveStandard
        ? (_en
              ? '. While it runs, the standard server cannot be updated or replaced — that would stop it too. Stop it and re-check the server'
              : '. Пока он работает, обновить или заменить сервер на стандартном месте нельзя — это остановило бы и его. Остановите его и проверьте сервер заново')
        : '';
    return _en
        ? 'Another csqtt server is installed outside this app ($name$portSuffix). The app leaves it untouched$block'
        : 'Ещё один сервер csqtt установлен не этим приложением ($name$portSuffix). Приложение его не трогает$block';
  }

  static String mobDeployRuntimeChangeNote(String from, String to) => _en
      ? ' Currently $from, will switch to $to.'
      : ' Сейчас $from, будет $to.';
  static String mobDeployCleanupNote(String names) =>
      _en ? ' Will be cleaned up: $names.' : ' Будет удалено: $names.';
  static String mobDeployUpdateDetail(
    String oldVer,
    String newVer,
    int port,
    String extra,
  ) => _en
      ? 'csqtt $oldVer → $newVer on port $port. Clients and settings are preserved; tunnel password and web login come from this profile.$extra'
      : 'csqtt $oldVer → $newVer на порту $port. Клиенты и настройки сохранятся; пароль туннеля и вход в web-панель — из «Авторизации» этого профиля.$extra';
  static String mobDeployInstallNextDetail(
    String ver,
    int peer,
    int web,
    String oldVer,
  ) => _en
      ? 'Second server csqtt $ver on ports $peer and $web. $oldVer keeps serving its clients.'
      : 'Второй сервер csqtt $ver на порты $peer и $web. $oldVer продолжит работать для своих клиентов.';
  static String mobDeployReplaceDetail(
    String oldVer,
    String newVer,
    String extra,
  ) => _en
      ? '$oldVer is replaced with $newVer on the same ports. Clients and passwords stay, but 2.1 apps will stop connecting — they need 2.5+. Tunnel password and web login come from this profile.$extra'
      : '$oldVer заменяется на $newVer на тех же портах. Клиенты и пароли сохранятся, но приложения 2.1 перестанут подключаться — им нужно приложение 2.5. Пароль туннеля и вход в web-панель — из «Авторизации» этого профиля.$extra';
  static String mobDeployInstallMainDetail(
    String ver,
    int peer,
    int web,
    bool keptClients,
    String extra,
  ) {
    final kept = keptClients
        ? (_en
              ? ' Clients from previous install are preserved.'
              : ' Клиенты прежней установки сохранятся.')
        : '';
    return _en
        ? 'csqtt $ver on ports $peer and $web.$kept$extra'
        : 'csqtt $ver на порты $peer и $web.$kept$extra';
  }

  static String mobDeployInstallSideDetail(String ver, int peer, int web) => _en
      ? 'csqtt $ver as second server (csqtt25) on ports $peer and $web.'
      : 'csqtt $ver вторым сервером (csqtt25) на порты $peer и $web.';
  static String mobDeployReinstallActionDetail(
    String ver,
    String bundled,
    int peer,
  ) {
    final verPart = ver.isNotEmpty ? ver : mobDeployUnknownVerParen;
    final bPart = bundled.isNotEmpty ? ' v$bundled' : '';
    return _en
        ? 'csqttr $verPart will be removed along with its database and config, then installed fresh$bPart on port $peer. This action is irreversible.'
        : 'csqttr $verPart будет удалён вместе с базой и конфигурацией, затем установлен заново$bPart на порт $peer. Это действие необратимо.';
  }

  static String mobDeployRemovalBlockedNote(String names) => _en
      ? 'Another csqtt server runs on this VPS ($names); removing the standard installation is blocked to avoid stopping it.'
      : 'На VPS работает сторонний сервер ($names) — удаление основной установки заблокировано, чтобы не остановить его.';
  static bool isDeployCancelledResult(String result) {
    final lower = result.toLowerCase();
    return lower.contains('отмен') || lower.contains('cancel');
  }

  static bool isUnknownServerVersion(String version) {
    final lower = version.toLowerCase();
    return lower.isEmpty || lower == 'unknown' || lower.contains('определен');
  }

  static String get mobSectionAuthMethods =>
      _en ? 'Connection methods' : 'Способы подключения';
  static String get mobIncognitoNick => _en ? 'Incognito' : 'Инкогнито';
  static String get mobGuestNotSignedIn =>
      _en ? 'Not signed in' : 'Вход не выполнен';
  static String get mobMaxChatRowTitle => _en ? 'MAX chat' : 'Чат MAX';
  static String get mobDionAccountRowTitle =>
      _en ? 'Dion account' : 'Аккаунт Дион';
}
