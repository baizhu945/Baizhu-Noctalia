#!/usr/bin/env python3
"""Allow an explicit icon theme name, with the system theme as fallback."""

from pathlib import Path


def replace(path: str, old: str, new: str, count: int = 1) -> None:
    target = Path(path)
    text = target.read_text()
    if text.count(old) != count:
        raise SystemExit(f"{path}: expected {count} matches for {old.splitlines()[0]!r}")
    target.write_text(text.replace(old, new))


replace(
    "src/config/config_types.h",
    "  ShellThemeMode shellMode = ShellThemeMode::Follow;\n",
    "  ShellThemeMode shellMode = ShellThemeMode::Follow;\n  std::string iconTheme;\n",
)
replace(
    "src/config/schema/config_schema_theme.cpp",
    '        enumField(&ThemeConfig::shellMode, "shell_mode", kShellThemeModes),\n',
    '        enumField(&ThemeConfig::shellMode, "shell_mode", kShellThemeModes),\n'
    '        field(&ThemeConfig::iconTheme, "icon_theme"),\n',
)
replace(
    "src/system/icon_resolver.h",
    "  static bool checkThemeChanged();\n",
    "  static bool setThemeOverride(std::string name);\n  static bool checkThemeChanged();\n",
)
replace(
    "src/system/icon_resolver.cpp",
    "    bool initialized = false;\n    std::uint64_t generation = 1;",
    "    bool initialized = false;\n    std::string overrideName;\n    std::uint64_t generation = 1;",
)
replace(
    "src/system/icon_resolver.cpp",
    "  std::vector<std::string> readGtkThemeCandidates() {\n    std::vector<std::string> candidates;\n",
    """  std::vector<std::string> readThemeCandidates(std::string_view overrideName) {
    std::vector<std::string> candidates;
    if (!overrideName.empty()) {
      candidates.emplace_back(overrideName);
    }
""",
)
replace(
    "src/system/icon_resolver.cpp",
    "  IconThemePlan buildThemePlan() {",
    "  IconThemePlan buildThemePlan(std::string_view overrideName) {",
)
replace(
    "src/system/icon_resolver.cpp",
    "readGtkThemeCandidates()",
    "readThemeCandidates(overrideName)",
)
replace(
    "src/system/icon_resolver.cpp",
    "std::make_shared<const IconThemePlan>(buildThemePlan())",
    "std::make_shared<const IconThemePlan>(buildThemePlan(state.overrideName))",
    count=3,
)
replace(
    "src/system/icon_resolver.cpp",
    "bool IconResolver::checkThemeChanged() {\n",
    """bool IconResolver::setThemeOverride(std::string name) {
  name = StringUtils::trim(name);
  // This setting names a theme directory, not a path.
  if (name == "." || name == ".." || name.find('/') != std::string::npos) {
    name.clear();
  }
  auto& state = iconThemeState();
  std::scoped_lock lock(state.mutex);
  if (state.overrideName == name) {
    return false;
  }
  state.overrideName = std::move(name);
  return updateThemeStateLocked(state, true);
}

bool IconResolver::checkThemeChanged() {
""",
)
replace(
    "src/system/icon_theme_poll_source.h",
    "  void setChangeCallback(std::function<void()> callback);\n",
    "  void setChangeCallback(std::function<void()> callback);\n  void refreshWatches();\n",
)
replace(
    "src/system/icon_theme_poll_source.cpp",
    "int IconThemePollSource::pollTimeoutMs() const {\n",
    "void IconThemePollSource::refreshWatches() { m_impl->resetWatches(); }\n\n"
    "int IconThemePollSource::pollTimeoutMs() const {\n",
)
replace(
    "src/app/application_services.cpp",
    '#include "system/easyeffects_service.h"\n',
    '#include "system/easyeffects_service.h"\n#include "system/icon_resolver.h"\n',
)
replace(
    "src/app/application_services.cpp",
    "  auto applyInputConfig = [this] {\n",
    """  auto applyIconTheme = [this](bool notifyConsumers) {
    if (IconResolver::setThemeOverride(m_configService.config().theme.iconTheme)) {
      m_iconThemePollSource.refreshWatches();
      if (notifyConsumers) {
        onIconThemeChanged();
      }
    }
  };
  applyIconTheme(false);
  auto applyInputConfig = [this] {
""",
)
replace(
    "src/app/application_services.cpp",
    "  m_configService.addReloadCallback(applyPasswordMaskStyle);\n",
    """  m_configService.addReloadCallback(applyPasswordMaskStyle);
  m_configService.addReloadCallback(
      [this, applyIconTheme] {
        if (m_configService.lastChange().theme) {
          applyIconTheme(true);
        }
      },
      "icon-theme-override"
  );
""",
)
replace(
    "src/shell/settings/settings_registry_appearance.cpp",
    '    entries.push_back(makeEntry(\n        SettingsSection::Appearance, "interface", tr("settings.schema.appearance.app-icon-source.label"),\n',
    """    entries.push_back(makeEntry(
        SettingsSection::Appearance, "interface", tr("settings.schema.appearance.icon-theme-name.label"),
        tr("settings.schema.appearance.icon-theme-name.description"), {"theme", "icon_theme"},
        TextSetting{.value = cfg.theme.iconTheme, .placeholder = tr("settings.schema.appearance.icon-theme-name.system"),
                    .browseFileExtensions = {}},
        "icon theme freedesktop GTK system"
    ));
    entries.push_back(makeEntry(
        SettingsSection::Appearance, "interface", tr("settings.schema.appearance.app-icon-source.label"),
""",
)
for locale, label, description, system in (
    ("en", "Icon Theme", "Installed icon theme directory name, such as Fluent. Empty or unavailable uses the system theme.", "System theme"),
    ("zh-Hans", "图标主题", "填写已安装的图标主题目录名称，例如 Fluent。留空或找不到该主题时使用系统主题。", "系统主题"),
):
    replace(
        f"assets/translations/{locale}.json",
        '        "input-borders": {\n',
        f'        "icon-theme-name": {{\n'
        f'          "description": "{description}",\n'
        f'          "label": "{label}",\n'
        f'          "system": "{system}"\n'
        '        },\n'
        '        "input-borders": {\n',
    )

replace(
    "tests/icon_resolver_test.cpp",
    "  return 0;\n}",
    """  const auto systemTheme = IconResolver::activeThemeName();
  TEST_CHECK(IconResolver::setThemeOverride("noctalia-status-test"));
  TEST_CHECK(IconResolver::activeThemeName() == "noctalia-status-test");
  TEST_CHECK(!IconResolver::setThemeOverride("noctalia-status-test"));
  TEST_CHECK(IconResolver::setThemeOverride("noctalia-not-installed"));
  TEST_CHECK(IconResolver::activeThemeName() == systemTheme);
  TEST_CHECK(!IconResolver::setThemeOverride(""));

  return 0;
}""",
)
