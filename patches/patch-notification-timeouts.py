#!/usr/bin/env python3
"""Choose notification durations by urgency with match_urgencies filters."""

from pathlib import Path


def replace(path: str, old: str, new: str, label: str) -> None:
    target = Path(path)
    text = target.read_text()
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected one match in {path}, found {count}")
    target.write_text(text.replace(old, new))


replace(
    "src/config/config_types.h",
    """  std::optional<std::int32_t> overrideDuration;
  /// Empty = allow low, normal, and critical. Otherwise only listed urgencies pass this filter.
  std::vector<std::string> allowedUrgencies;

  bool operator==(const NotificationFilterConfig&) const = default;
""",
    """  std::optional<std::int32_t> overrideDuration;
  /// Empty = allow low, normal, and critical. Otherwise only listed urgencies pass this filter.
  std::vector<std::string> allowedUrgencies;
  /// Empty = match every urgency. Otherwise only listed urgency levels may match this filter.
  std::vector<std::string> matchUrgencies;

  bool operator==(const NotificationFilterConfig&) const = default;
""",
    "notification filter urgency match field",
)
replace(
    "src/config/schema/config_schema_notifications.cpp",
    """          field(&NotificationFilterConfig::allowedUrgencies, "allowed_urgencies"),
          custom<NotificationFilterConfig>(
              "allow_critical", [](const toml::table&, NotificationFilterConfig&, std::string_view, Diagnostics&) {},
""",
    """          field(&NotificationFilterConfig::allowedUrgencies, "allowed_urgencies"),
          field(&NotificationFilterConfig::matchUrgencies, "match_urgencies"),
          custom<NotificationFilterConfig>(
              "allow_critical", [](const toml::table&, NotificationFilterConfig&, std::string_view, Diagnostics&) {},
""",
    "notification filter urgency match schema field",
)
replace(
    "src/config/schema/config_schema_notifications.cpp",
    """            filter.match = normalizeNotificationMatchToken(filter.match);
            filter.allowedUrgencies = normalizeFilterAllowedUrgencyStrings(filter.allowedUrgencies);
          }),
""",
    """            filter.match = normalizeNotificationMatchToken(filter.match);
            filter.allowedUrgencies = normalizeFilterAllowedUrgencyStrings(filter.allowedUrgencies);
            filter.matchUrgencies = normalizeFilterAllowedUrgencyStrings(filter.matchUrgencies);
          }),
""",
    "notification filter urgency match normalization",
)
replace(
    "src/notification/notification_filter.h",
    """struct NotificationFilterFields {
  std::string_view appName;
  std::optional<std::string_view> category;
  std::optional<std::string_view> desktopEntry;
  std::string_view summary;
  std::string_view body;
};
""",
    """struct NotificationFilterFields {
  std::string_view appName;
  std::optional<std::string_view> category;
  std::optional<std::string_view> desktopEntry;
  std::string_view summary;
  std::string_view body;
  Urgency urgency = Urgency::Normal;
};
""",
    "notification filter fields urgency",
)
replace(
    "src/notification/notification_filter.cpp",
    """    filter.match = normalizeNotificationMatchToken(filter.match);
    filter.allowedUrgencies = normalizeFilterAllowedUrgencyStrings(filter.allowedUrgencies);
  }
  normalizeNotificationFilterNames(filters);
""",
    """    filter.match = normalizeNotificationMatchToken(filter.match);
    filter.allowedUrgencies = normalizeFilterAllowedUrgencyStrings(filter.allowedUrgencies);
    filter.matchUrgencies = normalizeFilterAllowedUrgencyStrings(filter.matchUrgencies);
  }
  normalizeNotificationFilterNames(filters);
""",
    "notification filter urgency match normalization",
)
replace(
    "src/notification/notification_filter.cpp",
    """  for (const auto& filter : filters) {
    if (!filter.enabled || (filter.match.empty() && filter.matchContent.empty())) {
      continue;
    }
    if (!filter.match.empty() && !notificationMatchesToken(filter.match, fields)) {
""",
    """  for (const auto& filter : filters) {
    if (!filter.enabled || (filter.match.empty() && filter.matchContent.empty() && filter.matchUrgencies.empty())) {
      continue;
    }
    if (!urgencyIsAllowed(normalizeAllowedUrgencies(filter.matchUrgencies), fields.urgency)) {
      continue;
    }
    if (!filter.match.empty() && !notificationMatchesToken(filter.match, fields)) {
""",
    "notification filter urgency match resolution",
)
replace(
    "src/notification/notification_manager.cpp",
    """            .summary = notification.summary,
            .body = notification.body,
        }
    );
    return resolved.saveHistory;
""",
    """            .summary = notification.summary,
            .body = notification.body,
            .urgency = notification.urgency,
        }
    );
    return resolved.saveHistory;
""",
    "notification history filter urgency",
)
replace(
    "src/notification/notification_manager.cpp",
    """          .summary = summary,
          .body = body,
      }
  );
  dispatch.disallowPermanent = resolved.matched && !resolved.allowPermanent;
""",
    """          .summary = summary,
          .body = body,
          .urgency = urgency,
      }
  );
  dispatch.disallowPermanent = resolved.matched && !resolved.allowPermanent;
""",
    "notification dispatch filter urgency",
)
replace(
    "src/config/config_overrides.cpp",
    """              if (!item.allowedUrgencies.empty()) {
                toml::array urgencies;
                for (const auto& urgency : item.allowedUrgencies) {
                  urgencies.push_back(urgency);
                }
                row.insert_or_assign("allowed_urgencies", std::move(urgencies));
              }
              filterTable.insert_or_assign(item.name, std::move(row));
""",
    """              if (!item.allowedUrgencies.empty()) {
                toml::array urgencies;
                for (const auto& urgency : item.allowedUrgencies) {
                  urgencies.push_back(urgency);
                }
                row.insert_or_assign("allowed_urgencies", std::move(urgencies));
              }
              if (!item.matchUrgencies.empty()) {
                toml::array urgencies;
                for (const auto& urgency : item.matchUrgencies) {
                  urgencies.push_back(urgency);
                }
                row.insert_or_assign("match_urgencies", std::move(urgencies));
              }
              filterTable.insert_or_assign(item.name, std::move(row));
""",
    "notification filter urgency match override serialization",
)
replace(
    "src/shell/settings/settings_content_common.cpp",
    """    if (filter.allowPermanent) {
      parts.emplace_back(i18n::tr("settings.notifications.filter.flag.permanent"));
    }
    if (!filter.allowedUrgencies.empty()) {
""",
    """    if (filter.allowPermanent) {
      parts.emplace_back(i18n::tr("settings.notifications.filter.flag.permanent"));
    }
    if (!filter.matchUrgencies.empty()) {
      std::vector<std::string> urgencyLabels;
      urgencyLabels.reserve(filter.matchUrgencies.size());
      for (const auto& urgency : filter.matchUrgencies) {
        urgencyLabels.emplace_back(i18n::tr("settings.options.notification-urgency." + urgency));
      }
      parts.emplace_back(
          i18n::tr(
              "settings.notifications.filter.flag.match-urgencies", "urgencies", StringUtils::join(urgencyLabels, ", ")
          )
      );
    }
    if (!filter.allowedUrgencies.empty()) {
""",
    "notification filter urgency match summary",
)
replace(
    "src/shell/settings/settings_content_notification_filter.cpp",
    """    const auto flushMatchContentFromInput = [&row, matchContentPtr] {
      row.matchContent = StringUtils::trim(matchContentPtr->value());
      matchContentPtr->setValue(row.matchContent);
    };
""",
    """    Button* applyButton = nullptr;
    const auto refreshApply = [&row, matchPtr, matchContentPtr, &applyButton] {
      applyButton->setEnabled(
          !normalizeNotificationMatchToken(matchPtr->value()).empty()
          || !StringUtils::trim(matchContentPtr->value()).empty()
          || !row.matchUrgencies.empty()
      );
    };
    const auto flushMatchContentFromInput = [&row, matchContentPtr] {
      row.matchContent = StringUtils::trim(matchContentPtr->value());
      matchContentPtr->setValue(row.matchContent);
    };
""",
    "notification filter urgency match apply state",
)
replace(
    "src/shell/settings/settings_content_notification_filter.cpp",
    """    const auto flushMatchFromInput = [&row, matchPtr] -> bool {
      row.match = normalizeNotificationMatchToken(matchPtr->value());
      if (row.match.empty() && row.matchContent.empty()) {
""",
    """    const auto flushMatchFromInput = [&row, matchPtr] -> bool {
      row.match = normalizeNotificationMatchToken(matchPtr->value());
      if (row.match.empty() && row.matchContent.empty() && row.matchUrgencies.empty()) {
""",
    "notification filter urgency match input validation",
)
replace(
    "src/shell/settings/settings_content_notification_filter.cpp",
    """    auto flagsBlock = ui::column(
        {.align = FlexAlign::Stretch, .gap = Style::spaceSm * scale},
        makeLabel(
            i18n::tr("settings.notifications.filter.flags-label"), Style::fontSizeCaption * scale,
            colorSpecFromRole(ColorRole::OnSurfaceVariant), FontWeight::Normal
        )
    );
    const auto urgencyEnabled = [&row](std::string_view level) {
      return row.allowedUrgencies.empty() || std::ranges::contains(row.allowedUrgencies, level);
    };
    const auto setUrgency = [&row, persistDraft](std::string_view level, bool enabled) {
      std::vector<std::string> selected;
      if (row.allowedUrgencies.empty()) {
        selected = {"low", "normal", "critical"};
      } else {
        selected = row.allowedUrgencies;
      }
      if (enabled) {
        if (!std::ranges::contains(selected, level)) {
          selected.emplace_back(level);
        }
      } else if (selected.size() <= 1) {
        return;
      } else {
        std::erase(selected, std::string(level));
      }
      row.allowedUrgencies = normalizeFilterAllowedUrgencyStrings(selected);
      persistDraft();
    };
    auto urgenciesBlock = ui::column(
        {.align = FlexAlign::Stretch, .gap = Style::spaceSm * scale},
        makeLabel(
            i18n::tr("settings.notifications.filter.allowed-urgencies-label"), Style::fontSizeCaption * scale,
            colorSpecFromRole(ColorRole::OnSurfaceVariant), FontWeight::Normal
        )
    );
    addToggleRow(
        *urgenciesBlock, scale, i18n::tr("settings.options.notification-urgency.low"), urgencyEnabled("low"),
        [setUrgency](bool value) { setUrgency("low", value); }
    );
    addToggleRow(
        *urgenciesBlock, scale, i18n::tr("settings.options.notification-urgency.normal"), urgencyEnabled("normal"),
        [setUrgency](bool value) { setUrgency("normal", value); }
    );
    addToggleRow(
        *urgenciesBlock, scale, i18n::tr("settings.options.notification-urgency.critical"), urgencyEnabled("critical"),
        [setUrgency](bool value) { setUrgency("critical", value); }
    );
    body->addChild(std::move(urgenciesBlock));
""",
    """    const auto addUrgencyBlock = [&](const std::string& label, std::vector<std::string>& values) {
      const auto urgencyEnabled = [&values](std::string_view level) {
        return values.empty() || std::ranges::contains(values, level);
      };
      const auto setUrgency = [&values, persistDraft, &refreshApply](std::string_view level, bool enabled) {
        std::vector<std::string> selected;
        if (values.empty()) {
          selected = {"low", "normal", "critical"};
        } else {
          selected = values;
        }
        if (enabled) {
          if (!std::ranges::contains(selected, level)) {
            selected.emplace_back(level);
          }
        } else if (selected.size() <= 1) {
          return;
        } else {
          std::erase(selected, std::string(level));
        }
        values = normalizeFilterAllowedUrgencyStrings(selected);
        persistDraft();
        refreshApply();
      };
      auto block = ui::column(
          {.align = FlexAlign::Stretch, .gap = Style::spaceSm * scale},
          makeLabel(
              label, Style::fontSizeCaption * scale, colorSpecFromRole(ColorRole::OnSurfaceVariant), FontWeight::Normal
          )
      );
      addToggleRow(
          *block, scale, i18n::tr("settings.options.notification-urgency.low"), urgencyEnabled("low"),
          [setUrgency](bool value) { setUrgency("low", value); }
      );
      addToggleRow(
          *block, scale, i18n::tr("settings.options.notification-urgency.normal"), urgencyEnabled("normal"),
          [setUrgency](bool value) { setUrgency("normal", value); }
      );
      addToggleRow(
          *block, scale, i18n::tr("settings.options.notification-urgency.critical"), urgencyEnabled("critical"),
          [setUrgency](bool value) { setUrgency("critical", value); }
      );
      body->addChild(std::move(block));
    };
    addUrgencyBlock(i18n::tr("settings.notifications.filter.match-urgencies-label"), row.matchUrgencies);
    auto flagsBlock = ui::column(
        {.align = FlexAlign::Stretch, .gap = Style::spaceSm * scale},
        makeLabel(
            i18n::tr("settings.notifications.filter.flags-label"), Style::fontSizeCaption * scale,
            colorSpecFromRole(ColorRole::OnSurfaceVariant), FontWeight::Normal
        )
    );
    addUrgencyBlock(i18n::tr("settings.notifications.filter.allowed-urgencies-label"), row.allowedUrgencies);
""",
    "notification filter urgency match settings block",
)
replace(
    "src/shell/settings/settings_content_notification_filter.cpp",
    """            .enabled =
                !normalizeNotificationMatchToken(row.match).empty() || !StringUtils::trim(row.matchContent).empty(),
""",
    """            .enabled = !normalizeNotificationMatchToken(row.match).empty()
                || !StringUtils::trim(row.matchContent).empty()
                || !row.matchUrgencies.empty(),
""",
    "notification filter urgency match apply enable state",
)
replace(
    "src/shell/settings/settings_content_notification_filter.cpp",
    """    parent.addChild(std::move(body));

    Button* applyButton = nullptr;
    auto actions = ui::row(
""",
    """    parent.addChild(std::move(body));

    auto actions = ui::row(
""",
    "notification filter urgency match apply button declaration",
)
replace(
    "src/shell/settings/settings_content_notification_filter.cpp",
    """    const auto refreshApply = [matchPtr, matchContentPtr, applyButton] {
      applyButton->setEnabled(
          !normalizeNotificationMatchToken(matchPtr->value()).empty()
          || !StringUtils::trim(matchContentPtr->value()).empty()
      );
    };
""",
    "",
    "notification filter urgency match legacy apply refresh",
)
replace(
    "src/shell/settings/settings_window_popups.cpp",
    """      .bypassDnd = false,
      .allowPermanent = true,
      .allowedUrgencies = {},
  });
""",
    """      .bypassDnd = false,
      .allowPermanent = true,
      .allowedUrgencies = {},
      .matchUrgencies = {},
  });
""",
    "notification filter urgency match create defaults",
)
replace(
    "src/shell/settings/settings_window_popups.cpp",
    """  ctx.afterNotificationFilterApply = [this, rowState] {
    if (m_config == nullptr || (rowState->match.empty() && rowState->matchContent.empty())) {
      return;
    }
""",
    """  ctx.afterNotificationFilterApply = [this, rowState] {
    if (m_config == nullptr
        || (rowState->match.empty() && rowState->matchContent.empty() && rowState->matchUrgencies.empty())) {
      return;
    }
""",
    "notification filter urgency match create validation",
)

for locale, urgency_summary, urgency_label in (
    ("en", "urgencies: {urgencies}", "Match urgencies"),
    ("zh-Hans", "通知级别：{urgencies}", "匹配的通知级别"),
):
    replace(
        f"assets/translations/{locale}.json",
        '        "flag": {\n',
        '        "flag": {\n'
        f'          "match-urgencies": "{urgency_summary}",\n',
        f"notification filter urgency match flag translation in {locale}",
    )
    replace(
        f"assets/translations/{locale}.json",
        '        "override-duration":',
        f'        "match-urgencies-label": "{urgency_label}",\n'
        '        "override-duration":',
        f"notification filter urgency match label translation in {locale}",
    )
