local sbar = require("sketchybar")
local settings = require("sysinit.pkg.settings")
local colors = require("sysinit.pkg.colors")
local utils = require("sysinit.pkg.utils")

local M = {}

local front_app

local app_icons = {
  ["1Password"] = "󰢁",
  ["Activity Monitor"] = "",
  ["App Store"] = "",
  ["Books"] = "󱉟",
  ["Calculator"] = "󰪚",
  ["Calendar"] = "󰸘",
  ["CaptureAgent"] = "󰅐",
  ["ChatGPT"] = "",
  ["Claude"] = "",
  ["Console"] = "󰆍",
  ["Contacts"] = "󰛋",
  ["Discord"] = "󰙯",
  ["FaceTime"] = "",
  ["Falcon"] = "󰕥",
  ["Finder"] = "󰀶",
  ["Google Chrome"] = "󰊯",
  ["Google Docs"] = "󰈙",
  ["Google Drive"] = "󰊶",
  ["Google Sheets"] = "󰧷",
  ["Google Slides"] = "󰐨",
  ["Goose"] = "",
  ["Hammerspoon"] = "󰣪",
  ["Iru Self Service"] = "󰏖",
  ["Linear"] = "󱡓",
  ["Mail"] = "󰇰",
  ["Messages"] = "󰍡",
  ["Microsoft Excel"] = "󱎏",
  ["Microsoft Word"] = "󱎒",
  ["Music"] = "",
  ["Notes"] = "󰎞",
  ["Notion"] = "",
  ["Obsidian"] = "",
  ["Okta Verify"] = "",
  ["Opal Composer"] = "󰖠",
  ["Passwords"] = "󰌆",
  ["Podcasts"] = "",
  ["Preview"] = "",
  ["QuickTime Player"] = "󰐌",
  ["Reminders"] = "󰢌",
  ["Rex"] = "",
  ["SDM"] = "",
  ["Safari"] = "󰀹",
  ["Slack"] = "󰒱",
  ["System Settings"] = "",
  ["Terminal"] = "",
  ["TextEdit"] = "󰏫",
  ["VLC"] = "󰕼",
  ["Vesktop"] = "󰙯",
  ["firefox"] = "",
  ["fmess"] = "󰈎",
  ["hex"] = "󰍬",
  ["zoom.us"] = "󰍫",
}

local app_display_names = {
  ["SDM"] = "StrongDM",
  ["firefox"] = "Firefox",
  ["fmess"] = "fMess",
  ["hex"] = "Hex",
  ["zoom.us"] = "Zoom",
}

local function get_front_app()
  sbar.exec(
    'osascript -e \'tell application "System Events" to get name of first application process '
      .. "whose frontmost is true'",
    function(result, exit_code)
      if exit_code ~= 0 then
        return
      end

      local app = utils.trim(result)
      if app == "" then
        utils.animate_visibility(front_app, false)
        return
      end

      local display_name = app_display_names[app] or app
      utils.animate(function()
        front_app:set({
          icon = {
            string = app_icons[app] or "󰘔",
            font = settings.fonts.icons.regular,
            color = colors.foreground_primary,
          },
          label = {
            string = display_name,
            font = settings.fonts.text.regular,
            color = colors.foreground_primary,
          },
          drawing = true,
        })
      end)
    end
  )
end

function M.setup()
  front_app = sbar.add("item", "front_app", {
    position = "left",
    icon = {
      font = settings.fonts.icons.regular,
      color = colors.foreground_primary,
    },
    label = {
      font = settings.fonts.text.regular,
      color = colors.foreground_primary,
    },
    background = { drawing = false },
    padding_left = settings.spacing.widget_spacing,
    padding_right = settings.spacing.widget_spacing,
  })

  utils.separator("front_app_separator", "left")

  front_app:subscribe("front_app_switched", function()
    get_front_app()
  end)

  get_front_app()
end

return M
