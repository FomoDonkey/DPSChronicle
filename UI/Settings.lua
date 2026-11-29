-- Options > AddOns > DPS Chronicle with the game's own Settings API (same pattern as SafeLoot, proven in the client).
-- Basic options in view; the rest under "Mas opciones" sections (§6.7). Never opened in combat (queued).
local _, WS = ...
local SP = WS:NewModule("SettingsPanel")
WS.SettingsPanel = SP
local L = WS.L

local BOOL = (Settings and Settings.VarType and Settings.VarType.Boolean) or "boolean"
local NUMBER = (Settings and Settings.VarType and Settings.VarType.Number) or "number"
local STRING = (Settings and Settings.VarType and Settings.VarType.String) or "string"

local OPTIONS = {
  { section = "SECTION_BASIC" },
  { key = "role", choices = { "auto", "DAMAGER", "HEALER", "TANK" } },
  { key = "theme", choices = { "obsidian", "rock", "contrast" } },
  { key = "visibility", choices = { "auto", "always", "combat", "hidden" } },
  { key = "language", choices = { "auto", "enUS", "esES" } },
  { key = "chronicle" }, { key = "insights" }, { key = "firstNames" }, { key = "soloMode" }, { key = "companion" },
  { section = "SECTION_LOOK" },
  { key = "textScale", min = 0.8, max = 1.5, step = 0.05 },
  { key = "barHeight", min = 14, max = 32, step = 1 },
  { key = "reduceMotion" }, { key = "sounds" },
  { section = "SECTION_MORE" },
  { key = "saveWorld", choices = { "notable", "none", "all" } },
  { key = "threatRow", choices = { "auto", "on", "off" } },
  { key = "refreshHz", min = 2, max = 10, step = 1 },
  { key = "reportLines", min = 3, max = 10, step = 1 },
}

local function onChanged(key, value)
  if key == "language" then
    WS:Print(L.LANGUAGE_RELOAD)
  end
  WS:Fire("SETTING_CHANGED", key, value)
end

local function register(category, key, kind, default)
  local ok, setting = pcall(Settings.RegisterAddOnSetting, category, "DPSChronicle_" .. key, key, WS.settings, kind,
    L["OPT_" .. key] or key, default)
  if not ok or not setting then
    WS:ReportError("Settings", "could not register " .. key)
    return nil
  end
  if setting.SetValueChangedCallback then
    setting:SetValueChangedCallback(function(_, value) onChanged(key, value) end)
  elseif Settings.SetOnValueChangedCallback then
    Settings.SetOnValueChangedCallback("DPSChronicle_" .. key, function(_, _, value) onChanged(key, value) end)
  end
  return setting
end

function SP:AddChoice(category, option)
  if not (Settings.CreateDropdown and Settings.CreateControlTextContainer) then
    return
  end
  local default = WS.Store.DEFAULTS.settings[option.key]
  local setting = register(category, option.key, STRING, default)
  if not setting then
    return
  end
  local function options()
    local container = Settings.CreateControlTextContainer()
    for _, value in ipairs(option.choices) do
      container:Add(value, L["CHOICE_" .. option.key .. "_" .. value] or value)
    end
    return container:GetData()
  end
  Settings.CreateDropdown(category, setting, options, L["OPT_" .. option.key .. "_TIP"])
end

function SP:OnInitialize()
  if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting
    and Settings.RegisterAddOnCategory) then
    WS:ReportError("Settings", "Settings API missing")
    return
  end
  local category, layout = Settings.RegisterVerticalLayoutCategory(L.ADDON_NAME)
  if not layout and SettingsPanel and SettingsPanel.GetLayout then
    layout = SettingsPanel:GetLayout(category)
  end
  for _, option in ipairs(OPTIONS) do
    if option.section then
      if layout and CreateSettingsListSectionHeaderInitializer then
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L[option.section]))
      end
    elseif option.choices then
      SP:AddChoice(category, option)
    else
      local key = option.key
      local default = WS.Store.DEFAULTS.settings[key]
      local isNumber = type(default) == "number"
      local setting = register(category, key, isNumber and NUMBER or BOOL, default)
      if setting then
        if isNumber and Settings.CreateSliderOptions and Settings.CreateSlider then
          local opts = Settings.CreateSliderOptions(option.min, option.max, option.step)
          if opts.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
            opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
              if key == "textScale" then
                return string.format("%d%%", value * 100 + 0.5)
              end
              return tostring(math.floor(value + 0.5))
            end)
          end
          Settings.CreateSlider(category, setting, opts, L["OPT_" .. key .. "_TIP"])
        elseif Settings.CreateCheckbox then
          Settings.CreateCheckbox(category, setting, L["OPT_" .. key .. "_TIP"])
        end
      end
    end
  end
  if layout and CreateSettingsButtonInitializer then
    -- the guide opens ON TOP of the settings panel: closing Blizzard's panel from addon code can spread taint (audit)
    layout:AddInitializer(CreateSettingsButtonInitializer(L.MENU_GUIDE, L.GUIDE_OPEN, function()
      WS.Guide:Open()
    end, L.GUIDE_TIP, true))
    layout:AddInitializer(CreateSettingsButtonInitializer(L.MENU_HISTORY, L.GUIDE_OPEN, function()
      WS.HistoryPanel:Open()
    end, nil, true))
    layout:AddInitializer(CreateSettingsButtonInitializer(L.WIPE_TITLE, L.WIPE_BUTTON, function()
      WS.History:ConfirmWipe()
    end, L.WIPE_TIP, true))
    layout:AddInitializer(CreateSettingsButtonInitializer(L.DEMO_TITLE, L.DEMO_BUTTON, function()
      WS.Demo:Run(true)
    end, L.DEMO_TIP, true))
    layout:AddInitializer(CreateSettingsButtonInitializer(L.DIAG_TITLE, L.DIAG_BUTTON, function()
      WS.Diagnostics:Run()
    end, L.DIAG_TIP, true))
    layout:AddInitializer(CreateSettingsButtonInitializer(L.WELCOME_AGAIN, L.WELCOME_AGAIN_BUTTON, function()
      WS.Welcome:Show()
    end, nil, true))
  end
  Settings.RegisterAddOnCategory(category)
  self.category = category
end

function SP:Open()
  WS:AfterCombat("open settings", function()
    if Settings and Settings.OpenToCategory and self.category then
      local id = self.category.GetID and self.category:GetID() or self.category.ID
      Settings.OpenToCategory(id)
    end
  end)
  if WS:InCombat() then
    WS:Print(L.SETTINGS_AFTER_COMBAT)
  end
end
