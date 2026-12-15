#!/usr/bin/env python3
"""Expose independent optional opacity for floating and bar-attached panels."""

from pathlib import Path


def replace(path: str, old: str, new: str) -> None:
    target = Path(path)
    text = target.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"{path}: expected one match for {old.splitlines()[0]!r}")
    target.write_text(text.replace(old, new))


replace(
    "src/config/config_types.h",
    "    PanelTransparencyMode transparencyMode = PanelTransparencyMode::Solid;\n",
    """    PanelTransparencyMode transparencyMode = PanelTransparencyMode::Solid;
    std::optional<float> backgroundOpacity;
    std::optional<float> attachedBackgroundOpacity;
""",
)
replace(
    "src/config/schema/config_schema_shell.cpp",
    '          enumField(&ShellConfig::PanelConfig::transparencyMode, "transparency_mode", kPanelTransparencyModes),\n',
    """          enumField(&ShellConfig::PanelConfig::transparencyMode, "transparency_mode", kPanelTransparencyModes),
          optionalFloatField(&ShellConfig::PanelConfig::backgroundOpacity, "background_opacity", kUnitRange),
          optionalFloatField(
              &ShellConfig::PanelConfig::attachedBackgroundOpacity, "attached_background_opacity", kUnitRange
          ),
""",
)
replace(
    "src/shell/panel/panel_surface_style.h",
    """    const auto mode =
        configService != nullptr ? configService->config().shell.panel.transparencyMode : PanelTransparencyMode::Solid;
    return detachedPanelBackgroundOpacityForTransparencyMode(mode);
  }
""",
    """    if (configService == nullptr) {
      return detachedPanelBackgroundOpacityForTransparencyMode(PanelTransparencyMode::Solid);
    }
    const auto& panel = configService->config().shell.panel;
    return panel.backgroundOpacity.value_or(detachedPanelBackgroundOpacityForTransparencyMode(panel.transparencyMode));
  }

  inline float attachedBackgroundOpacity(const ConfigService* configService, float barOpacity) noexcept {
    return configService != nullptr ? configService->config().shell.panel.attachedBackgroundOpacity.value_or(barOpacity)
                                    : barOpacity;
  }
""",
)
# Respect panel-specific overrides (e.g. the tray drawer). Only replace the
# default for panels that would otherwise inherit the bar's opacity.
replace(
    "src/shell/panel/panel_manager.cpp",
    """    m_attachedBackgroundOpacity = m_activePanel->inheritsBarBackgroundOpacity()
        ? barConfig.backgroundOpacity
""",
    """    m_attachedBackgroundOpacity = m_activePanel->inheritsBarBackgroundOpacity()
        ? shell::panel_surface::attachedBackgroundOpacity(m_config, barConfig.backgroundOpacity)
""",
)
replace(
    "src/shell/panel/panel_manager.cpp",
    "    const float newOpacity = barConfig.backgroundOpacity;\n",
    "    const float newOpacity = shell::panel_surface::attachedBackgroundOpacity(m_config, barConfig.backgroundOpacity);\n",
)
replace(
    "src/shell/settings/settings_registry_panels.cpp",
    '    entries.push_back(makeEntry(\n        SettingsSection::Panels, "effects", tr("settings.schema.panels.borders.label"),\n',
    """    entries.push_back(makeEntry(
        SettingsSection::Panels, "effects", tr("settings.schema.panels.floating-background-opacity.label"),
        tr("settings.schema.panels.floating-background-opacity.description"), {"shell", "panel", "background_opacity"},
        OptionalNumberSetting{cfg.shell.panel.backgroundOpacity, 0.0, 1.0,
                              tr("settings.schema.panels.floating-background-opacity.inherit")},
        "floating detached panel opacity transparency alpha"
    ));
    entries.push_back(makeEntry(
        SettingsSection::Panels, "effects", tr("settings.schema.panels.attached-background-opacity.label"),
        tr("settings.schema.panels.attached-background-opacity.description"),
        {"shell", "panel", "attached_background_opacity"},
        OptionalNumberSetting{cfg.shell.panel.attachedBackgroundOpacity, 0.0, 1.0,
                              tr("settings.schema.panels.attached-background-opacity.inherit")},
        "attached bar panel opacity transparency alpha"
    ));
    entries.push_back(makeEntry(
        SettingsSection::Panels, "effects", tr("settings.schema.panels.borders.label"),
""",
)
for locale, translations in (
    ("en", (
        ("floating", "Floating Panel Background Opacity", "Set opacity from 0 to 1. If unset, use the panel transparency mode.", "Follow transparency mode"),
        ("attached", "Attached Panel Background Opacity", "Set the opacity of the expanded panel from 0 to 1, independently of its bar. If unset, follow the bar.", "Follow bar"),
    )),
    ("zh-Hans", (
        ("floating", "浮动面板背景不透明度", "设置 0 到 1 之间的不透明度。未设置时使用面板透明度模式。", "跟随透明度模式"),
        ("attached", "附着面板背景不透明度", "单独设置展开后的面板背景，范围为 0 到 1。未设置时跟随所属栏。", "跟随栏背景"),
    )),
):
    anchor = '        "transparency-mode": {\n'
    entries = "".join(
        f'        "{kind}-background-opacity": {{\n'
        f'          "description": "{description}",\n'
        f'          "inherit": "{fallback}",\n'
        f'          "label": "{label}"\n'
        '        },\n'
        for kind, label, description, fallback in translations
    )
    replace(f"assets/translations/{locale}.json", anchor, entries + anchor)
